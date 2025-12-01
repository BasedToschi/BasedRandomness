import { UltraHonkBackend } from '@aztec/bb.js';
import { Noir } from '@noir-lang/noir_js';
import { readFile } from 'fs/promises';
import { resolve, dirname } from 'path';
import { fileURLToPath } from 'url';
import { BlockHashMerkleTree, computeRandSeed } from './merkle-tree.js';
import { zeroPadValue, toBeHex } from 'ethers';

const __dirname = dirname(fileURLToPath(import.meta.url));

/**
 * ZK Proof Generator for BasedRandomness
 */

export interface ProofInputs {
  blockRoot: string;       
  startBlock: bigint;      
  windowSize: bigint;      
  index: bigint;           
  leaf: string;            
  merklePath: string[];    
  pathIndices: bigint;     
}

export interface GeneratedProof {
  proof: Uint8Array;
  publicInputs: string[];
  randSeed: string;
}

export class NoirProver {
  private noir: Noir | null = null;
  private backend: UltraHonkBackend | null = null;
  private circuitPath: string;

  constructor() {
    // Path to compiled Noir circuit
    this.circuitPath = resolve(
      __dirname,
      '../../../circuits/block_rng/target/block_rng.json'
    );
  }

  /**
   * Initialize the Noir prover
   */
  async initialize(): Promise<void> {
    console.log('🔧 Initializing Noir prover...');

    const circuitJson = await readFile(this.circuitPath, 'utf-8');
    const circuit = JSON.parse(circuitJson);

    console.log('📦 Loaded circuit:', {
      bytecode: circuit.bytecode.slice(0, 20) + '...',
      abi: Object.keys(circuit.abi).length + ' parameters',
    });

    // Create Noir instance
    this.noir = new Noir(circuit);

    // for backend
    this.backend = new UltraHonkBackend(circuit.bytecode);

    console.log('✅ Noir prover initialized\n');
  }

  /**
   * Generate ZK proof
   */
  async generateProof(inputs: ProofInputs): Promise<GeneratedProof> {
    if (!this.noir || !this.backend) {
      throw new Error('Prover not initialized. Call initialize() first.');
    }

    console.log('🔐 Generating ZK proof...');
    console.log('  Inputs:', {
      blockRoot: inputs.blockRoot.slice(0, 10) + '...',
      startBlock: inputs.startBlock.toString(),
      windowSize: inputs.windowSize.toString(),
      index: inputs.index.toString(),
      leaf: inputs.leaf.slice(0, 10) + '...',
    });

    // Compute expected rand_seed (this is what the circuit will compute)
    const randSeed = computeRandSeed(
      inputs.leaf,
      inputs.startBlock,
      inputs.index
    );

    console.log('  Expected rand_seed:', randSeed.slice(0, 20) + '...');

    // The circuit expects: (block_root, start_block, window_size, index, leaf, merkle_path, path_indices)
    const circuitInputs = {
      block_root: inputs.blockRoot,
      start_block: toBeHex(inputs.startBlock, 32),
      window_size: toBeHex(inputs.windowSize, 32),
      index: toBeHex(inputs.index, 32),
      leaf: inputs.leaf,
      merkle_path: inputs.merklePath,
      path_indices: toBeHex(inputs.pathIndices, 32),
    };

    console.log('  Circuit inputs prepared');

    const { witness } = await this.noir.execute(circuitInputs);
    console.log('  ✓ Witness generated');

    const proof = await this.backend.generateProof(witness);
    console.log('  ✓ Proof generated');

    // Public inputs for verifier (order matters!)
    // [block_root, start_block, window_size, rand_seed]
    const publicInputs = [
      inputs.blockRoot,
      toBeHex(inputs.startBlock, 32),
      toBeHex(inputs.windowSize, 32),
      randSeed,
    ];

    console.log('✅ Proof generation complete\n');

    return {
      proof: proof.proof,
      publicInputs,
      randSeed,
    };
  }

  /**
   * Verify proof (for test)
   */
  async verifyProof(proof: Uint8Array, publicInputs: string[]): Promise<boolean> {
    if (!this.backend) {
      throw new Error('Backend not initialized');
    }

    console.log('🔍 Verifying proof...');

    try {
      const isValid = await this.backend.verifyProof({
        proof,
        publicInputs: publicInputs.map((input) => input as `0x${string}`),
      });

      console.log(`  Result: ${isValid ? '✅ Valid' : '❌ Invalid'}\n`);
      return isValid;
    } catch (error) {
      console.error('  ❌ Verification failed:', error);
      return false;
    }
  }


  async generateProofFromTree(
    tree: BlockHashMerkleTree,
    startBlock: bigint,
    windowSize: bigint,
    chosenIndex: number // 0-based tree index
  ): Promise<GeneratedProof> {
    // Get Merkle proof
    const merkleProof = tree.generateProof(chosenIndex);

    // Prepare inputs
    const inputs: ProofInputs = {
      blockRoot: tree.computeRoot(),
      startBlock,
      windowSize,
      index: BigInt(chosenIndex) + 1n, // Circuit uses 1-based index
      leaf: merkleProof.leaf,
      merklePath: merkleProof.path,
      pathIndices: merkleProof.pathIndices,
    };

    return this.generateProof(inputs);
  }
}

/**
 * CLI usage example
 */
if (import.meta.url === `file://${process.argv[1]}`) {
  (async () => {
    try {
      console.log('🚀 BasedRandomness ZK Proof Generator\n');

      const prover = new NoirProver();
      await prover.initialize();

      // Example: Create a tree with mock data
      const tree = new BlockHashMerkleTree();

      // Add some mock block hashes
      const mockHashes = Array.from({ length: 10 }, (_, i) =>
        zeroPadValue(toBeHex(0x1000 + i, 32), 32)
      );

      mockHashes.forEach((hash) => tree.append(hash));

      console.log('📊 Tree created with', tree.stats().currentBlocks, 'blocks');
      console.log('   Root:', tree.computeRoot().slice(0, 20) + '...\n');

      // Generate proof for block at index 5
      const startBlock = 1000n;
      const windowSize = 200n;
      const chosenIndex = 5;

      const result = await prover.generateProofFromTree(
        tree,
        startBlock,
        windowSize,
        chosenIndex
      );

      console.log('📦 Proof Result:');
      console.log('   Proof size:', result.proof.length, 'bytes');
      console.log('   Rand seed:', result.randSeed.slice(0, 20) + '...');
      console.log('   Public inputs:', result.publicInputs.length);

      // Verify the proof
      const isValid = await prover.verifyProof(result.proof, result.publicInputs);

      if (isValid) {
        console.log('✨ Success! Proof is valid and ready to submit on-chain.');
      } else {
        console.log('❌ Error: Proof verification failed');
        process.exit(1);
      }
    } catch (error) {
      console.error('❌ Error:', error);
      process.exit(1);
    }
  })();
}
