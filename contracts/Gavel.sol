// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Mechanism} from "./Mechanism.sol";

/// @title Gavel — a self-administering land commons. Door ① and the treasury.
///
/// REFERENCE IMPLEMENTATION. Unaudited, toy-scale, and deliberately simple —
/// this contract exists so that someone who watched the Rent Machine talk can
/// read, deploy, and poke the whole idea in an afternoon. See DESIGN.md for
/// the full mechanism and its honest failure modes. Trust posture: a named
/// `steward` (the community land trust that holds real-world title) registers
/// parcels, attests members, and steers slate funding. Everything the steward
/// does lands in the public record; the design goal is that the steward is
/// catchable, not that the steward is unnecessary.
///
/// The loop, per epoch (length E, phases by wall clock):
///
///   [0,   E/2)  COMMIT   sealed bids on this epoch's batch of parcels, bonded
///   [E/2, 3E/4) REVEAL   open your commitment or forfeit the bond
///   [3E/4, E)   CLEAR    anyone calls clear(); keepers pay their bar
///   [E,   ...)  CLAIM    unkept parcels pass to their VCG winner
///
/// The keeper's right: the sitting keeper never bids. Their rent is the
/// criticalPrice — the market's bar computed from everyone else's sheets —
/// so their own discoveries never move their own rent, and they can only be
/// priced out, never outbid. If nobody bids, the bar is zero: unwanted land
/// is free land (Ricardo's margin, rediscovered).
///
/// Improvements are the keeper's, forever, via the improvement clause: a
/// self-assessed value, a small premium paid on it each keep (honesty has a
/// carrying cost), and a buyout at exactly that value if the keeper walks.
/// Harberger pricing applied only where it is safe — the elastic asset.
contract Gavel {
    using Mechanism for Mechanism.Sheet[];

    // ── configuration ───────────────────────────────────────────────────────

    address public steward;
    uint256 public immutable genesis;
    uint256 public immutable epochLength;
    uint256 public immutable batchSize;
    uint256 public constant BOND = 0.01 ether;
    /// premium on self-assessed improvements, per keep, in basis points (1%)
    uint256 public constant IMPROVEMENT_PREMIUM_BPS = 100;

    // ── the register ────────────────────────────────────────────────────────

    /// A parcel is a place, not a deed: `cellRoot` is the Merkle root of its
    /// rHEALPix cells (Burin's fold — same ground, same bytes, for anyone).
    struct Parcel {
        bytes32 cellRoot;
        address keeper;
        uint128 rent;          // what the keeper paid at the last clearing
        uint128 improvements;  // keeper's self-assessed improvement value
    }

    Parcel[] public parcels;

    address[] public members;
    mapping(address => bool) public isMember;

    // ── per-epoch auction state ─────────────────────────────────────────────

    struct Round {
        address[] bidders;                       // committed, in arrival order
        mapping(address => bytes32) sealOf;      // commitment (keccak stand-in for a Burin seal)
        mapping(address => bool) revealed;
        Mechanism.Sheet[] sheets;                // revealed sheets, arrival order
        address[] sheetOwner;                    // parallel to sheets
        bool cleared;
        uint256[] batch;                         // parcel ids on the block this epoch
        uint256[] bar;                           // criticalPrice per batch slot (the keeper's rent)
        uint256[] winner;                        // vcg winner per slot (index into sheets, or NONE)
        uint256[] pivot;                         // vcg price per slot
        mapping(uint256 => bool) settled;        // slot → kept or claimed
    }

    mapping(uint256 => Round) internal rounds;

    // ── events: the transcript ──────────────────────────────────────────────

    event ParcelRegistered(uint256 indexed id, bytes32 cellRoot, address keeper);
    event BidCommitted(uint256 indexed epoch, address indexed bidder, bytes32 seal);
    event BidRevealed(uint256 indexed epoch, address indexed bidder, uint256[] values);
    event Cleared(uint256 indexed epoch, uint256[] batch, uint256[] bar, uint256[] winner, uint256[] pivot);
    event Kept(uint256 indexed epoch, uint256 indexed parcelId, uint256 rent, uint256 premium);
    event Claimed(uint256 indexed epoch, uint256 indexed parcelId, address newKeeper, uint256 rent, uint256 buyout);
    event ImprovementsDeclared(uint256 indexed parcelId, uint256 value);
    event DividendPaid(uint256 perMember, uint256 nMembers);
    event SlateFunded(address slate, uint256 amount);

    constructor(address steward_, uint256 epochLength_, uint256 batchSize_) {
        steward = steward_;
        genesis = block.timestamp;
        epochLength = epochLength_;
        batchSize = batchSize_;
    }

    // ── clock ───────────────────────────────────────────────────────────────

    function currentEpoch() public view returns (uint256) {
        return (block.timestamp - genesis) / epochLength;
    }

    function phase() public view returns (string memory) {
        uint256 t = (block.timestamp - genesis) % epochLength;
        if (t < epochLength / 2) return "commit";
        if (t < (epochLength * 3) / 4) return "reveal";
        return "clear";
    }

    function _inCommit() internal view returns (bool) {
        return (block.timestamp - genesis) % epochLength < epochLength / 2;
    }

    function _inReveal() internal view returns (bool) {
        uint256 t = (block.timestamp - genesis) % epochLength;
        return t >= epochLength / 2 && t < (epochLength * 3) / 4;
    }

    function _inClear() internal view returns (bool) {
        return (block.timestamp - genesis) % epochLength >= (epochLength * 3) / 4;
    }

    /// The staggered schedule: parcel i reprices in epochs where
    /// i % nBatches == epoch % nBatches. Thin slices, always liquid,
    /// never a land rush.
    function batchOf(uint256 epoch) public view returns (uint256[] memory ids) {
        uint256 n = parcels.length;
        if (n == 0) return new uint256[](0);
        uint256 nBatches = (n + batchSize - 1) / batchSize;
        uint256 lane = epoch % nBatches;
        uint256 count = 0;
        for (uint256 i = 0; i < n; i++) if (i % nBatches == lane) count++;
        ids = new uint256[](count);
        uint256 j = 0;
        for (uint256 i = 0; i < n; i++) if (i % nBatches == lane) ids[j++] = i;
    }

    // ── stewardship ─────────────────────────────────────────────────────────

    function registerParcel(bytes32 cellRoot, address keeper) external {
        require(msg.sender == steward, "steward only");
        parcels.push(Parcel({cellRoot: cellRoot, keeper: keeper, rent: 0, improvements: 0}));
        emit ParcelRegistered(parcels.length - 1, cellRoot, keeper);
    }

    /// Membership gates the dividend. Who counts as a member is the honest
    /// political residue of the whole design — the mechanism shrinks the
    /// political surface, it cannot delete it. v0: the steward attests.
    function addMember(address who) external {
        require(msg.sender == steward, "steward only");
        require(!isMember[who], "already");
        isMember[who] = true;
        members.push(who);
    }

    // ── door ① : commit, reveal, clear ──────────────────────────────────────

    /// Commit a sealed sheet for this epoch's batch. In the full design the
    /// commitment is a Burin seal (time-bound, offline-verifiable); on-chain
    /// the block already orders us, so keccak256(abi.encode(bidder, values,
    /// salt)) stands in. The bond returns on reveal — no-shows forfeit.
    function commitBid(bytes32 seal) external payable {
        require(_inCommit(), "not commit phase");
        require(msg.value == BOND, "bond");
        uint256 e = currentEpoch();
        Round storage r = rounds[e];
        require(r.sealOf[msg.sender] == bytes32(0), "one sheet per bidder");
        // the keeper's right begins here: sitting keepers of this batch don't bid
        uint256[] memory batch = batchOf(e);
        for (uint256 i = 0; i < batch.length; i++) {
            require(parcels[batch[i]].keeper != msg.sender, "keepers don't bid");
        }
        r.sealOf[msg.sender] = seal;
        r.bidders.push(msg.sender);
        emit BidCommitted(e, msg.sender, seal);
    }

    function revealBid(uint256[] calldata values, bytes32 salt) external {
        require(_inReveal(), "not reveal phase");
        uint256 e = currentEpoch();
        Round storage r = rounds[e];
        require(!r.revealed[msg.sender], "revealed");
        require(
            r.sealOf[msg.sender] == keccak256(abi.encode(msg.sender, values, salt)),
            "seal mismatch"
        );
        require(values.length == batchOf(e).length, "one value per lot");
        r.revealed[msg.sender] = true;
        r.sheets.push(Mechanism.Sheet({values: values}));
        r.sheetOwner.push(msg.sender);
        emit BidRevealed(e, msg.sender, values);
        (bool ok,) = msg.sender.call{value: BOND}("");
        require(ok, "bond return");
    }

    /// Anyone may turn the crank. One call performs the mass appraisal:
    /// a market bar for every parcel in the batch, and no assessor anywhere.
    function clearEpoch() external {
        require(_inClear(), "not clear phase");
        uint256 e = currentEpoch();
        Round storage r = rounds[e];
        require(!r.cleared, "cleared");
        r.cleared = true;
        r.batch = batchOf(e);
        uint256 k = r.batch.length;

        Mechanism.Sheet[] memory sheets = r.sheets;
        if (sheets.length == 0) {
            // Ricardo's margin: no demand, no rent. Bars stay zero; keepers
            // keep for free and recorded rents decay to the discovered truth.
            r.bar = new uint256[](k);
            r.winner = new uint256[](k);
            r.pivot = new uint256[](k);
            for (uint256 i = 0; i < k; i++) r.winner[i] = Mechanism.NONE;
        } else {
            uint256[] memory bar = new uint256[](k);
            for (uint256 i = 0; i < k; i++) {
                bar[i] = Mechanism.criticalPrice(sheets, k, i);
            }
            (uint256[] memory winner, uint256[] memory pivot) = Mechanism.vcgForward(sheets, k);
            r.bar = bar;
            r.winner = winner;
            r.pivot = pivot;
        }
        emit Cleared(e, r.batch, r.bar, r.winner, r.pivot);
    }

    /// The keeper pays the discovered bar (plus the improvement premium) and
    /// stays. Their own valuation appears nowhere in this number.
    function keep(uint256 slot) external payable {
        uint256 e = currentEpoch();
        Round storage r = rounds[e];
        require(r.cleared && _inClear(), "not settled phase");
        uint256 pid = r.batch[slot];
        Parcel storage p = parcels[pid];
        require(msg.sender == p.keeper, "keeper only");
        require(!r.settled[slot], "settled");
        uint256 premium = (uint256(p.improvements) * IMPROVEMENT_PREMIUM_BPS) / 10_000;
        require(msg.value == r.bar[slot] + premium, "pay the bar + premium");
        r.settled[slot] = true;
        p.rent = uint128(r.bar[slot]);
        emit Kept(e, pid, r.bar[slot], premium);
    }

    /// A keeper who declines is bought out: the VCG winner pays their pivot
    /// as first rent, plus the keeper's own declared improvement value. The
    /// declared number cuts both ways — that's what keeps it honest.
    function claim(uint256 epoch, uint256 slot) external payable {
        require(currentEpoch() > epoch, "epoch still open");
        Round storage r = rounds[epoch];
        require(r.cleared && !r.settled[slot], "not claimable");
        uint256 w = r.winner[slot];
        require(w != Mechanism.NONE && r.sheetOwner[w] == msg.sender, "winner only");
        uint256 pid = r.batch[slot];
        Parcel storage p = parcels[pid];
        uint256 buyout = p.improvements;
        require(msg.value == r.pivot[slot] + buyout, "pivot + buyout");
        r.settled[slot] = true;
        address old = p.keeper;
        p.keeper = msg.sender;
        p.rent = uint128(r.pivot[slot]);
        emit Claimed(epoch, pid, msg.sender, r.pivot[slot], buyout);
        if (buyout > 0 && old != address(0)) {
            (bool ok,) = old.call{value: buyout}("");
            require(ok, "buyout transfer");
        }
    }

    /// The improvement clause: declare what your structures are worth. You
    /// pay a premium on this number every keep, and you are bought out at
    /// exactly this number if you ever walk. Declare low, be cheaply bought
    /// out; declare high, pay for the honor. No appraiser here either.
    function declareImprovements(uint256 parcelId, uint128 value) external {
        Parcel storage p = parcels[parcelId];
        require(msg.sender == p.keeper, "keeper only");
        p.improvements = value;
        emit ImprovementsDeclared(parcelId, value);
    }

    // ── the treasury ────────────────────────────────────────────────────────

    /// The dividend default: below any slate ambition, the land simply pays
    /// everyone. No vote needed, ever. (Push-payment to a bounded, attested
    /// member set — a reference simplification; production wants pull-based
    /// accounting.)
    function payDividend() external {
        require(msg.sender == steward, "steward only");
        uint256 n = members.length;
        require(n > 0, "no members");
        uint256 share = address(this).balance / n;
        require(share > 0, "nothing to pay");
        for (uint256 i = 0; i < n; i++) {
            (bool ok,) = members[i].call{value: share}("");
            require(ok, "dividend transfer");
        }
        emit DividendPaid(share, n);
    }

    /// Move budget to a Slate (door ②) for a procurement round. The rent
    /// pays for the works; the works raise the land; the rise comes back
    /// through door ① next epoch. The George loop, in three contracts.
    function fundSlate(address payable slate, uint256 amount) external {
        require(msg.sender == steward, "steward only");
        (bool ok,) = slate.call{value: amount}("");
        require(ok, "fund transfer");
        emit SlateFunded(slate, amount);
    }

    receive() external payable {}
}
