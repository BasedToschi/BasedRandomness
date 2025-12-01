import { ethers } from 'ethers';
import { config } from 'dotenv';
import { NoirProver } from './prover.js';
import { BlockHashMerkleTree } from './merkle-tree.js';

config();

/**
 * Keeper Bot for BasedRandomness ZK Mode
 */

// Contract ABIs (minimal - just what we need)
const BASED_RANDOMNESS_ABI = [
  'event RandomNumberRequested(bytes32 indexed requestId, address indexed requester, uint256 count)',
  'event ZkRandomnessGenerated(bytes32 indexed requestId, address indexed requester, bytes32 randSeed)',
  'function randomRequests(bytes32) view returns (uint64 requestBlock, address requester, uint120 maxNumber, bool includeZero, uint16 count, uint8 extraSecurity, bool useZk, bytes32 blockRoot, uint16 windowSize)',
  'function generateRandomNumbersZk(bytes32 requestId, bytes32 randSeed, bytes calldata proof) returns (uint256[] memory)',
  'function isRequestReady(bytes32 requestId) view returns (bool)',
];

const BLOCK_HASH_COMMITMENT_ABI = [
  'event BlockAppended(uint256 indexed blockNumber, bytes32 blockHash, bytes32 newRoot)',
  'function latestBlock() view returns (uint256)',
  'function startBlock() view returns (uint256)',
  'function getRoot() view returns (bytes32)',
];

interface PendingRequest {
  requestId: string;
  requestBlock: bigint;
  requester: string;
  blockRoot: string;
  windowSize: bigint;
  processed: boolean;
}

export class KeeperBot {
  private provider: ethers.Provider;
  private wallet: ethers.Wallet;
  private randomnessContract: ethers.Contract;
  private commitmentContract: ethers.Contract;
  private prover: NoirProver;
  private pendingRequests: Map<string, PendingRequest>;
  private blockHashCache: Map<number, string>;

  constructor(
    rpcUrl: string,
    privateKey: string,
    randomnessAddress: string,
    commitmentAddress: string
  ) {
    this.provider = new ethers.JsonRpcProvider(rpcUrl);
    this.wallet = new ethers.Wallet(privateKey, this.provider);
    this.randomnessContract = new ethers.Contract(
      randomnessAddress,
      BASED_RANDOMNESS_ABI,
      this.wallet
    );
    this.commitmentContract = new ethers.Contract(
      commitmentAddress,
      BLOCK_HASH_COMMITMENT_ABI,
      this.provider
    );
    this.prover = new NoirProver();
    this.pendingRequests = new Map();
    this.blockHashCache = new Map();

    console.log('🤖 Keeper Bot initialized');
    console.log('   Wallet:', this.wallet.address);
    console.log('   BasedRandomnessV2:', randomnessAddress);
    console.log('   BlockHashCommitment:', commitmentAddress);
  }

  /**
   * Start the keeper bot
   */
  async start(): Promise<void> {
    console.log('\n🚀 Starting keeper bot...\n');

    // Initialize prover
    await this.prover.initialize();

    // Listen for new requests
    this.randomnessContract.on(
      'RandomNumberRequested',
      async (requestId: string, requester: string, count: bigint) => {
        console.log('🔔 New request detected:', {
          requestId: requestId.slice(0, 10) + '...',
          requester,
          count: count.toString(),
        });

        await this.handleNewRequest(requestId);
      }
    );

    // Poll for pending requests periodically
    setInterval(() => this.processPendingRequests(), 30_000); // Every 30 seconds

    console.log('✅ Keeper bot running. Listening for requests...\n');
  }

  /**
   * Handle a new randomness request
   */
  private async handleNewRequest(requestId: string): Promise<void> {
    try {
      // Fetch request details
      const request = await this.randomnessContract.randomRequests(requestId);

      // Only handle ZK mode requests
      if (!request.useZk) {
        console.log('   ⏭️  Skipping (not ZK mode)\n');
        return;
      }

      console.log('   ✓ ZK request confirmed');
      console.log('   Window size:', request.windowSize.toString());

      // Store in pending requests
      this.pendingRequests.set(requestId, {
        requestId,
        requestBlock: request.requestBlock,
        requester: request.requester,
        blockRoot: request.blockRoot,
        windowSize: request.windowSize,
        processed: false,
      });

      console.log('   ✓ Added to pending queue\n');
    } catch (error) {
      console.error('   ❌ Error handling request:', error);
    }
  }


