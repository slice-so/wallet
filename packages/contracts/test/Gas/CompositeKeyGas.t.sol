// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {console2} from "forge-std/console2.sol";
import {Vm} from "forge-std/Vm.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {P256} from "solady/utils/P256.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {Erc6492BootstrapFactory, KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {
    CallType,
    ParamCondition,
    ParamRule,
    Permission,
    ScopedCallPolicy
} from "../../src/policies/ScopedCallPolicy.sol";
import {TimelockPolicy} from "../../src/policies/TimelockPolicy.sol";
import {TimestampPolicy} from "../../src/kernel-7579-plugins-v3/policies/timestamp/src/TimestampPolicy.sol";
import {CosignedSessionSigner} from "../../src/signers/CosignedSessionSigner.sol";
import {WeightedValidator} from "../../src/validators/WeightedValidator.sol";
import {LeanSphincs} from "../../src/verifiers/LeanSphincs.sol";
import {LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";
import {LeanSphincsTestSigner} from "../utils/LeanSphincsTestSigner.sol";
import {ViemVerificationBytecode} from "../utils/ViemVerificationBytecode.sol";
import {SOLADY_P256_VERIFIER, SOLADY_P256_VERIFIER_CODE} from "../WebAuthn/SoladyP256VerifierCode.sol";
import {CallRecorder, IKernelV4Account} from "../utils/KernelV4Harness.sol";
import {GuardianSignatures} from "../WeightedOwners/GuardianSignatures.sol";
import {IWeightedMessageAccount, WeightedOwnersFixture} from "../WeightedOwners/WeightedOwnersFixture.sol";

/// @notice What composite keys cost, with real signatures on Kernel v4 and EntryPoint 0.9: each scenario's
///         verification gas (what EntryPoint measures of the operation's validation, account creation included, and
///         holds to `verificationGasLimit`), the gas of the `handleOps` call that runs it alone, the transaction's
///         (21,000, the call data at its standard rate or EIP-7623's floor, and the call), and the operation's and its
///         signature's bytes (the operation ABI-encoded, as `handleOps` takes it). Read the figures with `-vv`.
///
///         Forge runs each call a test makes as a transaction of its own (`isolate`), so the transaction's gas is
///         what it reports for the `handleOps` call, and the call's own is that less 21,000 and the call data at the
///         standard rate, the floor being under both for each `handleOps` measurement (checked).
///
///         A device is a composite key of 2 of 2, its passkey's P-256 signer and its leanSPHINCS signer, at
///         `LeanSphincsAdapter`'s manifest address. EntryPoint's validation measure is found as the least
///         `verificationGasLimit` it takes, one gas less being refused as over the limit (`AA26`), which makes that
///         least limit exactly what it measured. A limit is part of the signed operation, so each try is signed again;
///         the tests' leanSPHINCS signatures are recorded ones (`test/utils/leanSphincsFixtures.mjs`), so where one is
///         in the operation the search runs on a twin: the same operation, its leanSPHINCS verifiers accepting any
///         signature. The twin's measure plus what the real verifiers cost over the twin's, the difference of
///         EntryPoint's `actualGasUsed` for the same operation, is the operation's.
///
///         Beside them, a checkout key's payment, its leanSPHINCS session key co-signed by Slice's ECDSA key: its full
///         validation, and what an estimate with the wallet SDK's stub measures of it. And a recovery's execution with
///         the wallet SDK's fixed gas: the least call gas its rotation runs with, and the least gas limit of the
///         transaction that sends it, against the SDK's.
contract CompositeKeyGasTest is WeightedOwnersFixture {
    uint128 private constant VERIFICATION_GAS = 3_000_000;
    uint128 private constant CALL_GAS = 1_000_000;
    /// @dev PUSH4 0x024ad318 PUSH1 0xe0 SHL PUSH1 0 MSTORE PUSH1 0x20 PUSH1 0 RETURN: ERC-7913's answer to anything.
    bytes private constant ACCEPT_ALL = hex"63024ad31860e01b60005260206000f3";

    address private constant LEAN = LeanSphincs.VERIFIER;

    /// @dev The wallet SDK's budget for a root approval's verification (`getSliceWalletRootVerificationGas`,
    ///      packages/slicekit-wallet/src/rotation/estimate.ts): a leanSPHINCS signature's, beside the P-256 check's
    ///      with the chain's precompile or without it, and the account's creation where the operation deploys it (no
    ///      recovery method).
    uint256 private constant SDK_LEAN_SPHINCS = 220_000;
    uint256 private constant SDK_PRECOMPILE = 170_000;
    uint256 private constant SDK_SOLIDITY = 385_000;
    uint256 private constant SDK_DEPLOYMENT = 400_000;
    /// @dev Signatures measured without the precompile, whose P-256 check costs what its signature makes it.
    uint256 private constant SOLIDITY_SAMPLES = 8;
    /// @dev The relay's cap on an operation's verification gas (`sliceWalletRelayLimits`), which the SDK's budgets
    ///      pass where an operation creates the account with recovery.
    uint256 private constant RELAY_VERIFICATION_CAP = 1_570_000;
    /// @dev The most guardians a recovery method names (`sliceWalletRecoveryGuardianLimit`).
    uint256 private constant MAX_GUARDIANS = 16;
    /// @dev The most guardian approvals a recovery operation carries (`sliceWalletRecoveryApprovalLimit`), and the most
    ///      owners Slice ID gives a root (`sliceWalletAccountTargetOwnerLimit`).
    uint24 private constant MAX_RECOVERY_APPROVALS = 9;
    uint256 private constant MAX_ROOT_OWNERS = 16;
    /// @dev A recovery request's own nonce key (`getSliceWalletRecoveryNonceKey`), in the two bytes before a
    ///      permission nonce's sequence, and the salt of the root its rotation installs.
    uint256 private constant RECOVERY_REQUEST_KEY = 1;
    bytes32 private constant RECOVERED_ROOT_SALT = keccak256("recovered root");
    /// @dev The wallet SDK's gas for every recovery operation (`sliceWalletRecoveryOperationGas`): its call gas, and
    ///      verification for ten approvals at 60,000 and the leanSPHINCS profile's 110,000 each, beside `_op`'s 100,000
    ///      preVerificationGas and zero fees; and the gas a finish's transaction carries (`sliceWalletRecoveryFinishGas`),
    ///      for nine approvals' verification, call data and EntryPoint's 64/63 of the call gas.
    uint128 private constant SDK_RECOVERY_CALL_GAS = 300_000;
    uint128 private constant SDK_RECOVERY_VERIFICATION_GAS = 1_700_000;
    uint256 private constant SDK_RECOVERY_FINISH_GAS = 3_128_690;
    /// @dev EIP-7825's cap on a transaction's gas.
    uint256 private constant TRANSACTION_GAS_CAP = 1 << 24;
    /// @dev A checkout key: its permission, Slice's ECDSA co-signer, the deadline both sign, and the most the account
    ///      pays for an operation, which the session key signs.
    bytes4 private constant CHECKOUT = 0xc0c0a001;
    uint256 private constant CO_SIGNER = 0xC051;
    uint48 private constant VALID_UNTIL = 2_000_000_000;
    uint128 private constant MAX_ACCOUNT_FEE = 0.001 ether;
    /// @dev What the wallet SDK adds to an estimate with a checkout key's stub, which stops before the session key's
    ///      verifier (`getSliceWalletCosignedSessionVerificationGas`, packages/slicekit-wallet/src/protocol/sessionKey.ts):
    ///      30,000 and the leanSPHINCS profile's 110,000.
    uint256 private constant SDK_CHECKOUT_KEY = 140_000;
    /// @dev Kernel's dummy ECDSA signature, the co-signature in the SDK's stub.
    bytes private constant KERNEL_DUMMY_ECDSA =
        hex"fffffffffffffffffffffffffffffff0000000000000000000000000000000007aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa1c";

    struct Measured {
        uint256 verification;
        uint256 handleOps;
        uint256 transaction;
        uint256 operationBytes;
        uint256 signatureBytes;
    }

    /// @dev A recovery execution's figures: EntryPoint's verification measure, the least call gas its rotation runs
    ///      with, its transaction's gas before its refund and the refund, the least gas limit it runs under, whether it
    ///      runs under the wallet SDK's finish gas, and its call data: its bytes, nonzero bytes, the signature's bytes,
    ///      and what a transaction pays for it at the standard rate and at EIP-7623's floor.
    struct Finish {
        uint256 verification;
        uint256 callGas;
        uint256 transaction;
        uint256 refund;
        uint256 leastTransaction;
        bool runsWithSdkGas;
        uint256 callDataBytes;
        uint256 nonzero;
        uint256 signatureBytes;
        uint256 standard;
        uint256 floor;
    }

    LeanSphincsTestSigner private leanA;
    LeanSphincsTestSigner private leanB;
    /// @dev Whether leanSPHINCS signatures are the twin's, any bytes of their length.
    bool private twin;
    /// @dev The signature `_fixedSignature` gives at any limit.
    bytes private fixedSignature;

    // The scenario being measured, read by its signing function.
    address private account;
    bytes32 private configuration;
    bytes private keyA;
    bytes private keyB;
    bytes private keyC;
    address private timelock;
    address private cosigned;
    LeanSphincsTestSigner private checkoutSession;
    address private checkoutToken;
    address private checkoutProducts;
    /// @dev The guardians that sign a recovery, in ascending order of their ids: their composite keys, passkeys and
    ///      leanSPHINCS keys.
    bytes[] private approverKeys;
    uint256[] private approverPasskeys;
    LeanSphincsTestSigner[] private approverLeans;

    function setUp() public {
        _deployKernelV4();
        _owners();
        vm.etch(LEAN, type(LeanSphincsAdapter).runtimeCode);
        leanA = _leanSphincsKey(keccak256("device A"));
        leanB = _leanSphincsKey(keccak256("device B"));
    }

    // ==================== 1. One device ====================

    function test_oneDevice() public {
        keyA = _deviceKey(BOB, LEAN, leanA.publicKey());
        KernelInstall[] memory installs = _root(_one(_compositeId(keyA)), 1);
        account = kernelFactory.deploy(installs, 0);
        _report("1. one device, existing account", _op(account, 0, "", _call()), _signByDeviceA, 1);
    }

    function test_oneDeviceCreatingTheAccount() public {
        keyA = _deviceKey(BOB, LEAN, leanA.publicKey());
        KernelInstall[] memory installs = _root(_one(_compositeId(keyA)), 1);
        account = _accountAddress(installs, 0);
        _report("1. one device, account created", _op(account, 0, _initCode(installs, 0), _call()), _signByDeviceA, 1);
    }

    // ==================== 2. Three devices, one signs ====================

    function test_threeDevicesOneSigns() public {
        keyA = _deviceKey(BOB, LEAN, leanA.publicKey());
        address[] memory owners = new address[](3);
        owners[0] = _compositeId(keyA);
        owners[1] = _deviceOwner(CAROL, LEAN, abi.encodePacked(keccak256("device B's key"), bytes8(0)));
        owners[2] = _deviceOwner(ALICE, LEAN, abi.encodePacked(keccak256("device C's key"), bytes8(0)));
        account = kernelFactory.deploy(_root(owners, 1), 0);
        _report("2. three devices as three owners, one signs", _op(account, 0, "", _call()), _signByDeviceA, 1);
    }

    // ==================== 3. Plain signers ====================

    /// @dev A passkey alone as the root's one owner: the root every account had before post-quantum keys.
    function test_passkeyOnly() public {
        KernelInstall[] memory installs = new KernelInstall[](1);
        installs[0] = _rootInstall(address(validator), _passkeyRootData(BOB));
        configuration = keccak256(_passkeyRootData(BOB));
        account = kernelFactory.deploy(installs, 0);
        _report("3. passkey-only owner (one P-256 owner)", _op(account, 0, "", _call()), _signByPasskey, 0);
    }

    function test_leanSphincsOnly() public {
        address owner = _keyId(LEAN, abi.encodePacked(leanA.publicKey()));
        account = kernelFactory.deploy(_root(_one(owner), 1), 0);
        _report("3. leanSPHINCS-only owner", _op(account, 0, "", _call()), _signByLeanSphincs, 1);
    }

    // ==================== 4. Two of three people, one device each ====================

    function test_twoOfThreePeopleOneDeviceEach() public {
        keyA = _deviceKey(BOB, LEAN, leanA.publicKey());
        keyB = _deviceKey(CAROL, LEAN, leanB.publicKey());
        address[] memory owners = new address[](3);
        (owners[0], owners[1]) = (_compositeId(keyA), _compositeId(keyB));
        owners[2] = _deviceOwner(ALICE, LEAN, abi.encodePacked(keccak256("device C's key"), bytes8(0)));
        account = kernelFactory.deploy(_root(owners, 2), 0);
        _report("4. 2 of 3 people, one device each", _op(account, 0, "", _call()), _signByTwoDevices, 2);
    }

    // ==================== 5. Two of three people, three devices each ====================

    /// @dev Each person is a composite key of 1 of 3 over their devices, each a device's composite key: two nesting
    ///      levels. A and B sign, each with their first device.
    function test_twoOfThreePeopleThreeDevicesEach() public {
        keyA = _person(_deviceKey(BOB, LEAN, leanA.publicKey()), 0xA1);
        keyB = _person(_deviceKey(CAROL, LEAN, leanB.publicKey()), 0xB1);
        keyC = _person(_deviceKey(ALICE, LEAN, abi.encodePacked(keccak256("person C's device"), bytes8(0))), 0xC1);
        address[] memory owners = new address[](3);
        (owners[0], owners[1], owners[2]) = (_compositeId(keyA), _compositeId(keyB), _compositeId(keyC));
        account = kernelFactory.deploy(_root(owners, 2), 0);
        _report("5. 2 of 3 people, 1 of 3 devices each", _op(account, 0, "", _call()), _signByTwoPeople, 2);
    }

    // ==================== 6. Guardians ====================

    /// @dev A recovery code alone, as Slice ID sets one up: its leanSPHINCS key, under the leanSPHINCS verifier.
    function test_oneRecoveryCodeGuardian() public {
        _recoverable(_one(_keyId(LEAN, abi.encodePacked(leanA.publicKey()))), 1);
        _report("6. guardians: 1 of 1 recovery code (recovery proposal)", _recoveryProposal(), _recoveryCodeSigns, 1);
    }

    function test_twoOfThreeKeyPairGuardians() public {
        keyA = _keyPair(0x6a01, leanA.publicKey());
        keyB = _keyPair(0x6a02, leanB.publicKey());
        address[] memory guardians = new address[](3);
        (guardians[0], guardians[1]) = (_compositeId(keyA), _compositeId(keyB));
        guardians[2] = _compositeId(_keyPair(0x6a03, abi.encodePacked(keccak256("guardian C's key"), bytes8(0))));
        _recoverable(guardians, 2);
        _report("6. guardians: 2 of 3 key pairs (recovery proposal)", _recoveryProposal(), _twoGuardiansSign, 2);
    }

    /// @dev A recovery's execution, the finish, at its most: the rotation of a root of the most devices, after the
    ///      proposal's delay, signed by the most approvals of a method naming the most guardians, each a passkey's
    ///      composite key as Slice ID makes one, at weight 1. Beside it, one approval and two, the rest the same.
    function test_recoveryExecutionMostApprovals() public {
        _reportRecoveryExecution(MAX_RECOVERY_APPROVALS);
    }

    function test_recoveryExecutionOneApproval() public {
        _reportRecoveryExecution(1);
    }

    function test_recoveryExecutionTwoApprovals() public {
        _reportRecoveryExecution(2);
    }

    /// @dev The call gas of a recovery's rotation, of a root of one device and of one of the most Slice ID gives a
    ///      root: within the SDK's call gas.
    function test_recoveryRotationByRootSize() public {
        uint256[2] memory sizes = [uint256(1), MAX_ROOT_OWNERS];
        for (uint256 i; i < sizes.length; i++) {
            PackedUserOperation memory execution = _proposedRecovery(sizes[i], 1);
            vm.etch(LEAN, ACCEPT_ALL);
            twin = true;
            uint256 callGas = _leastCallGas(execution);
            twin = false;
            console2.log("6. recovery rotation of a root of %d devices: call gas %d", sizes[i], callGas);
            assertLe(callGas, SDK_RECOVERY_CALL_GAS);
        }
    }

    /// @dev The figures of `approvals`' recovery execution. The transaction's gas, as forge reports it, is 21,000, its
    ///      call data at the standard rate and the call's gas before the refund, or 21,000 and EIP-7623's floor where
    ///      that is more; its sender pays that less the refund, at most a fifth of it, and never under the floor.
    function _reportRecoveryExecution(uint24 approvals) private {
        Finish memory finish = _measureRecoveryExecution(approvals);
        uint256 refund = finish.refund < finish.transaction / 5 ? finish.refund : finish.transaction / 5;
        uint256 charged = finish.transaction - refund;
        if (charged < 21_000 + finish.floor) charged = 21_000 + finish.floor;
        console2.log("6. recovery execution: %d approvals of 16 guardians, root of 16 devices", approvals);
        console2.log("  verification gas %d, call gas %d", finish.verification, finish.callGas);
        console2.log(
            "  transaction gas %d, after its refund %d (%s)",
            finish.transaction,
            charged,
            charged == 21_000 + finish.floor ? "EIP-7623's floor" : "call data at the standard rate"
        );
        console2.log(
            "  least gas limit %d; with the SDK's finish gas %d: %s",
            finish.leastTransaction,
            SDK_RECOVERY_FINISH_GAS,
            finish.runsWithSdkGas ? "runs" : "refused"
        );
        console2.log(
            "  call data bytes %d, nonzero %d, signature bytes %d",
            finish.callDataBytes,
            finish.nonzero,
            finish.signatureBytes
        );
        console2.log("  call data at the standard rate %d, floor %d", finish.standard, finish.floor);
        assertLe(finish.transaction, finish.leastTransaction, "the least gas limit covers the gas used");
        assertEq(finish.runsWithSdkGas, finish.leastTransaction <= SDK_RECOVERY_FINISH_GAS, "the least gas limit");
        assertTrue(finish.runsWithSdkGas, "the finish runs with the SDK's gas");
    }

    /// @dev The execution of `approvals`' recovery of a root of the most devices, signed, as `handleOps` runs it
    ///      alone, a transaction of its own.
    function _measureRecoveryExecution(uint24 approvals) private returns (Finish memory finish) {
        PackedUserOperation memory op = _proposedRecovery(MAX_ROOT_OWNERS, approvals);
        op.signature = _guardiansSign(op);
        finish.signatureBytes = op.signature.length;
        bytes memory data = _handleOps(op);
        finish.callDataBytes = data.length;
        (finish.nonzero, finish.standard, finish.floor) = _callDataCost(data);
        uint256 snapshot = vm.snapshotState();
        (bool taken, uint256 actual, uint256 transaction) = _run(op);
        assertTrue(taken, "the execution is taken");
        finish.transaction = transaction;
        finish.refund = uint256(int256(vm.lastCallGas().gasRefunded));
        vm.revertToState(snapshot);
        finish.runsWithSdkGas = _runsUnder(data, SDK_RECOVERY_FINISH_GAS);
        vm.revertToState(snapshot);
        finish.leastTransaction = _leastTransactionGas(data);
        // The twin: the same operation, its leanSPHINCS verifier accepting anything.
        vm.etch(LEAN, ACCEPT_ALL);
        uint256 twinActual;
        (taken, twinActual,) = _run(op);
        assertTrue(taken, "the twin is taken");
        vm.revertToState(snapshot);
        vm.etch(LEAN, ACCEPT_ALL);
        twin = true;
        finish.verification = _leastVerification(op, _guardiansSign) + actual - twinActual;
        finish.callGas = _leastCallGas(op);
        twin = false;
        vm.revertToState(snapshot);
    }

    // ==================== 7. Account changes ====================

    function test_addADevice() public {
        _deviceAccount();
        bytes memory change = _single(
            address(validator),
            0,
            abi.encodeCall(
                WeightedValidator.addOwner,
                (_deviceOwner(CAROL, LEAN, abi.encodePacked(keccak256("new device"), bytes8(0))), 1)
            )
        );
        _report("7. add a device", _op(account, _rootNonce(0, true), "", change), _signByDeviceA, 1);
    }

    function test_removeADevice() public {
        _deviceAccount();
        address other = _deviceOwner(CAROL, LEAN, abi.encodePacked(keccak256("old device"), bytes8(0)));
        vm.prank(account);
        validator.addOwner(other, 1);
        bytes memory change = _single(address(validator), 0, abi.encodeCall(WeightedValidator.removeOwner, (other)));
        _report("7. remove a device", _op(account, _rootNonce(0, true), "", change), _signByDeviceA, 1);
    }

    /// @dev The device swaps its leanSPHINCS key's verifier: the same passkey, beside a key of the new verifier's.
    function test_swapADevicesLeanSphincsVerifier() public {
        _deviceAccount();
        address next = address(new LeanSphincsAdapter());
        address[] memory targets = new address[](2);
        bytes[] memory data = new bytes[](2);
        (targets[0], targets[1]) = (address(validator), address(validator));
        data[0] = abi.encodeCall(
            WeightedValidator.addOwner,
            (_deviceOwner(BOB, next, abi.encodePacked(keccak256("final key"), bytes8(0))), 1)
        );
        data[1] = abi.encodeCall(WeightedValidator.removeOwner, (_compositeId(keyA)));
        _report(
            "7. swap a device's leanSPHINCS verifier",
            _op(account, _rootNonce(0, true), "", _batch(targets, data)),
            _signByDeviceA,
            1
        );
    }

    // ==================== 8. ERC-1271 ====================

    function test_erc1271OneDevice() public {
        _deviceAccount();
        bytes32 hash = keccak256("sign in");
        bytes memory signature =
            bytes.concat(hex"00", _deviceApproval(BOB, LEAN, leanA, _rootMessage(_personalSign(hash), configuration)));
        console2.log("8. ERC-1271, one device");
        console2.log("  isValidSignature gas %d, signature bytes %d", _erc1271Gas(hash, signature), signature.length);

        // The passkey-only root's, for comparison.
        KernelInstall[] memory installs = new KernelInstall[](1);
        installs[0] = _rootInstall(address(validator), _passkeyRootData(CAROL));
        address passkeyAccount = kernelFactory.deploy(installs, 0);
        account = passkeyAccount;
        signature = bytes.concat(
            hex"00", _approval(CAROL, 1, _rootMessage(_personalSign(hash), keccak256(_passkeyRootData(CAROL))))
        );
        console2.log("8. ERC-1271, passkey-only owner");
        console2.log("  isValidSignature gas %d, signature bytes %d", _erc1271Gas(hash, signature), signature.length);
    }

    /// @dev A service account: one leanSPHINCS owner, no passkey. Its `isValidSignature` once deployed, and what a
    ///      verifier's `eth_call` runs while it isn't: viem's ERC-6492 validator creating it through the bootstrap
    ///      factory, then asking it.
    function test_erc1271LeanSphincsOnly() public {
        KernelInstall[] memory installs = _root(_one(_keyId(LEAN, abi.encodePacked(leanA.publicKey()))), 1);
        account = _accountAddress(installs, 0);
        bytes32 hash = keccak256("grant");
        bytes memory signature = bytes.concat(
            hex"00",
            _keyApproval(
                LEAN,
                abi.encodePacked(leanA.publicKey()),
                _leanSphincsSignature(leanA, _rootMessage(_personalSign(hash), configuration))
            )
        );

        Erc6492BootstrapFactory bootstrap = new Erc6492BootstrapFactory();
        bytes memory wrapped = bytes.concat(
            abi.encode(address(bootstrap), abi.encodeCall(bootstrap.deploy, (installs, 0)), signature), ERC6492_MAGIC
        );
        (bool valid, uint256 undeployed) = _erc6492(account, hash, wrapped);
        assertTrue(valid);

        // Its call data is over EIP-7623's floor, so the call's gas is read inside the test, the account warm.
        kernelFactory.deploy(installs, 0);
        uint256 start = gasleft();
        bytes4 magic = IWeightedMessageAccount(account).isValidSignature(hash, signature);
        uint256 deployed = start - gasleft();
        assertEq(magic, MAGIC);
        console2.log("8. ERC-1271, leanSPHINCS-only owner (a service account)");
        console2.log("  isValidSignature gas %d, signature bytes %d", deployed, signature.length);
        console2.log("  undeployed, ERC-6492 gas %d, wrapper bytes %d", undeployed, wrapped.length);
    }

    /// @dev The gas of `account`'s `isValidSignature`, which must accept, as a call of its own: what a contract that
    ///      asks for it pays, the account's state cold.
    function _erc1271Gas(bytes32 hash, bytes memory signature) private returns (uint256) {
        bytes memory data = abi.encodeCall(IWeightedMessageAccount.isValidSignature, (hash, signature));
        (bool ok, bytes memory answer) = account.call(data);
        uint256 transaction = vm.lastCallGas().gasTotalUsed;
        assertTrue(ok);
        assertEq(abi.decode(answer, (bytes4)), MAGIC);
        // The larger signature puts this transaction at the calldata floor. Measure the cold call
        // inside a separate transaction, where the floor cannot mask the account's execution cost.
        (, uint256 standard, uint256 floor) = _callDataCost(data);
        if (transaction == 21_000 + floor) {
            uint256 spent = this.measureSignature(data);
            assertLe(standard + spent, floor);
            return spent;
        }
        return _callGas(data, transaction);
    }

    function measureSignature(bytes calldata data) external returns (uint256) {
        (bool ok, bytes memory answer) = account.call(data);
        uint256 spent = vm.lastCallGas().gasTotalUsed;
        assertTrue(ok);
        assertEq(abi.decode(answer, (bytes4)), MAGIC);
        return spent;
    }

    // ==================== 9. The SDK's budget ====================

    function test_oneDeviceWithinTheSdksBudgetWithThePrecompile() public {
        _againstTheSdksBudget(true, false);
    }

    function test_oneDeviceCreatingTheAccountWithinTheSdksBudgetWithThePrecompile() public {
        _againstTheSdksBudget(true, true);
    }

    function test_oneDeviceWithinTheSdksBudgetWithoutThePrecompile() public {
        _againstTheSdksBudget(false, false);
    }

    function test_oneDeviceCreatingTheAccountWithinTheSdksBudgetWithoutThePrecompile() public {
        _againstTheSdksBudget(false, true);
    }

    /// @dev One device's approval of the operation that creates the account with a recovery method of the most
    ///      guardians, on a chain with the P-256 precompile, as every chain Slice supports has: its verification fits
    ///      the relay's cap, which the SDK asks for there.
    function test_oneDeviceCreatingTheAccountWithTheMostGuardiansWithinTheRelaysCap() public {
        keyA = _deviceKey(BOB, LEAN, leanA.publicKey());
        address[] memory guardians = new address[](MAX_GUARDIANS);
        uint24[] memory weights = new uint24[](MAX_GUARDIANS);
        for (uint256 i; i < MAX_GUARDIANS; i++) {
            guardians[i] =
                _compositeId(_keyPair(0x6b00 + i, abi.encodePacked(keccak256(abi.encode("guardian", i)), bytes8(0))));
            weights[i] = 1;
        }
        KernelInstall[] memory root = _root(_one(_compositeId(keyA)), 1);
        KernelInstall[3] memory recovery = _recoveryPackages(
            address(new ScopedCallPolicy()),
            address(new TimelockPolicy()),
            address(signer),
            GuardianSignatures.config(_ascending(guardians), weights, 1, bytes32(0))
        );
        KernelInstall[] memory installs = new KernelInstall[](4);
        (installs[0], installs[1], installs[2], installs[3]) = (root[0], recovery[0], recovery[1], recovery[2]);
        account = _accountAddress(installs, 0);
        uint256 measured =
            _verificationWithOneSignature(_op(account, 0, _initCode(installs, 0), _call()), _signByDeviceA);
        console2.log("9. one device, account created with 16 guardians, with the P-256 precompile");
        console2.log("  verification gas %d, relay cap %d", measured, RELAY_VERIFICATION_CAP);
        assertLe(measured, RELAY_VERIFICATION_CAP, "the relay's cap covers the verification");
    }

    /// @dev One device's approval, of an existing account's operation or of the one that creates it, on a chain with
    ///      the P-256 precompile or without it (where Solady's verifier contract checks the passkey, its cost varying
    ///      with the signature: the most over several signatures), against the SDK's budget.
    function _againstTheSdksBudget(bool precompile, bool creating) private {
        keyA = _deviceKey(BOB, LEAN, leanA.publicKey());
        KernelInstall[] memory installs = _root(_one(_compositeId(keyA)), 1);
        account = creating ? _accountAddress(installs, 0) : kernelFactory.deploy(installs, 0);
        if (!precompile) {
            vm.etch(SOLADY_P256_VERIFIER, SOLADY_P256_VERIFIER_CODE);
            vm.mockCall(address(0x100), bytes(""), bytes(""));
            assertFalse(P256.hasPrecompile());
            assertTrue(P256.hasPrecompileOrVerifier());
        }
        uint256 most;
        uint256 samples = precompile ? 1 : SOLIDITY_SAMPLES;
        for (uint256 sample; sample < samples; sample++) {
            PackedUserOperation memory op = _op(account, 0, creating ? _initCode(installs, 0) : bytes(""), _call());
            // Another signed operation, so another signature.
            op.preVerificationGas += sample;
            uint256 measured = _verificationWithOneSignature(op, _signByDeviceA);
            if (measured > most) most = measured;
        }
        vm.clearMockedCalls();
        uint256 budget =
            SDK_LEAN_SPHINCS + (precompile ? SDK_PRECOMPILE : SDK_SOLIDITY) + (creating ? SDK_DEPLOYMENT : 0);
        console2.log(
            string.concat(
                "9. one device, ",
                creating ? "account created, " : "existing account, ",
                precompile ? "with the P-256 precompile" : "without the P-256 precompile"
            )
        );
        console2.log("  verification gas %d, SDK budget %d", most, budget);
        assertLe(most, budget, "the SDK's budget covers the verification");
    }

    // ==================== 10. A checkout key's payment ====================

    /// @dev A payment by a checkout key of an account whose root is device A: the key's permission as the wallet SDK
    ///      installs it (ScopedCallPolicy's rules for a token's approval to Slice Products and the payment naming the
    ///      account as its buyer, TimestampPolicy's window with the terms' hash after it, and CosignedSessionSigner),
    ///      its two calls signed by the key's leanSPHINCS session key and Slice's co-signer: every check runs. Beside
    ///      it, what EntryPoint measures of the same operation carrying the SDK's stub, which the signer refuses before
    ///      the session key's verifier: with what the SDK adds to that estimate, it covers the payment.
    function test_checkoutOperation() public {
        _checkoutAccount();
        Measured memory measured = _report("10. checkout key's payment", _checkoutPayment(1e6), _signByCheckoutKey, 1);
        uint256 estimated = _estimatedVerification(_checkoutPayment(1e6));
        console2.log("  with the SDK's stub: verification gas %d, and %d the SDK adds", estimated, SDK_CHECKOUT_KEY);
        assertGe(estimated + SDK_CHECKOUT_KEY, measured.verification, "the SDK's estimate covers the payment");
    }

    /// @dev Device A's account, with a checkout key installed.
    function _checkoutAccount() private {
        _deviceAccount();
        cosigned = address(new CosignedSessionSigner());
        checkoutSession = _leanSphincsKey(keccak256("checkout key"));
        checkoutToken = address(new CallRecorder());
        checkoutProducts = address(new CallRecorder());
        KernelInstall[] memory checkoutKey = _checkoutKey();
        vm.prank(account);
        IKernelV4Account(account).installModule(checkoutKey);
    }

    /// @dev The checkout key's first operation: the token's approval and a payment of `amount`.
    function _checkoutPayment(uint256 amount) private view returns (PackedUserOperation memory) {
        address[] memory targets = new address[](2);
        bytes[] memory data = new bytes[](2);
        (targets[0], data[0]) =
        (checkoutToken, abi.encodeCall(CallRecorder.record, (uint256(uint160(checkoutProducts)), account)));
        (targets[1], data[1]) = (checkoutProducts, abi.encodeCall(CallRecorder.record, (amount, account)));
        return _limited(_op(account, _permissionNonce(CHECKOUT, 0, false), "", _batch(targets, data)), VERIFICATION_GAS);
    }

    /// @dev The checkout key's permission, in the wallet SDK's install order. Its rules stand in for Slice Products'
    ///      and a token's: `record(spender, owner)` on the token approves Slice Products, and `record(amount, buyer)`
    ///      on Slice Products pays as the account, each with the rule the SDK writes for it.
    function _checkoutKey() private returns (KernelInstall[] memory installs) {
        ParamRule[] memory approval = new ParamRule[](1);
        approval[0] = ParamRule(ParamCondition.EQUAL, 0, _words(bytes32(uint256(uint160(checkoutProducts)))));
        ParamRule[] memory buyer = new ParamRule[](1);
        buyer[0] = ParamRule(ParamCondition.EQUAL, 32, _words(bytes32(uint256(uint160(account)))));
        Permission[] memory rules = new Permission[](2);
        rules[0] = Permission(CallType.wrap(0), checkoutToken, CallRecorder.record.selector, 0, approval);
        rules[1] =
            Permission(CallType.wrap(0), checkoutProducts, CallRecorder.record.selector, type(uint256).max, buyer);
        installs = new KernelInstall[](3);
        installs[0] = _policyInstall(CHECKOUT, address(new ScopedCallPolicy()), abi.encode(rules));
        installs[1] = _policyInstall(
            CHECKOUT,
            address(new TimestampPolicy()),
            bytes.concat(abi.encode(uint48(0), VALID_UNTIL), keccak256("terms"))
        );
        installs[2] = _signerInstall(CHECKOUT, cosigned, abi.encode(_checkoutSigner(), vm.addr(CO_SIGNER)));
    }

    /// @dev The checkout key's ERC-7913 signer: `LeanSphincsAdapter` and the session key.
    function _checkoutSigner() private view returns (bytes memory) {
        return abi.encodePacked(LEAN, checkoutSession.publicKey());
    }

    function _words(bytes32 value) private pure returns (bytes32[] memory words) {
        words = new bytes32[](1);
        words[0] = value;
    }

    /// @dev CosignedSessionSigner's signature of `op`: the session key's leanSPHINCS signature of its proposal, which
    ///      binds the fee ceiling, and the co-signer's ECDSA signature of the operation's hash, both binding the
    ///      deadline.
    function _signByCheckoutKey(PackedUserOperation memory op) private returns (bytes memory) {
        bytes32 domain = keccak256(
            abi.encode(DOMAIN_TYPEHASH, keccak256("CosignedSessionSigner"), keccak256("0.0.1"), block.chainid, cosigned)
        );
        bytes32 proposal = _typedDataHash(
            domain,
            keccak256(
                abi.encode(
                    keccak256(
                        "Proposal(address account,bytes32 id,bytes callData,uint256 nonce,uint48 validUntil,uint128 maxAccountFee)"
                    ),
                    op.sender,
                    bytes32(CHECKOUT),
                    keccak256(op.callData),
                    op.nonce,
                    VALID_UNTIL,
                    MAX_ACCOUNT_FEE
                )
            )
        );
        bytes memory session = _leanSphincsSignature(checkoutSession, proposal);
        bytes32 coSign = _typedDataHash(
            domain,
            keccak256(
                abi.encode(
                    keccak256("CoSign(bytes32 userOperationHash,uint48 validUntil)"), _signingHash(op), VALID_UNTIL
                )
            )
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(CO_SIGNER, coSign);
        return _checkoutSignature(_checkoutSigner(), session, abi.encodePacked(r, s, v), VALID_UNTIL, MAX_ACCOUNT_FEE);
    }

    /// @dev CosignedSessionSigner's layout, in the permission's signature: the signer's length and the signer, its
    ///      signature, the co-signature, the deadline and the fee ceiling.
    function _checkoutSignature(
        bytes memory signer,
        bytes memory session,
        bytes memory coSignature,
        uint48 validUntil,
        uint128 maxAccountFee
    ) private pure returns (bytes memory) {
        return _permissionSignature(
            2, abi.encodePacked(uint16(signer.length), signer, session, coSignature, validUntil, maxAccountFee)
        );
    }

    /// @dev The wallet SDK's stub of a checkout key (`getSliceWalletCosignedSessionStubSignature`): a signer of
    ///      `LeanSphincsAdapter` and a key of 1, which no account installs, nonzero bytes of a leanSPHINCS signature's
    ///      size, Kernel's dummy ECDSA signature, a deadline of 1 and a ceiling that admits any cost.
    function _checkoutStub() private pure returns (bytes memory) {
        bytes memory session = new bytes(LEAN_SPHINCS_SIGNATURE_LENGTH);
        bytes32 word = keccak256("Slice co-signed session key stub");
        for (uint256 i; i < session.length; i += 32) {
            assembly ("memory-safe") {
                mstore(add(add(session, 0x20), i), word)
            }
        }
        return _checkoutSignature(
            abi.encodePacked(LEAN, bytes8(0), bytes32(uint256(1))), session, KERNEL_DUMMY_ECDSA, 1, type(uint128).max
        );
    }

    /// @dev The least `verificationGasLimit` under which `op`, carrying the SDK's stub, reaches the signature's
    ///      refusal (`AA24`) rather than the limit: what EntryPoint measures of a validation that soft-fails.
    function _estimatedVerification(PackedUserOperation memory op) private returns (uint256 low) {
        op.signature = _checkoutStub();
        bytes memory refused = abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error");
        low = 1;
        uint256 high = VERIFICATION_GAS;
        while (low < high) {
            uint256 middle = (low + high) / 2;
            PackedUserOperation memory probe = _limited(op, uint128(middle));
            probe.signature = op.signature;
            uint256 snapshot = vm.snapshotState();
            vm.prank(submitter, submitter);
            (bool taken, bytes memory answer) = address(ENTRY_POINT).call(_handleOps(probe));
            vm.revertToState(snapshot);
            assertFalse(taken, "the estimation signature is refused");
            if (keccak256(answer) == keccak256(refused)) high = middle;
            else low = middle + 1;
        }
    }

    /// @dev EntryPoint's validation measure of `op`, signed once by `sign`. The search for it runs on a twin whose
    ///      leanSPHINCS and P-256 verifiers accept anything, carrying the same signature at every limit (without the
    ///      precompile, another signature costs another amount); the twin's measure plus what the real verifiers cost
    ///      over the twin's (EntryPoint's `actualGasUsed` for the same operation) is the operation's.
    function _verificationWithOneSignature(
        PackedUserOperation memory op,
        function(PackedUserOperation memory) internal returns (bytes memory) sign
    ) private returns (uint256) {
        op = _limited(op, VERIFICATION_GAS);
        op.signature = sign(op);
        fixedSignature = op.signature;
        uint256 snapshot = vm.snapshotState();
        (bool taken, uint256 actual,) = _run(op);
        assertTrue(taken, "the operation is taken");
        vm.revertToState(snapshot);
        vm.etch(LEAN, ACCEPT_ALL);
        vm.etch(P256_KEY_VERIFIER, ACCEPT_ALL);
        uint256 twinActual;
        (taken, twinActual,) = _run(op);
        assertTrue(taken, "the twin is taken");
        vm.revertToState(snapshot);
        vm.etch(LEAN, ACCEPT_ALL);
        vm.etch(P256_KEY_VERIFIER, ACCEPT_ALL);
        uint256 least = _leastVerification(op, _fixedSignature);
        vm.revertToState(snapshot);
        return least + actual - twinActual;
    }

    function _fixedSignature(PackedUserOperation memory) private view returns (bytes memory) {
        return fixedSignature;
    }

    // ==================== Signing ====================

    function _signByDeviceA(PackedUserOperation memory op) private returns (bytes memory) {
        return _deviceApproval(BOB, LEAN, leanA, _final(op));
    }

    function _signByPasskey(PackedUserOperation memory op) private view returns (bytes memory) {
        return _approval(BOB, 1, _final(op));
    }

    function _signByLeanSphincs(PackedUserOperation memory op) private returns (bytes memory) {
        return _keyApproval(LEAN, abi.encodePacked(leanA.publicKey()), _leanSphincsSignature(leanA, _final(op)));
    }

    /// @dev The lower id approves the proposal, the other signs last.
    function _signByTwoDevices(PackedUserOperation memory op) private returns (bytes memory) {
        bytes32 proposal = _proposal(address(validator), false, op, 0, configuration);
        bool aFirst = _compositeId(keyA) < _compositeId(keyB);
        bytes memory a = _deviceApproval(BOB, LEAN, leanA, aFirst ? proposal : _final(op));
        bytes memory b = _deviceApproval(CAROL, LEAN, leanB, aFirst ? _final(op) : proposal);
        return aFirst ? bytes.concat(a, b) : bytes.concat(b, a);
    }

    function _signByTwoPeople(PackedUserOperation memory op) private returns (bytes memory) {
        bytes32 proposal = _proposal(address(validator), false, op, 0, configuration);
        bool aFirst = _compositeId(keyA) < _compositeId(keyB);
        bytes memory a = _personApproval(keyA, BOB, leanA, aFirst ? proposal : _final(op));
        bytes memory b = _personApproval(keyB, CAROL, leanB, aFirst ? _final(op) : proposal);
        return aFirst ? bytes.concat(a, b) : bytes.concat(b, a);
    }

    function _recoveryCodeSigns(PackedUserOperation memory op) private returns (bytes memory) {
        return _permissionSignature(
            2, _keyApproval(LEAN, abi.encodePacked(leanA.publicKey()), _leanSphincsSignature(leanA, _guardianFinal(op)))
        );
    }

    function _twoGuardiansSign(PackedUserOperation memory op) private returns (bytes memory) {
        bytes32 proposal =
            GuardianSignatures.proposalDigest(address(signer), op.sender, ID, op.callData, op.nonce, configuration);
        bool aFirst = _compositeId(keyA) < _compositeId(keyB);
        bytes memory a = _keyPairApproval(keyA, 0x6a01, leanA, aFirst ? proposal : _guardianFinal(op));
        bytes memory b = _keyPairApproval(keyB, 0x6a02, leanB, aFirst ? _guardianFinal(op) : proposal);
        return _permissionSignature(2, aFirst ? bytes.concat(a, b) : bytes.concat(b, a));
    }

    /// @dev The approving guardians' signature, each a device's: all but the last approve the proposal, in ascending
    ///      order, and the last signs the operation.
    function _guardiansSign(PackedUserOperation memory op) private returns (bytes memory approvals) {
        bytes32 proposal =
            GuardianSignatures.proposalDigest(address(signer), op.sender, ID, op.callData, op.nonce, configuration);
        uint256 last = approverKeys.length - 1;
        for (uint256 i; i <= last; i++) {
            approvals = bytes.concat(
                approvals,
                _keyApproval(
                    COMPOSITE_KEY_VERIFIER,
                    approverKeys[i],
                    _deviceSignature(
                        approverPasskeys[i], LEAN, approverLeans[i], i < last ? proposal : _guardianFinal(op)
                    )
                )
            );
        }
        return _permissionSignature(2, approvals);
    }

    /// @dev The twin's leanSPHINCS signatures are any bytes of a signature's length, which its verifiers accept.
    function _leanSphincsSignature(LeanSphincsTestSigner key, bytes32 hash)
        internal
        override
        returns (bytes memory signature)
    {
        if (!twin) return super._leanSphincsSignature(key, hash);
        signature = new bytes(LEAN_SPHINCS_SIGNATURE_LENGTH);
        for (uint256 i; i < signature.length; i += 32) {
            assembly ("memory-safe") {
                mstore(add(add(signature, 0x20), i), not(0))
            }
        }
    }

    // ==================== Keys and accounts ====================

    /// @dev A person: 1 of 3 of their devices, `device` first.
    function _person(bytes memory device, uint256 seed) private pure returns (bytes memory) {
        bytes[] memory devices = new bytes[](3);
        devices[0] = abi.encodePacked(COMPOSITE_KEY_VERIFIER, device);
        for (uint256 i = 1; i < 3; i++) {
            devices[i] = abi.encodePacked(
                COMPOSITE_KEY_VERIFIER,
                _deviceKey(seed << 8 | i, LEAN, abi.encodePacked(keccak256(abi.encode(seed, i)), bytes8(0)))
            );
        }
        return _compositeKey(1, devices, "");
    }

    /// @dev `person`'s approval of `hash` with its first device, `passkey` and `lean`'s.
    function _personApproval(bytes memory person, uint256 passkey, LeanSphincsTestSigner lean, bytes32 hash)
        private
        returns (bytes memory)
    {
        bytes32 digest = _compositeDigest(COMPOSITE_KEY_VERIFIER, hash);
        return
            _keyApproval(
                COMPOSITE_KEY_VERIFIER, person, _compositeEntry(0, _deviceSignature(passkey, LEAN, lean, digest))
            );
    }

    /// @dev A key-pair guardian: one composite key, 2 of 2, of a secp256k1 key's address and a leanSPHINCS key.
    function _keyPair(uint256 privateKey, bytes memory leanKey) private pure returns (bytes memory) {
        bytes[] memory members = new bytes[](2);
        (members[0], members[1]) = (abi.encodePacked(vm.addr(privateKey)), _leanSphincsMember(LEAN, leanKey));
        return _compositeKey(2, members, "");
    }

    function _keyPairApproval(bytes memory key, uint256 privateKey, LeanSphincsTestSigner lean, bytes32 hash)
        private
        returns (bytes memory)
    {
        bytes32 digest = _compositeDigest(COMPOSITE_KEY_VERIFIER, hash);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privateKey, digest);
        return _keyApproval(
            COMPOSITE_KEY_VERIFIER,
            key,
            bytes.concat(
                _compositeEntry(0, abi.encodePacked(r, s, v)), _compositeEntry(1, _leanSphincsSignature(lean, digest))
            )
        );
    }

    /// @dev An account whose root is device A alone.
    function _deviceAccount() private {
        keyA = _deviceKey(BOB, LEAN, leanA.publicKey());
        account = kernelFactory.deploy(_root(_one(_compositeId(keyA)), 1), 0);
    }

    /// @dev An account whose root is device A and whose recovery's guardians are `guardians`, under `threshold`.
    function _recoverable(address[] memory guardians, uint24 threshold) private {
        _recoverable(_one(_deviceOwner(BOB, LEAN, leanA.publicKey())), guardians, threshold);
    }

    /// @dev An account whose root's owners are `owners`, any one of them signing, and whose recovery's guardians are
    ///      `guardians`, under `threshold`.
    function _recoverable(address[] memory owners, address[] memory guardians, uint24 threshold) private {
        uint24[] memory weights = new uint24[](guardians.length);
        for (uint256 i; i < weights.length; i++) {
            weights[i] = 1;
        }
        bytes memory guardianConfig = GuardianSignatures.config(guardians, weights, threshold, bytes32(0));
        KernelInstall[] memory installs = new KernelInstall[](4);
        installs[0] = _rootInstall(address(validator), _rootData(owners, 1));
        timelock = address(new TimelockPolicy());
        KernelInstall[3] memory recovery =
            _recoveryPackages(address(new ScopedCallPolicy()), timelock, address(signer), guardianConfig);
        (installs[1], installs[2], installs[3]) = (recovery[0], recovery[1], recovery[2]);
        account = kernelFactory.deploy(installs, 0);
        configuration = keccak256(guardianConfig);
    }

    /// @dev The recovery's proposal: the timelock's `createProposal` of the root's rotation.
    function _recoveryProposal() private view returns (PackedUserOperation memory) {
        uint256 nonce = _permissionNonce(PERMISSION, 1, true);
        bytes memory rotation = _rotation(_config(CAROL, 1));
        return _op(
            account,
            _permissionNonce(PERMISSION, 0, true),
            "",
            _single(timelock, 0, abi.encodeCall(TimelockPolicy.createProposal, (ID, rotation, nonce)))
        );
    }

    /// @dev The recovery's rotation (`buildRecoveryRotationCalls`): the root's uninstall, then its install of
    ///      `rootData`.
    function _rotation(bytes memory rootData) private view returns (bytes memory) {
        address[] memory targets = new address[](2);
        (targets[0], targets[1]) = (address(validator), address(validator));
        bytes[] memory data = new bytes[](2);
        data[0] = abi.encodeCall(WeightedValidator.onUninstall, (""));
        data[1] = abi.encodeCall(WeightedValidator.onInstall, (rootData));
        return _batch(targets, data);
    }

    /// @dev An account whose root holds `rootOwners` devices and whose recovery names the most guardians, each a
    ///      passkey's composite key, under the threshold `approvals`, the first `approvals` of them signing. A request
    ///      as the wallet SDK makes one, on its own nonce key: its proposal of the rotation to one passkey under a new
    ///      salt, run, and the delay passed. Returns the request's execution with the SDK's gas, unsigned.
    function _proposedRecovery(uint256 rootOwners, uint24 approvals)
        private
        returns (PackedUserOperation memory execution)
    {
        address[] memory owners = new address[](rootOwners);
        for (uint256 i; i < rootOwners; i++) {
            owners[i] = _deviceOwner(0x7d00 + i, LEAN, abi.encodePacked(keccak256(abi.encode("device", i)), bytes8(0)));
        }
        _recoverable(owners, _passkeyGuardians(approvals), approvals);

        uint256 requestKey = RECOVERY_REQUEST_KEY << 64;
        execution = _op(
            account,
            _permissionNonce(PERMISSION, 1, true) | requestKey,
            "",
            _rotation(_config(CAROL, 1, RECOVERED_ROOT_SALT))
        );
        execution.accountGasLimits = bytes32(uint256(SDK_RECOVERY_VERIFICATION_GAS) << 128 | SDK_RECOVERY_CALL_GAS);
        PackedUserOperation memory proposal = _op(
            account,
            _permissionNonce(PERMISSION, 0, true) | requestKey,
            "",
            _single(
                timelock, 0, abi.encodeCall(TimelockPolicy.createProposal, (ID, execution.callData, execution.nonce))
            )
        );
        // The proposal's leanSPHINCS signatures are the twin's: its cost isn't measured here.
        vm.etch(LEAN, ACCEPT_ALL);
        twin = true;
        proposal.signature = _guardiansSign(proposal);
        twin = false;
        _submit(proposal);
        vm.etch(LEAN, type(LeanSphincsAdapter).runtimeCode);
        vm.warp(block.timestamp + 3 days + 1);
    }

    /// @dev The most guardians, each a passkey's composite key, in ascending order; the first `approvals` of them sign,
    ///      in ascending order of their ids.
    function _passkeyGuardians(uint24 approvals) private returns (address[] memory guardians) {
        guardians = new address[](MAX_GUARDIANS);
        bytes[] memory keys = new bytes[](approvals);
        LeanSphincsTestSigner[] memory leans = new LeanSphincsTestSigner[](approvals);
        for (uint256 i; i < MAX_GUARDIANS; i++) {
            bytes32 seed = keccak256(abi.encode("guardian", i));
            bytes memory leanKey = abi.encodePacked(seed, bytes8(0));
            if (i < approvals) {
                leans[i] = _leanSphincsKey(seed);
                leanKey = leans[i].publicKey();
                keys[i] = _deviceKey(0x6c00 + i, LEAN, leanKey);
            }
            guardians[i] = _deviceOwner(0x6c00 + i, LEAN, leanKey);
        }
        uint256[] memory order = new uint256[](approvals);
        for (uint256 i; i < approvals; i++) {
            order[i] = i;
            for (uint256 j = i; j > 0 && _compositeId(keys[order[j]]) < _compositeId(keys[order[j - 1]]); j--) {
                (order[j], order[j - 1]) = (order[j - 1], order[j]);
            }
        }
        delete approverKeys;
        delete approverPasskeys;
        delete approverLeans;
        for (uint256 i; i < approvals; i++) {
            approverKeys.push(keys[order[i]]);
            approverPasskeys.push(0x6c00 + order[i]);
            approverLeans.push(leans[order[i]]);
        }
        _ascending(guardians);
    }

    /// @dev `ids`, sorted in ascending order in place, as the wallet SDK installs a configuration's.
    function _ascending(address[] memory ids) private pure returns (address[] memory) {
        for (uint256 i = 1; i < ids.length; i++) {
            for (uint256 j = i; j > 0 && ids[j] < ids[j - 1]; j--) {
                (ids[j], ids[j - 1]) = (ids[j - 1], ids[j]);
            }
        }
        return ids;
    }

    function _root(address[] memory owners, uint24 threshold) private returns (KernelInstall[] memory installs) {
        installs = new KernelInstall[](1);
        installs[0] = _rootInstall(address(validator), _rootData(owners, threshold));
        configuration = keccak256(_rootData(owners, threshold));
    }

    function _rootData(address[] memory owners, uint24 threshold) private pure returns (bytes memory) {
        uint24[] memory weights = new uint24[](owners.length);
        for (uint256 i; i < weights.length; i++) {
            weights[i] = 1;
        }
        return abi.encode(owners, weights, threshold, bytes32(0));
    }

    function _one(address owner) private pure returns (address[] memory owners) {
        owners = new address[](1);
        owners[0] = owner;
    }

    /// @dev The operation's one call, to an address with no code: what it costs is nearly all the signature's.
    function _call() private pure returns (bytes memory) {
        return _single(address(0xBEEF), 0, "");
    }

    function _final(PackedUserOperation memory op) private view returns (bytes32) {
        return _finalDigest(address(validator), false, _signingHash(op), op.nonce, configuration);
    }

    function _guardianFinal(PackedUserOperation memory op) private view returns (bytes32) {
        return GuardianSignatures.finalDigest(address(signer), _signingHash(op), configuration, true);
    }

    function _personalSign(bytes32 hash) private view returns (bytes32) {
        return _typedDataHash(
            _domainSeparator(account), keccak256(abi.encode(keccak256("PersonalSign(bytes prefixed)"), hash))
        );
    }

    // ==================== Measurement ====================

    function _report(
        string memory label,
        PackedUserOperation memory op,
        function(PackedUserOperation memory) internal returns (bytes memory) sign,
        uint256 leanSignatures
    ) private returns (Measured memory measured) {
        measured = _measure(op, sign, leanSignatures);
        console2.log(label);
        console2.log("  verification gas %d, handleOps gas %d", measured.verification, measured.handleOps);
        console2.log("  transaction gas %d", measured.transaction);
        console2.log("  operation bytes %d, signature bytes %d", measured.operationBytes, measured.signatureBytes);
    }

    function _measure(
        PackedUserOperation memory op,
        function(PackedUserOperation memory) internal returns (bytes memory) sign,
        uint256 leanSignatures
    ) private returns (Measured memory measured) {
        op = _limited(op, VERIFICATION_GAS);
        op.signature = sign(op);
        measured.signatureBytes = op.signature.length;
        measured.operationBytes = abi.encode(op).length;
        uint256 snapshot = vm.snapshotState();
        (bool taken, uint256 actual, uint256 transaction) = _run(op);
        assertTrue(taken, "the operation is taken");
        measured.transaction = transaction;
        measured.handleOps = _callGas(_handleOps(op), transaction);
        vm.revertToState(snapshot);
        if (leanSignatures == 0) {
            measured.verification = _leastVerification(op, sign);
            return measured;
        }
        // The twin: the same operation, its leanSPHINCS verifier accepting anything.
        vm.etch(LEAN, ACCEPT_ALL);
        uint256 twinActual;
        (taken, twinActual,) = _run(op);
        assertTrue(taken, "the twin is taken");
        vm.revertToState(snapshot);
        vm.etch(LEAN, ACCEPT_ALL);
        twin = true;
        measured.verification = _leastVerification(op, sign) + actual - twinActual;
        twin = false;
        vm.revertToState(snapshot);
    }

    /// @dev The least `verificationGasLimit` under which `op`, signed again for it, is taken. One less is refused as
    ///      over the limit: so the gas EntryPoint measured is that limit.
    function _leastVerification(
        PackedUserOperation memory op,
        function(PackedUserOperation memory) internal returns (bytes memory) sign
    ) private returns (uint256 low) {
        low = 1;
        uint256 high = VERIFICATION_GAS;
        while (low < high) {
            uint256 middle = (low + high) / 2;
            PackedUserOperation memory probe = _limited(op, uint128(middle));
            probe.signature = sign(probe);
            uint256 snapshot = vm.snapshotState();
            (bool taken,,) = _run(probe);
            vm.revertToState(snapshot);
            if (taken) high = middle;
            else low = middle + 1;
        }
        PackedUserOperation memory below = _limited(op, uint128(low - 1));
        below.signature = sign(below);
        PackedUserOperation[] memory ops = new PackedUserOperation[](1);
        ops[0] = below;
        uint256 belowSnapshot = vm.snapshotState();
        vm.prank(submitter, submitter);
        vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA26 over verificationGasLimit"));
        ENTRY_POINT.handleOps(ops, payable(submitter));
        vm.revertToState(belowSnapshot);
    }

    /// @dev `op` alone in `handleOps`, a transaction of its own: whether it was taken, EntryPoint's `actualGasUsed`
    ///      and the transaction's gas. Its calls must run.
    function _run(PackedUserOperation memory op) private returns (bool taken, uint256 actual, uint256 transaction) {
        bytes memory data = _handleOps(op);
        vm.recordLogs();
        vm.prank(submitter, submitter);
        (taken,) = address(ENTRY_POINT).call(data);
        transaction = vm.lastCallGas().gasTotalUsed;
        if (!taken) return (false, 0, 0);
        bool success;
        (success, actual) = _outcome();
        assertTrue(success, "the operation's calls run");
    }

    /// @dev Whether `handleOps` with `data`, a transaction of its own with the gas limit `gasLimit`, runs its
    ///      operation's calls. Forge gives an isolated call's transaction 21,000 and its call data's cost beside the
    ///      call's gas, so the call gets what the limit leaves after them; a limit under EIP-7623's floor is invalid.
    function _runsUnder(bytes memory data, uint256 gasLimit) private returns (bool) {
        (, uint256 standard, uint256 floor) = _callDataCost(data);
        if (gasLimit < 21_000 + (standard > floor ? standard : floor)) return false;
        vm.recordLogs();
        vm.prank(submitter, submitter);
        (bool taken,) = address(ENTRY_POINT).call{gas: gasLimit - 21_000 - standard}(data);
        if (!taken) return false;
        (bool success,) = _outcome();
        return success;
    }

    /// @dev The recorded operation's outcome: whether its calls ran, and EntryPoint's `actualGasUsed`.
    function _outcome() private returns (bool success, uint256 actual) {
        Vm.Log[] memory logs = vm.getRecordedLogs();
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] != IEntryPoint.UserOperationEvent.selector) continue;
            (, success,, actual) = abi.decode(logs[i].data, (uint256, bool, uint256, uint256));
        }
    }

    /// @dev The least `callGasLimit` under which `op`'s calls run, signed again for each: the gas they take.
    ///      Searched up to `CALL_GAS`, past the SDK's, so a rotation that needs more than the SDK's shows it.
    function _leastCallGas(PackedUserOperation memory op) private returns (uint256 low) {
        low = 1;
        uint256 high = CALL_GAS;
        while (low < high) {
            uint256 middle = (low + high) / 2;
            PackedUserOperation memory probe = _limited(op, VERIFICATION_GAS);
            probe.accountGasLimits = bytes32(uint256(VERIFICATION_GAS) << 128 | middle);
            probe.signature = _guardiansSign(probe);
            uint256 snapshot = vm.snapshotState();
            bool runs = _runsUnder(_handleOps(probe), TRANSACTION_GAS_CAP);
            vm.revertToState(snapshot);
            if (runs) high = middle;
            else low = middle + 1;
        }
    }

    /// @dev The least gas limit of a transaction sending `data` to EntryPoint under which its operation runs.
    function _leastTransactionGas(bytes memory data) private returns (uint256 low) {
        low = 21_000;
        uint256 high = TRANSACTION_GAS_CAP;
        while (low < high) {
            uint256 middle = (low + high) / 2;
            uint256 snapshot = vm.snapshotState();
            bool runs = _runsUnder(data, middle);
            vm.revertToState(snapshot);
            if (runs) high = middle;
            else low = middle + 1;
        }
    }

    function _handleOps(PackedUserOperation memory op) private view returns (bytes memory) {
        PackedUserOperation[] memory ops = new PackedUserOperation[](1);
        ops[0] = op;
        return abi.encodeCall(IEntryPoint.handleOps, (ops, payable(submitter)));
    }

    /// @dev What a call with `data` spent, from its transaction's gas: less 21,000 and its call data at the standard
    ///      rate, which must have been above EIP-7623's floor.
    function _callGas(bytes memory data, uint256 transaction) private pure returns (uint256 spent) {
        (, uint256 standard, uint256 floor) = _callDataCost(data);
        spent = transaction - 21_000 - standard;
        assertGt(standard + spent, floor, "the floor is under the call's gas");
    }

    /// @dev `data`'s nonzero bytes, and what a transaction pays for it at the standard rate and at EIP-7623's floor.
    function _callDataCost(bytes memory data) private pure returns (uint256 nonzero, uint256 standard, uint256 floor) {
        for (uint256 i = 0; i < data.length; i++) {
            if (data[i] != 0) nonzero += 1;
        }
        uint256 zeros = data.length - nonzero;
        standard = 4 * zeros + 16 * nonzero;
        floor = 10 * (zeros + 4 * nonzero);
    }

    /// @dev A copy of `op` with verification gas `verification`, unsigned.
    function _limited(PackedUserOperation memory op, uint128 verification)
        private
        pure
        returns (PackedUserOperation memory)
    {
        return PackedUserOperation({
            sender: op.sender,
            nonce: op.nonce,
            initCode: op.initCode,
            callData: op.callData,
            accountGasLimits: bytes32(uint256(verification) << 128 | CALL_GAS),
            preVerificationGas: op.preVerificationGas,
            gasFees: op.gasFees,
            paymasterAndData: op.paymasterAndData,
            signature: ""
        });
    }
}
