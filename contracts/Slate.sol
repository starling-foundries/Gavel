// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Mechanism} from "./Mechanism.sol";
import {IBurinVerifier} from "./IBurinVerifier.sol";

/// @title Slate — door ②: spending without a budget fight.
///
/// REFERENCE IMPLEMENTATION — see the header of Gavel.sol; every caveat
/// there applies here.
///
/// The division of labor that dissolves the budget meeting:
///   the COMMUNITY decides WHAT (the ranked slate of outcomes — a values
///   question, settled however the community settles values);
///   the MECHANISM discovers PRICES (a reverse VCG bundle auction: cheapest
///   full cover wins, each provider is PAID their Clarke pivot).
///
/// Two things to narrate in the numbers:
///   · winners are paid MORE than they asked — the pivot premium is the
///     price of honesty, and the treasury must arrive funded for it;
///   · nobody is paid on promises — payment releases only against delivery
///     witnessed by a Burin seal at the agreed place and time (the
///     IBurinVerifier seam; see that file for the trust ladder).
contract Slate {
    address public steward;
    IBurinVerifier public verifier;

    enum Phase { Setup, Commit, Reveal, Cleared, Done }

    struct Bundle {
        bytes32[] items;        // description hashes of the outcomes to procure
        uint256 commitEnd;
        uint256 revealEnd;
        Phase phase;
        address[] providers;
        Mechanism.Sheet[] asks; // revealed asks, arrival order
        address[] askOwner;
        uint256[] winner;       // per item: index into asks
        uint256[] paid;         // per item: the pivot the winner is owed
        mapping(uint256 => bool) settled; // item → paid out
    }

    uint256 public bundleCount;
    mapping(uint256 => Bundle) internal bundles;
    mapping(uint256 => mapping(address => bytes32)) public sealOf; // bundle → provider → commitment

    event BundlePosted(uint256 indexed id, bytes32[] items, uint256 commitEnd, uint256 revealEnd);
    event AskCommitted(uint256 indexed id, address indexed provider, bytes32 seal);
    event AskRevealed(uint256 indexed id, address indexed provider, uint256[] asks);
    event BundleCleared(uint256 indexed id, uint256[] winner, uint256[] paid, uint256 cheapest, uint256 totalPaid);
    event Delivered(uint256 indexed id, uint256 indexed item, address provider, bytes32 burinSeal, uint256 paid);

    constructor(address steward_, IBurinVerifier verifier_) {
        steward = steward_;
        verifier = verifier_;
    }

    /// Post the bundle the community ranked. The slate is the values input;
    /// nothing in this contract knows or cares how the ranking was made.
    function postBundle(bytes32[] calldata items, uint256 commitWindow, uint256 revealWindow)
        external
        returns (uint256 id)
    {
        require(msg.sender == steward, "steward only");
        require(items.length > 0 && items.length <= 4, "toy scale");
        id = bundleCount++;
        Bundle storage b = bundles[id];
        b.items = items;
        b.commitEnd = block.timestamp + commitWindow;
        b.revealEnd = b.commitEnd + revealWindow;
        b.phase = Phase.Commit;
        emit BundlePosted(id, items, b.commitEnd, b.revealEnd);
    }

    function commitAsk(uint256 id, bytes32 seal) external {
        Bundle storage b = bundles[id];
        require(b.phase == Phase.Commit && block.timestamp < b.commitEnd, "not committing");
        require(sealOf[id][msg.sender] == bytes32(0), "one sheet per provider");
        sealOf[id][msg.sender] = seal;
        b.providers.push(msg.sender);
        emit AskCommitted(id, msg.sender, seal);
    }

    function revealAsk(uint256 id, uint256[] calldata asks, bytes32 salt) external {
        Bundle storage b = bundles[id];
        require(block.timestamp >= b.commitEnd && block.timestamp < b.revealEnd, "not revealing");
        require(sealOf[id][msg.sender] == keccak256(abi.encode(msg.sender, asks, salt)), "seal mismatch");
        require(asks.length == b.items.length, "one ask per item");
        sealOf[id][msg.sender] = bytes32(uint256(1)); // burn: no double reveal
        b.asks.push(Mechanism.Sheet({values: asks}));
        b.askOwner.push(msg.sender);
        emit AskRevealed(id, msg.sender, asks);
    }

    /// Anyone turns the crank. Needs strictly more providers than items —
    /// no slack, no pivots, no clearing (the reference behaves exactly like
    /// `vcgReverse` in sim/mechanism.ts, which returns null there).
    function clearBundle(uint256 id) external {
        Bundle storage b = bundles[id];
        require(b.phase == Phase.Commit, "cleared");
        require(block.timestamp >= b.revealEnd, "reveal still open");
        uint256 k = b.items.length;
        Mechanism.Sheet[] memory asks = b.asks;
        (uint256[] memory winner, uint256[] memory paid) = Mechanism.vcgReverse(asks, k);
        b.winner = winner;
        b.paid = paid;
        b.phase = Phase.Cleared;
        uint256 cheapest = 0;
        uint256 total = 0;
        for (uint256 i = 0; i < k; i++) {
            cheapest += asks[winner[i]].values[i];
            total += paid[i];
        }
        // the treasury must have arrived funded for the premium, not the ask
        require(address(this).balance >= total, "fund the pivots, not the asks");
        emit BundleCleared(id, winner, paid, cheapest, total);
    }

    /// Payment against witness: the provider (or anyone) presents the hash
    /// of a Burin seal that the verifier accepts as witnessing this item's
    /// delivery at the agreed cell and window. Then, and only then, the
    /// pivot is paid.
    function attestDelivery(uint256 id, uint256 item, bytes32 burinSeal) external {
        Bundle storage b = bundles[id];
        require(b.phase == Phase.Cleared, "not cleared");
        require(!b.settled[item], "paid");
        require(verifier.verify(burinSeal, b.items[item]), "seal not accepted");
        b.settled[item] = true;
        address provider = b.askOwner[b.winner[item]];
        uint256 amount = b.paid[item];
        emit Delivered(id, item, provider, burinSeal, amount);
        (bool ok,) = provider.call{value: amount}("");
        require(ok, "payout");
    }

    receive() external payable {}
}
