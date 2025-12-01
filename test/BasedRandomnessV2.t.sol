// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Test.sol";
import "../contracts/BasedRandomnessV2.sol";
import "../contracts/BlockHashCommitment.sol";
import "../contracts/BlockRngVerifierMock.sol";

/**
 * @dev Mock ERC20 token for testing
 */
contract MockERC20 {
    mapping(address => uint256) public balanceOf;
    uint256 public totalSupply;

    constructor(uint256 _initialSupply) {
        totalSupply = _initialSupply;
    }

    function setBalance(address account, uint256 amount) external {
        balanceOf[account] = amount;
    }
}

/**
 * @title BasedRandomnessV2 Integration Tests
 * @notice Tests for BasedRandomness with ZK mode support
 */
contract BasedRandomnessV2Test is Test {
    BasedRandomnessV2 public rng;
    BlockHashCommitment public commitment;
    BlockRngVerifierMock public verifier;
    MockERC20 public usdc;
    MockERC20 public weth;

    // Mock DEX addresses
    address public uniV2;
    address public uniV3;
    address public uniV4;

    address user = address(0x123);

    function setUp() public {
        // Deploy mock tokens
        usdc = new MockERC20(1_000_000e6);  // 1M USDC
        weth = new MockERC20(1_000e18);     // 1000 WETH

        // Deploy mock DEX pools
        uniV2 = address(new MockERC20(0));
        uniV3 = address(new MockERC20(0));
        uniV4 = address(new MockERC20(0));

        // Set some balances for pools (for entropy generation)
        usdc.setBalance(uniV2, 100_000e6);
        weth.setBalance(uniV2, 50e18);
        usdc.setBalance(uniV3, 200_000e6);
        weth.setBalance(uniV3, 100e18);
        usdc.setBalance(uniV4, 150_000e6);
        weth.setBalance(uniV4, 75e18);

        // Deploy contracts (using mock verifier for testing)
        commitment = new BlockHashCommitment(block.number);
        verifier = new BlockRngVerifierMock();
        rng = new BasedRandomnessV2(
            address(usdc),
            address(weth),
            uniV2,
            uniV3,
            uniV4,
            address(commitment),
            address(verifier)
        );

        vm.label(address(rng), "BasedRandomnessV2");
        vm.label(address(commitment), "BlockHashCommitment");
        vm.label(address(verifier), "HonkVerifier");
        vm.label(user, "User");
    }

    function test_ClassicMode_PrepareRandomNumbers() public {
        vm.startPrank(user);

        bytes32 requestId = rng.prepareRandomNumbers(
            100,            // maxNumber
            5,              // count
            bytes32(0),     // initialCumulativeHash
            false,          // includeZero
            address(0),     // idOwner (use msg.sender)
            0,              // extraSecurity
            bytes32(0)      // baseEntropyHash (auto-generate)
        );

        assertNotEq(requestId, bytes32(0), "Request ID should not be zero");

        // Check request was stored
        (
            uint64 requestBlock,
            address requester,
            uint120 maxNumber,
            bool includeZero,
            uint16 count,
            uint8 extraSecurity,
            bool useZk,
            ,
        ) = rng.randomRequests(requestId);

        assertEq(requestBlock, block.number, "Request block mismatch");
        assertEq(requester, user, "Requester mismatch");
        assertEq(maxNumber, 100, "Max number mismatch");
        assertEq(count, 5, "Count mismatch");
        assertFalse(useZk, "Should not use ZK mode");

        vm.stopPrank();
    }

    function test_ClassicMode_GenerateRandomNumbers() public {
        vm.startPrank(user);

        // Prepare request
        bytes32 requestId = rng.prepareRandomNumbers(
            100, 5, bytes32(0), false, address(0), 0, bytes32(0)
        );

        // Roll forward 4 blocks
        vm.roll(block.number + 4);

        // Generate random numbers
        uint256[] memory numbers = rng.generateRandomNumbers(requestId);

        assertEq(numbers.length, 5, "Should generate 5 numbers");
        for (uint i = 0; i < numbers.length; i++) {
            assertLe(numbers[i], 100, "Number should be <= maxNumber");
            assertGt(numbers[i], 0, "Number should be > 0 (includeZero=false)");
        }

        vm.stopPrank();
    }

    function test_ZkMode_PrepareWithValidWindow() public {
        // Append some block hashes first
        for (uint i = 0; i < 10; i++) {
            vm.roll(block.number + 1);
            commitment.append(block.number - 1);
        }

        vm.startPrank(user);

        // Encode ZK mode: high bit set + window size
        uint256 windowSize = 200;
        bytes32 zkMode = bytes32((1 << 255) | windowSize);

        bytes32 requestId = rng.prepareRandomNumbers(
            100,        // maxNumber
            5,          // count
            bytes32(0), // initialCumulativeHash
            false,      // includeZero
            address(0), // idOwner
            0,          // extraSecurity
            zkMode      // Enable ZK mode
        );

        // Check ZK mode was enabled
        (,,,,,, bool useZk, bytes32 blockRoot, uint16 storedWindowSize) =
            rng.randomRequests(requestId);

        assertTrue(useZk, "Should use ZK mode");
        assertNotEq(blockRoot, bytes32(0), "Block root should be set");
        assertEq(storedWindowSize, windowSize, "Window size mismatch");

        vm.stopPrank();
    }

    function test_ZkMode_RejectSmallWindow() public {
        vm.startPrank(user);

        // Window size too small (< 64)
        bytes32 zkMode = bytes32(uint256((1 << 255) | 32));

        vm.expectRevert("Window size too small");
        rng.prepareRandomNumbers(
            100, 5, bytes32(0), false, address(0), 0, zkMode
        );

        vm.stopPrank();
    }

    function test_ZkMode_RejectLargeWindow() public {
        vm.startPrank(user);

        // Window size too large (> 512)
        bytes32 zkMode = bytes32(uint256((1 << 255) | 1000));

        vm.expectRevert("Window size too large");
        rng.prepareRandomNumbers(
            100, 5, bytes32(0), false, address(0), 0, zkMode
        );

        vm.stopPrank();
    }

    function test_ZkMode_GenerateWithValidProof() public {
        // Append some block hashes first
        uint256 startBlock = commitment.startBlock();
        vm.roll(startBlock + 10);

        for (uint i = 0; i < 10; i++) {
            commitment.append(startBlock + i);
        }

        vm.startPrank(user);

        // Prepare ZK request
        uint256 windowSize = 200;
        bytes32 zkMode = bytes32((1 << 255) | windowSize);

        bytes32 requestId = rng.prepareRandomNumbers(
            100,        // maxNumber
            5,          // count
            bytes32(0), // initialCumulativeHash
            false,      // includeZero
            address(0), // idOwner
            0,          // extraSecurity
            zkMode      // Enable ZK mode
        );

        // Get request details
        (uint64 requestBlock,,,,,,, bytes32 blockRoot, uint16 storedWindowSize) =
            rng.randomRequests(requestId);

        // Roll forward past the required blocks
        vm.roll(requestBlock + 4 + 1);

        // Mock random seed (in production, this would come from the ZK proof)
        bytes32 randSeed = keccak256(abi.encodePacked("mock_random_seed", block.timestamp));

        // Set verifier to accept proof
        verifier.setAlwaysPass(true);

        // Generate dummy proof
        bytes memory proof = abi.encodePacked(bytes32("dummy_proof"));

        // Generate random numbers with ZK proof
        uint256[] memory numbers = rng.generateRandomNumbersZk(requestId, randSeed, proof);

        // Verify results
        assertEq(numbers.length, 5, "Should generate 5 numbers");
        for (uint i = 0; i < numbers.length; i++) {
            assertLe(numbers[i], 100, "Number should be <= maxNumber");
            assertGt(numbers[i], 0, "Number should be > 0 (includeZero=false)");
        }

        // Verify the verifier was called
        assertEq(verifier.verificationCount(), 1, "Verifier should be called once");

        vm.stopPrank();
    }

    function test_ZkMode_RejectInvalidProof() public {
        // Append some block hashes first
        uint256 startBlock = commitment.startBlock();
        vm.roll(startBlock + 10);

        for (uint i = 0; i < 10; i++) {
            commitment.append(startBlock + i);
        }

        vm.startPrank(user);

        // Prepare ZK request
        uint256 windowSize = 200;
        bytes32 zkMode = bytes32((1 << 255) | windowSize);

        bytes32 requestId = rng.prepareRandomNumbers(
            100, 5, bytes32(0), false, address(0), 0, zkMode
        );

        // Get request details
        (uint64 requestBlock,,,,,,,,) = rng.randomRequests(requestId);

        // Roll forward past the required blocks
        vm.roll(requestBlock + 4 + 1);

        // Mock random seed
        bytes32 randSeed = keccak256(abi.encodePacked("mock_random_seed"));

        // Set verifier to REJECT proof
        verifier.setAlwaysPass(false);

        // Generate dummy proof
        bytes memory proof = abi.encodePacked(bytes32("invalid_proof"));

        // Should revert on invalid proof
        vm.expectRevert("Invalid ZK proof");
        rng.generateRandomNumbersZk(requestId, randSeed, proof);

        vm.stopPrank();
    }

    function test_ZkMode_RejectClassicModeForZkGeneration() public {
        vm.startPrank(user);

        // Prepare CLASSIC request (not ZK)
        bytes32 requestId = rng.prepareRandomNumbers(
            100, 5, bytes32(0), false, address(0), 0, bytes32(0)
        );

        // Roll forward
        vm.roll(block.number + 5);

        // Try to generate with ZK method (should fail)
        bytes32 randSeed = keccak256("seed");
        bytes memory proof = abi.encodePacked(bytes32("proof"));

        vm.expectRevert("Request is not in ZK mode");
        rng.generateRandomNumbersZk(requestId, randSeed, proof);

        vm.stopPrank();
    }

    function test_ClassicMode_RejectZkRequest() public {
        // Append some block hashes first
        uint256 startBlock = commitment.startBlock();
        vm.roll(startBlock + 10);

        for (uint i = 0; i < 10; i++) {
            commitment.append(startBlock + i);
        }

        vm.startPrank(user);

        // Prepare ZK request
        uint256 windowSize = 200;
        bytes32 zkMode = bytes32((1 << 255) | windowSize);

        bytes32 requestId = rng.prepareRandomNumbers(
            100, 5, bytes32(0), false, address(0), 0, zkMode
        );

        // Roll forward
        vm.roll(block.number + 5);

        // Try to generate with classic method (should fail)
        vm.expectRevert("Use generateRandomNumbersZk for ZK mode requests");
        rng.generateRandomNumbers(requestId);

        vm.stopPrank();
    }

    function test_RevertWhen_InvalidMaxNumber() public {
        vm.expectRevert("Invalid maxNumber");
        rng.prepareRandomNumbers(
            0,          // maxNumber = 0 (invalid)
            5,
            bytes32(0),
            false,
            address(0),
            0,
            bytes32(0)
        );
    }

    function test_RevertWhen_InvalidCount() public {
        vm.expectRevert("Count must be greater than 0");
        rng.prepareRandomNumbers(
            100,
            0,          // count = 0 (invalid)
            bytes32(0),
            false,
            address(0),
            0,
            bytes32(0)
        );
    }

    function test_RevertWhen_CountTooLarge() public {
        vm.expectRevert("Count cannot exceed 500 for gas safety");
        rng.prepareRandomNumbers(
            100,
            501,        // count > 500 (invalid)
            bytes32(0),
            false,
            address(0),
            0,
            bytes32(0)
        );
    }

    function test_RevertWhen_RangeExhaustion() public {
        vm.expectRevert("Cannot generate more unique numbers than range allows");
        rng.prepareRandomNumbers(
            10,
            20,         // Asking for 20 numbers from 1-10 (impossible)
            bytes32(0),
            false,      // includeZero = false
            address(0),
            0,
            bytes32(0)
        );
    }

    function test_BlockHashCommitment_Append() public {
        uint256 startBlock = commitment.startBlock();
        uint256 nextBlock = startBlock;

        // Roll forward to make the block available
        vm.roll(nextBlock + 2);

        commitment.append(nextBlock);

        bytes32 root = commitment.getRoot();
        assertNotEq(root, bytes32(0), "Root should be set");
        assertEq(commitment.latestBlock(), nextBlock, "Latest block should match");
    }

    function test_BlockHashCommitment_BatchAppend() public {
        uint256 startBlock = commitment.startBlock();

        // Roll forward enough to have several blocks available
        vm.roll(startBlock + 10);

        uint256[] memory blockNumbers = new uint256[](5);
        for (uint i = 0; i < 5; i++) {
            blockNumbers[i] = startBlock + i;
        }

        commitment.batchAppend(blockNumbers);

        assertEq(commitment.latestBlock(), startBlock + 4, "Latest block should be correct");
    }
}
