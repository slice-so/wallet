// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {DomainSignaturePolicy, SignatureDomain} from "../../src/policies/DomainSignaturePolicy.sol";
import {IKernelV4Modules} from "../AppGrant/AppGrantFixture.sol";
import {SignedMessageFixture} from "./SignedMessageFixture.sol";

/// @dev The uninstall of a DomainSignaturePolicy permission with the most domains it takes (8), as a
///      change that takes it off an account makes it: the policy's call fits the wallet SDK's budget
///      for it, cold.
contract DomainSignatureUninstallGasTest is SignedMessageFixture {
    /// @dev The SDK's budget (`sliceWalletAccountChangeGas.callGasLimit.domainSignatureUninstall`,
    ///      copied from packages/slicekit-wallet/src/rotation/estimate.ts).
    uint256 private constant DOMAIN_SIGNATURE_UNINSTALL_GAS = 200_000;
    DomainSignaturePolicy private policy;

    function setUp() public {
        _deployKernelV4();
        _owners();
        vm.warp(1_800_000_000);
        policy = new DomainSignaturePolicy();
        SignatureDomain[] memory domains = new SignatureDomain[](8);
        for (uint256 i; i < domains.length; i++) {
            domains[i] = SignatureDomain(keccak256(abi.encode("name", i)), keccak256("1"), address(uint160(0xD000 + i)));
        }
        KernelInstall[] memory packages = new KernelInstall[](ROOT_INSTALLS + 2);
        _placeRoot(packages, address(validator), _mixedConfig(2));
        packages[ROOT_INSTALLS] =
            _policyInstall(PERMISSION, address(policy), abi.encode(uint48(block.timestamp + 7 days), domains));
        packages[ROOT_INSTALLS + 1] = _signerInstall(PERMISSION, address(signer), _config(BOB, 1));
        account = kernelFactory.deploy(packages, 0);
    }

    function testTheMostDomainsUninstallWithinTheBudget() public {
        vm.cool(account);
        vm.cool(address(policy));
        vm.prank(account);
        uint256 before = gasleft();
        IKernelV4Modules(account)
            .uninstallModule(5, address(policy), abi.encode(bytes.concat(ID), abi.encodePacked(PERMISSION)));
        uint256 used = before - gasleft();
        emit log_named_uint("domain-signature uninstall, 8 domains", used);
        (,, bool retired) = policy.configuration(ID, account);
        assertTrue(retired);
        assertLe(used, DOMAIN_SIGNATURE_UNINSTALL_GAS);
    }
}
