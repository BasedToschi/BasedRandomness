// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./interfaces/IBlockHashCommitment.sol";

/**
 * @title BlockHashCommitment
 * @dev Maintains a Merkle root commitment to a sequence of block hashes
 *
 * Design:
 * - Only stores root + latestBlock onchain (gas efficient)
 * - Full tree is maintained off-chain
 * - Root is trustless: derived from real blockhash() values
 * - Uses Poseidon2 hash for Merkle tree 
 *
 * Tree structure:
 * - Depth: 10 (supports 1024 blocks)
 * - Binary tree (arity 2)
 * - Leaves: block hashes converted to field elements
 */
contract BlockHashCommitment is IBlockHashCommitment {

    // ═══════════════════════════════════════════════════════════════════
    // CONSTANTS
    // ═══════════════════════════════════════════════════════════════════

    /// @dev Merkle tree depth (1024 leaves = 2^10)
    uint256 public constant TREE_DEPTH = 10;

    /// @dev Maximum number of blocks we can commit to
    uint256 public constant MAX_BLOCKS = 2 ** TREE_DEPTH; // 1024

    // ═══════════════════════════════════════════════════════════════════
    // STATE
    // ═══════════════════════════════════════════════════════════════════

    /// @inheritdoc IBlockHashCommitment
    bytes32 public root;

    /// @inheritdoc IBlockHashCommitment
    uint256 public latestBlock;

    /// @dev Starting block number (first block in tree)
    uint256 public immutable startBlock;

    // ═══════════════════════════════════════════════════════════════════
    // CONSTRUCTOR
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @dev Initialize with empty tree
     * @param _startBlock The first block number to track
     */
    constructor(uint256 _startBlock) {
        require(_startBlock > 0, "Invalid start block");
        startBlock = _startBlock;
        latestBlock = _startBlock - 1; // No blocks committed yet
        root = _computeEmptyRoot(); // Empty tree root
    }

    // ═══════════════════════════════════════════════════════════════════
    // APPEND FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @inheritdoc IBlockHashCommitment
     */
    function append(uint256 blockNumber) external {
        require(blockNumber == latestBlock + 1, "Must append sequentially");
        require(blockNumber < block.number, "Cannot append future blocks");
        require(blockNumber < startBlock + MAX_BLOCKS, "Tree is full");

        bytes32 blockHash = blockhash(blockNumber);
        require(blockHash != bytes32(0), "Block hash not available");

        // Convert block hash to field element
        uint256 leaf = uint256(blockHash);

        // Compute tree index (0-based)
        uint256 index = blockNumber - startBlock;

        // Update root incrementally
        root = _updateRoot(root, leaf, index);
        latestBlock = blockNumber;

        emit BlockAppended(blockNumber, blockHash, root);
    }

    /**
     * @inheritdoc IBlockHashCommitment
     */
    function batchAppend(uint256[] calldata blockNumbers) external {
        require(blockNumbers.length > 0, "Empty batch");

        bytes32 currentRoot = root;
        uint256 currentLatest = latestBlock;

        for (uint256 i = 0; i < blockNumbers.length; i++) {
            uint256 blockNumber = blockNumbers[i];

            require(blockNumber == currentLatest + 1, "Must append sequentially");
            require(blockNumber < block.number, "Cannot append future blocks");
            require(blockNumber < startBlock + MAX_BLOCKS, "Tree is full");

            bytes32 blockHash = blockhash(blockNumber);
            require(blockHash != bytes32(0), "Block hash not available");

            uint256 leaf = uint256(blockHash);
            uint256 index = blockNumber - startBlock;

            currentRoot = _updateRoot(currentRoot, leaf, index);
            currentLatest = blockNumber;

            emit BlockAppended(blockNumber, blockHash, currentRoot);
        }

        root = currentRoot;
        latestBlock = currentLatest;
    }

    // ═══════════════════════════════════════════════════════════════════
    // VIEW FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @inheritdoc IBlockHashCommitment
     */
    function getRoot() external view returns (bytes32) {
        return root;
    }

    /**
     * @inheritdoc IBlockHashCommitment
     */
    function getBlockCount() external view returns (uint256) {
        if (latestBlock < startBlock) return 0;
        return latestBlock - startBlock + 1;
    }

    /**
     * @inheritdoc IBlockHashCommitment
     */
    function isBlockCommitted(uint256 blockNumber) external view returns (bool) {
        return blockNumber >= startBlock && blockNumber <= latestBlock;
    }

    // ═══════════════════════════════════════════════════════════════════
    // INTERNAL FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════

    /**
     * @dev Compute root of empty tree (all zero leaves)
     * @return emptyRoot The root hash of an empty tree
     */
    function _computeEmptyRoot() internal pure returns (bytes32) {
        // For now, return zero root
        // In production, this should be the actual Poseidon2 hash of an empty tree
        // TODO: Compute proper empty tree root using Poseidon2
        return bytes32(0);
    }

    /**
     * @dev Update Merkle root by inserting a new leaf at given index
     * @param oldRoot Current root
     * @param leaf New leaf value (block hash as field element)
     * @param index Position in tree (0-based)
     * @return newRoot Updated root after insertion
     *
     * Note: This requires Poseidon2 hashing.
     * For MVP, we'll use keccak256 as a placeholder.
     * Production should use proper Poseidon2 implementation.
     */
    function _updateRoot(
        bytes32 oldRoot,
        uint256 leaf,
        uint256 index
    ) internal pure returns (bytes32 newRoot) {
        // TODO: Replace with actual Poseidon2 incremental Merkle tree update
        // For now, use keccak256 as placeholder for development

        bytes32 currentHash = bytes32(leaf);

        // Compute path up the tree
        for (uint256 level = 0; level < TREE_DEPTH; level++) {
            bool isRight = (index & (1 << level)) != 0;

            // Placeholder sibling (in production, would use proper empty hashes)
            bytes32 sibling = bytes32(0);

            if (isRight) {
                currentHash = keccak256(abi.encodePacked(sibling, currentHash));
            } else {
                currentHash = keccak256(abi.encodePacked(currentHash, sibling));
            }
        }

        return currentHash;
    }
}
