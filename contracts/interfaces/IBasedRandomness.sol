// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title IBasedRandomness
 * @notice Interface for BasedRandomness on-chain randomness generation
 * @dev This interface ensures backward compatibility with V1
 */
interface IBasedRandomness {
    /**
     * @notice Prepare a request for random numbers
     * @param maxNumber Maximum value for generated numbers
     * @param count Number of random numbers to generate
     * @param initialCumulativeHash Initial entropy hash
     * @param includeZero Whether to include 0 in the range
     * @param idOwner Address to own the request (address(0) = msg.sender)
     * @param extraSecurity Additional blocks to wait before generation
     * @param baseEntropyHash Base entropy (or ZK mode flag)
     * @return requestId Unique identifier for this request
     */
    function prepareRandomNumbers(
        uint256 maxNumber,
        uint256 count,
        bytes32 initialCumulativeHash,
        bool includeZero,
        address idOwner,
        uint256 extraSecurity,
        bytes32 baseEntropyHash
    ) external returns (bytes32 requestId);

    /**
     * @notice Generate random numbers for a prepared request
     * @param requestId The request identifier
     * @return randomNumbers Array of generated random numbers
     */
    function generateRandomNumbers(bytes32 requestId)
        external
        returns (uint256[] memory randomNumbers);
}
