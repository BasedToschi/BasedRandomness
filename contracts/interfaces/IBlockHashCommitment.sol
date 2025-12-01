// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title IBlockHashCommitment
 * @dev Interface for block hash Merkle tree commitment system
 */
interface IBlockHashCommitment {

    /**
     * @dev Emitted when a new block hash is appended to the tree
     * @param blockNumber The block number that was appended
     * @param blockHash The hash of the appended block
     * @param newRoot The updated Merkle root after append
     */
    event BlockAppended(uint256 indexed blockNumber, bytes32 blockHash, bytes32 newRoot);

    /**
     * @dev Current Merkle root of the block hash tree
     */
    function root() external view returns (bytes32);

    /**
     * @dev Latest block number that has been committed
     */
    function latestBlock() external view returns (uint256);

    // ═══════════════════════════════════════════════════════════════════
    // APPEND FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @dev Append a single block hash to the tree
     * @param blockNumber Block number to append (must be latestBlock + 1)
     *
     * Requirements:
     * - blockNumber must be latestBlock + 1 (sequential)
     * - blockNumber must be < block.number (can't append current/future)
     * - blockhash(blockNumber) must be available (within last 256 blocks)
     * - Tree must not be full (< MAX_BLOCKS)
     */
    function append(uint256 blockNumber) external;

    /**
     * @dev Append multiple block hashes in a single transaction
     * @param blockNumbers Array of block numbers to append (must be sequential)
     *
     * Requirements:
     * - Same as append() for each block
     * - All blocks must be sequential
     */
    function batchAppend(uint256[] calldata blockNumbers) external;════════════════════════════════════

    /**
     * @dev Get the current Merkle root
     * @return Current root of the block hash tree
     */
    function getRoot() external view returns (bytes32);

    /**
     * @dev Get the number of blocks committed to the tree
     * @return Total count of committed blocks
     */
    function getBlockCount() external view returns (uint256);

    /**
     * @dev Check if a specific block has been committed
     * @param blockNumber Block number to check
     * @return True if block is in the committed range
     */
    function isBlockCommitted(uint256 blockNumber) external view returns (bool);
}
