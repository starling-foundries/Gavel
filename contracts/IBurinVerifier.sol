// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IBurinVerifier — the seam where Burin meets the chain.
///
/// Burin (github.com/starling-foundries/Burin) binds WHAT happened to WHERE
/// (a deterministic equal-area rHEALPix cell) and WHEN, in one signed seal
/// that verifies offline:
///
///     seal = sign_K( Poseidon( DOMAIN ‖ commitment ‖ [cell] ‖ [time] ) )
///
/// The Slate door pays a provider only when delivery is witnessed at the
/// agreed place and window. This interface is that check. Implementations,
/// in ascending trustlessness:
///
///   1. StewardVerifier (bundled below): the steward attests. This is the
///      v0 community-land-trust posture — the trust already holds title, so
///      it is already trusted this far; the published transcript keeps it
///      honest after the fact.
///   2. Optimistic: anyone posts the seal bytes; a challenge window lets
///      anyone run Burin's offline verifier and prove fraud (equivocation
///      produces self-verifying fraud proofs — no consensus needed).
///   3. Validity proof: a Poseidon/PLONK verifier checks the seal in-EVM.
///      (On Poseidon-native chains this is nearly free.)
interface IBurinVerifier {
    /// @param sealHash  keccak256 of the canonical Burin seal JSON bytes.
    /// @param what      the slate item's description hash the seal must witness.
    /// @return ok       true when the seal genuinely witnesses `what`.
    function verify(bytes32 sealHash, bytes32 what) external view returns (bool ok);
}

/// The v0 implementation: a named human vouches, and the record remembers.
contract StewardVerifier is IBurinVerifier {
    address public immutable steward;
    mapping(bytes32 => mapping(bytes32 => bool)) public attested;

    event DeliveryAttested(bytes32 indexed sealHash, bytes32 indexed what);

    constructor(address steward_) {
        steward = steward_;
    }

    /// The steward has run `burin.kernel verify` offline against the real
    /// seal and vouches for it here. The sealHash goes in the public record,
    /// so a lying steward is catchable forever — a memory, not an authority.
    function attest(bytes32 sealHash, bytes32 what) external {
        require(msg.sender == steward, "steward only");
        attested[sealHash][what] = true;
        emit DeliveryAttested(sealHash, what);
    }

    function verify(bytes32 sealHash, bytes32 what) external view returns (bool) {
        return attested[sealHash][what];
    }
}
