// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title BlockRngVerifierMock
 * @notice Mock ZK verifier for testing BasedRandomnessV2 integration
 *
 * WARNING: THIS IS A MOCK FOR TESTING ONLY - DO NOT USE IN PRODUCTION
 *
 * This contract simulates the interface of the real Noir-generated verifier
 * to allow testing of the BasedRandomnessV2 contract integration while we
 * resolve Barretenberg/Noir version compatibility issues.
 *
 * Real verifier generation blocked by:
 * - Noir v1.0.0-beta.15 → bb v0.68.1 version mismatch
 * - Error: "Length is too large" when running bb write_vk
 *
 */
contract BlockRngVerifierMock {
    /// @dev Toggle to control verification behavior in tests
    bool public alwaysPass = true;

    /// @dev Track verification attempts for testing
    uint256 public verificationCount;
    bytes32 public lastProofHash;
    bytes32[] public lastPublicInputs;

    event VerificationAttempted(
        bytes32 proofHash,
        bytes32[] publicInputs,
        bool result
    );

    /**
     * @notice Set whether verifier should always pass or fail
     * @dev Useful for testing failure scenarios
     */
    function setAlwaysPass(bool _alwaysPass) external {
        alwaysPass = _alwaysPass;
    }

    /**
     * @notice Mock verification function matching real verifier interface
     * @param proof The proof bytes (not validated in mock)
     * @param publicInputs Public inputs: [block_root, start_block, window_size, rand_seed]
     * @return bool Whether the proof is valid (controlled by alwaysPass flag)
     */
    function verify(
        bytes calldata proof,
        bytes32[] calldata publicInputs
    ) external returns (bool) {
        verificationCount++;
        lastProofHash = keccak256(proof);
        lastPublicInputs = publicInputs;

        // Basic sanity checks (even in mock mode)
        require(proof.length > 0, "MockVerifier: Empty proof");
        require(publicInputs.length == 4, "MockVerifier: Invalid public inputs length");

        // Validate public inputs structure (should match circuit)
        // publicInputs[0] = block_root (should not be zero)
        // publicInputs[1] = start_block
        // publicInputs[2] = window_size (should be >= 64 and <= 512)
        // publicInputs[3] = rand_seed (should not be zero)

        require(publicInputs[0] != bytes32(0), "MockVerifier: Invalid block_root");
        require(publicInputs[3] != bytes32(0), "MockVerifier: Invalid rand_seed");

        uint256 windowSize = uint256(publicInputs[2]);
        require(windowSize >= 64 && windowSize <= 512, "MockVerifier: Invalid window_size");

        emit VerificationAttempted(lastProofHash, publicInputs, alwaysPass);

        return alwaysPass;
    }

    /**
     * @notice Get the last verification attempt details
     * @return proofHash Hash of the last proof
     * @return publicInputs The last public inputs array
     * @return count Total verification attempts
     */
    function getLastVerification()
        external
        view
        returns (
            bytes32 proofHash,
            bytes32[] memory publicInputs,
            uint256 count
        )
    {
        return (lastProofHash, lastPublicInputs, verificationCount);
    }

    /**
     * @notice Reset verification counter (useful for testing)
     */
    function resetCounter() external {
        verificationCount = 0;
    }
}
