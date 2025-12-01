use std::hash::pedersen_hash;

// Tree depth constant (1024 leaves = 2^10)
global TREE_DEPTH: u32 = 10;

fn main(
    block_root: Field,
    start_block: Field,
    window_size: Field,
    rand_seed: Field,

    index: Field,
    leaf: Field,
    merkle_path: [Field; 10],
    path_indices: u32  // Bit-packed: LSB = level 0, bit i = level i
) {
    // ===================================================================
    // Range Check: 1 <= index <= window_size
    // ===================================================================

    // Convert to u64 for comparison (safe because window_size <= 512)
    let index_u64 = index as u64;
    let window_size_u64 = window_size as u64;

    assert(index_u64 >= 1, "Index must be >= 1");
    assert(index_u64 <= window_size_u64, "Index must be <= window_size");


    let computed_root = compute_merkle_root(
        leaf,
        path_indices,
        merkle_path
    );

    assert(computed_root == block_root, "Invalid Merkle proof");

    let computed_seed = pedersen_hash([leaf, start_block, index]);

    assert(computed_seed == rand_seed, "Invalid seed computation");
}


fn compute_merkle_root(
    leaf: Field,
    path_indices: u32,
    merkle_path: [Field; 10]
) -> Field {
    let mut current_hash = leaf;

    // Walk up the tree, level by level
    for level in 0..TREE_DEPTH {
        let sibling = merkle_path[level];

        // Check if we're on the right side at this level
        let is_right = ((path_indices >> level) & 1) == 1;

        // TODO: Replace pedersen_hash with Poseidon2
        if is_right {
            // We're the right child, sibling is left
            current_hash = pedersen_hash([sibling, current_hash]);
        } else {
            // We're the left child, sibling is right
            current_hash = pedersen_hash([current_hash, sibling]);
        }
    }

    current_hash
}

/**
 * Tests for the circuit
 */
#[test]
fn test_merkle_root_computation() {
    // Simple test: leaf is its own root in a tree of depth 0

    let leaf = 12345;
    let path_indices = 0; // All left children
    let empty_path = [0; 10];

    // This will compute some hash - actual value depends on Poseidon2
    let root = compute_merkle_root(leaf, path_indices, empty_path);

    // Just verify it returns a value (real tests need proper test vectors)
    assert(root != 0);
}

#[test]
fn test_range_check_valid() {
    // Test that valid indices pass
    let start_block = 100;
    let window_size = 200;
    let index = 150; // Valid: 1 <= 150 <= 200
    let leaf = 54321;
    let merkle_path = [0; 10];
    let path_indices = 0;

    // Compute expected seed
    let expected_seed = pedersen_hash([leaf, start_block, index]);

    // For testing, set block_root to match computed root
    let test_root = compute_merkle_root(leaf, path_indices, merkle_path);

    // This should not panic
    main(test_root, start_block, window_size, expected_seed, index, leaf, merkle_path, path_indices);
}

#[test]
fn test_range_check_at_bounds() {
    // Test boundary values
    let start_block = 100;
    let window_size = 200;
    let leaf = 54321;
    let merkle_path = [0; 10];
    let path_indices = 0;

    let test_root = compute_merkle_root(leaf, path_indices, merkle_path);

    // Test index = 1 (minimum)
    let index_min = 1;
    let seed_min = pedersen_hash([leaf, start_block, index_min]);
    main(test_root, start_block, window_size, seed_min, index_min, leaf, merkle_path, path_indices);

    // Test index = window_size (maximum)
    let index_max = window_size;
    let seed_max = pedersen_hash([leaf, start_block, index_max]);
    main(test_root, start_block, window_size, seed_max, index_max, leaf, merkle_path, path_indices);
}