  private async processPendingRequests(): Promise<void> {
    for (const [requestId, request] of this.pendingRequests) {
      if (request.processed) continue;

      try {
        // Check if request is ready
        const isReady = await this.randomnessContract.isRequestReady(requestId);
        if (!isReady) {
          continue;
        }

        console.log('⚡ Processing ready request:', requestId.slice(0, 10) + '...');

        const tree = await this.buildMerkleTree();

        // In production, use secure randomness
        const randomIndex = Math.floor(Math.random() * Number(request.windowSize));

        console.log('   Selected block index:', randomIndex);

        // Generate proof
        const proof = await this.prover.generateProofFromTree(
          tree,
          request.requestBlock,
          request.windowSize,
          randomIndex
        );

        console.log('   Proof generated, submitting to chain...');

        // Submit proof
        const tx = await this.randomnessContract.generateRandomNumbersZk(
          requestId,
          proof.randSeed,
          proof.proof
        );

        console.log('   Transaction sent:', tx.hash);

        const receipt = await tx.wait();
        console.log('   ✅ Transaction confirmed (block', receipt.blockNumber, ')');

        // Mark as processed
        request.processed = true;
        console.log('');
      } catch (error) {
        console.error('   ❌ Error processing request:', error);
      }
    }

    // Clean up processed requests
    for (const [requestId, request] of this.pendingRequests) {
      if (request.processed) {
        this.pendingRequests.delete(requestId);
      }
    }
  }


  private async buildMerkleTree(): Promise<BlockHashMerkleTree> {
    const tree = new BlockHashMerkleTree();

    const latestBlock = await this.commitmentContract.latestBlock();
    const startBlock = await this.commitmentContract.startBlock();

    console.log('   Building Merkle tree...');
    console.log('     Start block:', startBlock.toString());
    console.log('     Latest block:', latestBlock.toString());

    for (let i = startBlock; i <= latestBlock; i++) {
      const blockHash = await this.getBlockHash(Number(i));
      tree.append(blockHash);
    }

    const root = tree.computeRoot();
    const onChainRoot = await this.commitmentContract.getRoot();

    console.log('     Computed root:', root.slice(0, 20) + '...');
    console.log('     On-chain root:', onChainRoot.slice(0, 20) + '...');

    if (root.toLowerCase() !== onChainRoot.toLowerCase()) {
      throw new Error('Merkle root mismatch! Tree computation error.');
    }

    console.log('     ✓ Root verified');

    return tree;
  }


  private async getBlockHash(blockNumber: number): Promise<string> {
    if (this.blockHashCache.has(blockNumber)) {
      return this.blockHashCache.get(blockNumber)!;
    }

    const block = await this.provider.getBlock(blockNumber);
    if (!block) {
      throw new Error(`Block ${blockNumber} not found`);
    }

    const blockHash = block.hash;
    this.blockHashCache.set(blockNumber, blockHash);

    return blockHash;
  }


  getStats() {
    return {
      pendingRequests: this.pendingRequests.size,
      cachedBlocks: this.blockHashCache.size,
      walletAddress: this.wallet.address,
    };
  }
}

/**
 * CLI usage
 */
if (import.meta.url === `file://${process.argv[1]}`) {
  (async () => {
    const RPC_URL = process.env.RPC_URL;
    const PRIVATE_KEY = process.env.PRIVATE_KEY;
    const RANDOMNESS_ADDRESS = process.env.RANDOMNESS_ADDRESS;
    const COMMITMENT_ADDRESS = process.env.COMMITMENT_ADDRESS;

    if (!RPC_URL || !PRIVATE_KEY || !RANDOMNESS_ADDRESS || !COMMITMENT_ADDRESS) {
      console.error('❌ Missing environment variables. Please set:');
      console.error('   - RPC_URL');
      console.error('   - PRIVATE_KEY');
      console.error('   - RANDOMNESS_ADDRESS');
      console.error('   - COMMITMENT_ADDRESS');
      process.exit(1);
    }

    try {
      const keeper = new KeeperBot(
        RPC_URL,
        PRIVATE_KEY,
        RANDOMNESS_ADDRESS,
        COMMITMENT_ADDRESS
      );

      await keeper.start();

      // Keep process alive
      process.on('SIGINT', () => {
        console.log('\n\n👋 Keeper bot shutting down...');
        console.log('   Final stats:', keeper.getStats());
        process.exit(0);
      });
    } catch (error) {
      console.error('❌ Fatal error:', error);
      process.exit(1);
    }
  })();
}
