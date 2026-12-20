// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {DeployOutsideVerifiersScript, OutsideVerifierDeployment} from "../../script/DeployOutsideVerifiers.s.sol";
import {SeedKernelScript} from "../../script/SeedKernel.s.sol";
import {ILeanSphincs, LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";

contract OutsideVerifierHarness is OutsideVerifierDeployment {
    function deploy(uint256 index) external returns (address) {
        return _deployOutsideVerifier(vm.readFile(OUTSIDE_VERIFIERS), index);
    }
}

/// @dev Verifiers deployed from bytecode this project doesn't build (`deployments/outside-verifiers.json`): each sits
///      at the address its init code and salt label give under the canonical deployer, which addresses.json records,
///      and is deployed only where the code it leaves hashes to its entry's runtime code hash. The one entry today is
///      the leanSPHINCS verifier (`ethereum/lean-sphincs`), which LeanSphincsAdapter calls, at an address of its own
///      beside the adapter's, deployed on development chains only.
contract OutsideVerifiersTest is Test {
    string private manifest;
    string private deployments;

    function setUp() public {
        vm.chainId(10);
        manifest = vm.readFile("deployments/outside-verifiers.json");
        deployments = vm.readFile("deployments/addresses.json");
    }

    function testEachSitsWhereItsBytecodeLandsAndIsRecorded() public view {
        assertEq(vm.parseJsonAddress(manifest, ".create2.factory"), CREATE2_FACTORY);
        assertEq(vm.parseJsonString(manifest, ".contracts[0].key"), "leanSphincsVerifier");
        assertFalse(vm.keyExistsJson(manifest, ".contracts[1]"));
        bytes memory initCode = vm.parseJsonBytes(manifest, ".contracts[0].init_code");
        address expected = vm.computeCreate2Address(
            keccak256(bytes(vm.parseJsonString(manifest, ".contracts[0].salt_label"))), keccak256(initCode)
        );
        assertEq(vm.parseJsonAddress(manifest, ".contracts[0].expected_address"), expected);
        assertEq(vm.parseJsonAddress(deployments, ".contracts.leanSphincsVerifier.address"), expected);
        assertNotEq(vm.parseJsonAddress(deployments, ".contracts.leanSphincsAdapter.address"), expected);
    }

    function testTheVerifierVerifiesItsKnownAnswer() public {
        address deployed = new OutsideVerifierHarness().deploy(0);
        assertEq(deployed.codehash, vm.parseJsonBytes32(manifest, ".contracts[0].runtime_code_hash"));
        string memory vectors = vm.readFile("test/fixtures/leanSphincs.json");
        // The message is the 32-byte hash followed by eight zero bytes, as LeanSphincsAdapter sends it.
        bytes memory message = abi.encodePacked(vm.parseJsonBytes32(vectors, ".message"), bytes8(0));
        assertTrue(
            ILeanSphincs(deployed)
                .verify(vm.parseJsonBytes(vectors, ".publicKey"), message, vm.parseJsonBytes(vectors, ".signature"))
        );
        // A second run finds it and sends nothing.
        vm.expectCall(CREATE2_FACTORY, "", 0);
        assertEq(new OutsideVerifierHarness().deploy(0), deployed);
    }

    function testOtherCodeAtItsAddressIsRefused() public {
        address expected = vm.parseJsonAddress(manifest, ".contracts[0].expected_address");
        vm.etch(expected, type(OutsideVerifierHarness).runtimeCode);
        OutsideVerifierHarness harness = new OutsideVerifierHarness();
        vm.expectRevert(bytes("Unexpected verifier code"));
        harness.deploy(0);
    }

    function testTheDeployScriptLeavesADevelopmentOnlyVerifierUndeployed() public {
        assertTrue(vm.parseJsonBool(manifest, ".contracts[0].development_only"));
        vm.expectCall(CREATE2_FACTORY, "", 0);
        new DeployOutsideVerifiersScript().run();
        assertEq(vm.parseJsonAddress(manifest, ".contracts[0].expected_address").code.length, 0);
    }

    function testTheDeployScriptDeploysADevelopmentOnlyVerifierOnADevelopmentChain() public {
        vm.chainId(31337);
        new DeployOutsideVerifiersScript().run();
        address expected = vm.parseJsonAddress(manifest, ".contracts[0].expected_address");
        assertEq(expected.codehash, vm.parseJsonBytes32(manifest, ".contracts[0].runtime_code_hash"));
    }

    function testStagingSeedsTheVerifierAndAdapterOnAFreshFork() public {
        vm.chainId(31337);
        new SeedKernelScript().seedWalletVerifiers();
        address verifier = vm.parseJsonAddress(deployments, ".contracts.leanSphincsVerifier.address");
        assertEq(verifier.codehash, vm.parseJsonBytes32(manifest, ".contracts[0].runtime_code_hash"));
        address adapter = vm.parseJsonAddress(deployments, ".contracts.leanSphincsAdapter.address");
        assertEq(adapter.codehash, keccak256(type(LeanSphincsAdapter).runtimeCode));
    }

    function testStagingSeedsTheMissingAdapterOnAResumedFork() public {
        vm.chainId(31337);
        new DeployOutsideVerifiersScript().run();
        address adapter = vm.parseJsonAddress(deployments, ".contracts.leanSphincsAdapter.address");
        assertEq(adapter.code.length, 0);

        SeedKernelScript seed = new SeedKernelScript();
        seed.seedWalletVerifiers();
        assertEq(adapter.codehash, keccak256(type(LeanSphincsAdapter).runtimeCode));
        vm.expectCall(CREATE2_FACTORY, "", 0);
        seed.seedWalletVerifiers();
    }

    function testStagingSeedRefusesBase() public {
        vm.chainId(8453);
        SeedKernelScript seed = new SeedKernelScript();
        vm.expectRevert("Expected a development chain");
        seed.seedWalletVerifiers();
    }
}
