import { BlockHashMerkleTree, computeRandSeed } from './merkle-tree.js';
import { keccak256, toUtf8Bytes, zeroPadValue } from 'ethers';

/**
 * Test the Merkle tree implementation
 */

console.log('Testing Block Hash Merkle Tree\n');

// Create tree
const tree = new BlockHashMerkleTree();

// Add some mock block hashes
const mockBlockHashes = [
  keccak256(toUtf8Bytes('block_1')),
  keccak256(toUtf8Bytes('block_2')),
  keccak256(toUtf8Bytes('block_3')),
  keccak256(toUtf8Bytes('block_4')),
  keccak256(toUtf8Bytes('block_5')),
];

console.log('📝 Adding block hashes to tree...');
mockBlockHashes.forEach((hash, i) => {
  const index = tree.append(hash);
  console.log(`  Block ${i + 1}: ${hash.slice(0, 10)}... at index ${index}`);
});

// Compute root
const root = tree.computeRoot();
console.log(`\n🎯 Merkle Root: ${root}\n`);

// Generate proof for block 2 (index 1)
const proofIndex = 1;
console.log(`🔐 Generating Merkle proof for index ${proofIndex}...`);
const proof = tree.generateProof(proofIndex);

console.log(`  Leaf: ${proof.leaf.slice(0, 10)}...`);
console.log(`  Path indices (binary): ${proof.pathIndices.toString(2).padStart(10, '0')}`);
console.log(`  Siblings:`);
proof.path.forEach((sibling, i) => {
  console.log(`    Level ${i}: ${sibling.slice(0, 10)}...`);
});

// Verify proof
console.log(`\n✅ Verifying proof...`);
const isValid = BlockHashMerkleTree.verifyProof(
  root,
  proof.leaf,
  proof.path,
  proof.pathIndices
);

console.log(`  Proof valid: ${isValid ? '✓ YES' : '✗ NO'}`);

// Compute random seed (as would be done in circuit)
const startBlock = 100n;
const index = BigInt(proofIndex) + 1n; // Circuit uses 1-indexed
const randSeed = computeRandSeed(proof.leaf, startBlock, index);

console.log(`\nRandom Seed Computation:`);
console.log(`  Start Block: ${startBlock}`);
console.log(`  Index (1-based): ${index}`);
console.log(`  Random Seed: ${randSeed}`);

// Stats
console.log(`\n Tree Statistics:`);
const stats = tree.stats();
console.log(`Depth: ${stats.depth}`);
console.log(`Max Blocks: ${stats.maxBlocks}`);
console.log(`Current Blocks: ${stats.currentBlocks}`);
console.log(`Root: ${stats.root.slice(0, 20)}...`);

console.log(`\n Merkle tree test complete!`);
