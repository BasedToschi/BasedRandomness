/**
 * Generate Solidity Verifier Contract
 *
 * Uses @aztec/bb.js to generate a Solidity verifier from the compiled Noir circuit.
 * Based on: https://barretenberg.aztec.network/docs/how_to_guides/on-the-browser
 */

import { readFileSync, writeFileSync, existsSync } from 'fs';
import { join, dirname } from 'path';
import { fileURLToPath } from 'url';
import { UltraHonkBackend } from '@aztec/bb.js';
import type { CompiledCircuit } from '@noir-lang/types';

// ES module equivalent of __dirname
const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);

async function main() {
    console.log('🔧 Generating Solidity Verifier with @aztec/bb.js...\n');

    try {
        const targetDir = join(__dirname, '../target');
        const circuitPath = join(targetDir, 'block_rng.json');
        const contractsDir = join(__dirname, '../../../contracts');
        const outputPath = join(contractsDir, 'BlockRngVerifier.sol');

        // Check if circuit exists
        if (!existsSync(circuitPath)) {
            throw new Error(`Circuit not found at: ${circuitPath}\nRun 'nargo compile' first.`);
        }

        console.log('📂 Loading compiled circuit...');
        const circuitJson = readFileSync(circuitPath, 'utf-8');
        const circuit: CompiledCircuit = JSON.parse(circuitJson);
        console.log('Circuit loaded\n');

        console.log('🔨 Initializing UltraHonkBackend...');
        const backend = new UltraHonkBackend(circuit.bytecode);
        console.log('Backend initialized\n');

        console.log('⚡ Generating verification key (Keccak variant)...');
        // Generate VK with Keccak hash (required for Solidity)
        const vk = await backend.getVerificationKey();
        console.log('Verification key generated\n');

        console.log('⚡ Generating Solidity verifier contract...');
        const solidityContract = await backend.getSolidityVerifier();
        console.log('Verifier contract generated\n');

        console.log(`💾 Writing verifier to: ${outputPath}`);
        writeFileSync(outputPath, solidityContract);
        console.log('Verifier written successfully\n');

        const lines = solidityContract.split('\n').length;
        const size = (solidityContract.length / 1024).toFixed(2);

        console.log('Success! Verifier contract generated:\n');
        console.log(`Location: contracts/BlockRngVerifier.sol`);
        console.log(`Size: ${lines} lines (${size} KB)\n`);

        console.log('Next steps:');
        console.log('   1. Review the generated verifier contract');
        console.log('   2. Compile with Solidity compiler (enable optimization)');
        console.log('   3. Deploy BlockRngVerifier.sol to your target network');
        console.log('   4. Use the verifier address when deploying BasedRandomnessV2\n');

        // Clean up
        await backend.destroy();
        console.log('Cleanup complete\n');

    } catch (error: any) {
        console.error('\n Error generating verifier:');
        console.error(error.message || error);

        if (error.message?.includes('Circuit not found')) {
            console.error('\n Run: nargo compile');
        } else if (error.message?.includes('bytecode')) {
            console.error('\n The circuit JSON format may have changed.');
            console.error('   Try recompiling with: nargo compile --force');
        } else {
            console.error('\n Check that @aztec/bb.js is compatible with your Noir version');
            console.error('Current: @aztec/bb.js@0.58.0 with Noir 1.0.0-beta.15');
        }

        console.error('\nFor more help, see: https://barretenberg.aztec.network/docs/\n');
        process.exit(1);
    }
}

main();
