// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {ERC20} from "solady/tokens/ERC20.sol";
import {ValidAfter, ValidUntil, CallType} from "src/kernel-v3/src/types/Types.sol";
import {Permission, ScopedCallPolicy, Status} from "src/policies/ScopedCallPolicy.sol";
import {SpendingLimit} from "src/hooks/SpendingLimitHook.sol";
import {IKernelV4Modules} from "./AppGrantFixture.sol";
import {SdkPermissionFixture} from "./SdkPermissionFixture.sol";

/// AppPermissionKernel.t.sol covers operation spacing, expiry, sponsorship and period changes.
/// Here the oracle is the approved rules, independent of the SDK's ABI and install encoders.
contract SdkPermissionInstallTest is SdkPermissionFixture {
    function testSdkPermissionsMatchApproval() public {
        _prepare();
        for (uint256 i; i < 4; ++i) {
            Grant grant = Grant(i);
            Permission[] memory rules = _approved(grant);
            vm.recordLogs();
            bytes4 id = _installGrant(grant);
            _checkRules(id, rules);
            _checkModules(id, grant);
        }
    }

    function _approved(Grant grant) private view returns (Permission[] memory rules) {
        if (grant == Grant.Checkout) {
            rules = new Permission[](3);
            rules[0] = _tokenRule(address(0), ERC20.approve.selector, PRODUCTS);
            // buy and pay both name the account as buyer and accept native payment.
            rules[1] = _tokenRule(PRODUCTS, 0xb4d935da, account);
            rules[2] = _tokenRule(PRODUCTS, 0xe7b4aee8, account);
            rules[1].valueLimit = rules[2].valueLimit = type(uint256).max;
        } else if (grant == Grant.Permit2) {
            rules = new Permission[](2);
            rules[0] = _permit2Rule(TOKEN, SPENDER);
            rules[1] = _permit2ApprovalRule(TOKEN);
        } else {
            rules = new Permission[](1);
            rules[0] =
                grant == Grant.Native ? _nativeRule(RECIPIENT) : _tokenRule(TOKEN, ERC20.transfer.selector, RECIPIENT);
        }
    }

    function _checkRules(bytes4 id, Permission[] memory expected) private {
        // The event covers the complete list, including any unexpected extra rule.
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 events;
        for (uint256 i; i < logs.length; ++i) {
            Vm.Log memory entry = logs[i];
            if (
                entry.emitter != address(callPolicy)
                    || entry.topics[0] != ScopedCallPolicy.ConfigurationInstalled.selector
            ) continue;
            ++events;
            assertEq(entry.topics[1], bytes32(id));
            assertEq(entry.topics[2], bytes32(uint256(uint160(account))));
            assertEq(entry.data, abi.encode(expected));
        }
        assertEq(events, 1);
        assert(callPolicy.status(id, account) == Status.Live);
        for (uint256 i; i < expected.length; ++i) {
            Permission memory rule = expected[i];
            assertNotEq(rule.target, account);
            assert(CallType.unwrap(rule.callType) == 0);
            bytes32 key = keccak256(abi.encodePacked(rule.callType, rule.target, rule.selector));
            assertEq(callPolicy.encodedPermissions(id, key, account), abi.encode(rule.valueLimit, rule.rules));
        }
    }

    function _checkModules(bytes4 id, Grant grant) private view {
        IKernelV4Modules.ValidationInfo memory info = _validationInfo(account, id);
        assertTrue(info.installed);
        assertEq(info.policies.length, grant == Grant.Checkout ? 2 : grant == Grant.Permit2 ? 5 : 4);
        assertEq(info.policies[0], address(callPolicy));
        assertEq(info.policies[1], address(timestampPolicy));
        (ValidAfter start, ValidUntil end) = timestampPolicy.timestampPolicyConfig(id, account);
        assertEq(ValidAfter.unwrap(start), validAfter);
        assertEq(ValidUntil.unwrap(end), validUntil);
        address key = _keyId(verifier, _key(grant));
        if (grant == Grant.Checkout) {
            assertEq(info.scopedExecutionHook, address(0));
            assertEq(info.signer, address(cosigned));
            (address session, address coSigner, bool live) = cosigned.configuration(id, account);
            assertTrue(live);
            assertEq(session, key);
            assertEq(coSigner, CO_SIGNER);
            return;
        }
        assertEq(info.signer, address(signer));
        assertEq(signer.configurationHash(id, account), keccak256(_singleOwner(key, 0)));
        (uint24 weight, uint24 threshold, address first) = signer.weightedStorage(id, account);
        assertEq(weight, 1);
        assertEq(threshold, 1);
        assertEq(first, key);
        assertEq(info.scopedExecutionHook, address(spendingLimitHook));
        assertEq(info.policies[info.policies.length - 2], address(gasPolicy));
        assertEq(info.policies[info.policies.length - 1], address(denySignaturePolicy));
        if (grant == Grant.Permit2) {
            assertEq(info.policies[2], address(rateLimitPolicy));
            (uint48 interval, uint48 count, ValidAfter from) = rateLimitPolicy.rateLimitConfigs(id, account);
            assertEq(interval, INTERVAL);
            assertEq(count, COUNT);
            assertEq(ValidAfter.unwrap(from), validAfter);
        }
        _checkLimits(id, grant);
    }

    function _checkLimits(bytes4 id, Grant grant) private view {
        bool sponsored = grant == Grant.Permit2;
        (uint128 allowed, bool enforce, address sponsor, uint48 period, uint48 window, uint128 spent) =
            gasPolicy.gasPolicyConfig(id, account);
        assertEq(allowed, sponsored ? type(uint128).max : WEEKLY_FEES);
        assertEq(enforce, sponsored);
        assertEq(sponsor, sponsored ? SPONSOR : address(0));
        assertEq(period, sponsored ? 0 : 7 days);
        assertEq(window, 0);
        assertEq(spent, 0);
        assertEq(spendingLimitHook.listLength(_hookId(id), account), 1);
        (SpendingLimit memory limit, uint256 current, uint256 used) =
            spendingLimitHook.spendingLimit(0, _hookId(id), account);
        assertEq(limit.token, grant == Grant.Native ? address(0) : TOKEN);
        assertEq(limit.allowance, grant == Grant.Native ? NATIVE_LIMIT : sponsored ? 200 : LIMIT);
        assertEq(limit.period, sponsored ? 7 days : PERIOD);
        assertEq(current, 0);
        assertEq(used, 0);
    }
}
