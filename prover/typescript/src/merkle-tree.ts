import { keccak256, solidityPacked, zeroPadValue, toBeHex } from 'ethers';

/**
 * Off-chain Merkle tree builder for block hashes
 * Mirrors the onchain BlockHashCommitment logic
 */

const TREE_DEPTH = 10;
const MAX_BLOCKS = 2 ** TREE_DEPTH; // 1024

export interface MerkleProof {
  leaf: string;         
  path: string[];         
  pathIndices: bigint;    
}

export class BlockHashMerkleTree {
  private leaves: Map<number, string>; // index -> block hash
  private emptyHash: string;

  constructor() {
    this.leaves = new Map();
    this.emptyHash = zeroPadValue('0x', 32);
  }


  append(blockHash: string): number {
    const index = this.leaves.size;
    if (index >= MAX_BLOCKS) {
      throw new Error(`Tree is full (max ${MAX_BLOCKS} blocks)`);
    }
    this.leaves.set(index, blockHash);
    return index;
  }


  getLeaf(index: number): string | undefined {
    return this.leaves.get(index);
  }


  computeRoot(): string {
    if (this.leaves.size === 0) {
      return this.emptyHash;
    }

    // Build tree bottom-up
    let currentLevel = new Map<number, string>();

    // Start with leaves
    for (let i = 0; i < MAX_BLOCKS; i++) {
      currentLevel.set(i, this.leaves.get(i) || this.emptyHash);
    }

    // Hash pairs up to root
    for (let level = 0; level < TREE_DEPTH; level++) {
      const nextLevel = new Map<number, string>();
      const levelSize = MAX_BLOCKS >> (level + 1);

      for (let i = 0; i < levelSize; i++) {
        const left = currentLevel.get(i * 2) || this.emptyHash;
        const right = currentLevel.get(i * 2 + 1) || this.emptyHash;

        // Use keccak256(abi.encodePacked(left, right))
        const hash = keccak256(solidityPacked(['bytes32', 'bytes32'], [left, right]));
        nextLevel.set(i, hash);
      }

      currentLevel = nextLevel;
    }

    return currentLevel.get(0) || this.emptyHash;
  }

  /**
   * Generate Merkle proof for a leaf at given index
   * This proof can be used in the Noir circuit
   */
  generateProof(index: number): MerkleProof {
    if (index < 0 || index >= MAX_BLOCKS) {
      throw new Error(`Index out of bounds: ${index}`);
    }

    const leaf = this.leaves.get(index);
    if (!leaf) {
      throw new Error(`No leaf at index ${index}`);
    }

    const path: string[] = [];
    let pathIndices = 0n;

    let currentIndex = index;

    for (let level = 0; level < TREE_DEPTH; level++) {
      const isRight = (currentIndex & 1) === 1;
      const siblingIndex = isRight ? currentIndex - 1 : currentIndex + 1;

      const sibling = this.computeNodeAtLevel(siblingIndex, level);
      path.push(sibling);

      if (isRight) {
        pathIndices |= (1n << BigInt(level));
      }

      currentIndex = Math.floor(currentIndex / 2);
    }

    return {
      leaf,
      path,
      pathIndices,
    };
  }


  private computeNodeAtLevel(index: number, level: number): string {
    if (level === 0) {
      // Leaf level
      return this.leaves.get(index) || this.emptyHash;
    }

    const leftChild = this.computeNodeAtLevel(index * 2, level - 1);
    const rightChild = this.computeNodeAtLevel(index * 2 + 1, level - 1);

    return keccak256(solidityPacked(['bytes32', 'bytes32'], [leftChild, rightChild]));
  }

  /**
   * Verify Merkle proof
   */
  static verifyProof(
    root: string,
    leaf: string,
    path: string[],
    pathIndices: bigint
  ): boolean {
    let currentHash = leaf;

    for (let i = 0; i < TREE_DEPTH; i++) {
      const sibling = path[i];
      const isRight = (pathIndices & (1n << BigInt(i))) !== 0n;

      if (isRight) {
        currentHash = keccak256(
          solidityPacked(['bytes32', 'bytes32'], [sibling, currentHash])
        );
      } else {
        currentHash = keccak256(
          solidityPacked(['bytes32', 'bytes32'], [currentHash, sibling])
        );
      }
    }

    return currentHash.toLowerCase() === root.toLowerCase();
  }

  /**
   * Get tree statistics
   */
  stats() {
    return {
      depth: TREE_DEPTH,
      maxBlocks: MAX_BLOCKS,
      currentBlocks: this.leaves.size,
      root: this.computeRoot(),
    };
  }
}

/**
 * Helper: Convert block hash bytes32 to field element
 * In prod with Poseidon2, this would be different
 */
export function blockHashToField(blockHash: string): bigint {
  return BigInt(blockHash);
}

/**
 * Helper: Compute random seed from leaf, start block, and index
 * this should match the Noir circuit: Poseidon2(leaf, start_block, index)
 * For now, using keccak256 as placeholder
 */
export function computeRandSeed(
  leaf: string,
  startBlock: bigint,
  index: bigint
): string {
  // TODO: Replace with Poseidon2 when integrated
  // for now, use keccak256 to match the placeholder
  return keccak256(
    solidityPacked(
      ['bytes32', 'uint256', 'uint256'],
      [leaf, startBlock, index]
    )
  );
}
