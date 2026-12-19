// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {LibZip} from "solady/utils/LibZip.sol";
import {Erc6492BootstrapFactory, KernelInstall, IKernelFactoryDeploy} from "src/factories/Erc6492BootstrapFactory.sol";

interface BootstrapStorage {
    function snapshotStorage(address target) external returns (bytes32);
}

contract BootstrapEndpoint {
    error Refused(address target, bytes32 request);

    bytes32 public received;
    address private account;
    bool private refuse;

    function configure(address answer, bool fail) external {
        account = answer;
        refuse = fail;
    }

    fallback(bytes calldata data) external payable returns (bytes memory) {
        if (refuse) revert Refused(address(this), keccak256(data));
        require(received == 0);
        address factory = 0x0b114d517D58D47085D74F78B7F47c862a06D53b;
        if (address(this) != factory) {
            (bool ok, bytes memory result) = factory.staticcall(abi.encodeCall(this.received, ()));
            require(ok && result.length == 32 && bytes32(result) != 0);
        }
        received = keccak256(abi.encode(msg.sender, msg.value, data));
        return abi.encode(account);
    }
}

contract Erc6492BootstrapFactorySymbolic is Test {
    BootstrapStorage private constant SVM = BootstrapStorage(address(uint160(uint256(keccak256("svm cheat code")))));
    BootstrapEndpoint private constant FACTORY = BootstrapEndpoint(payable(0x0b114d517D58D47085D74F78B7F47c862a06D53b));
    address private account;
    bool private failFactory;
    bool private failAccount;
    Erc6492BootstrapFactory private bootstrap;

    function setUp() public {
        bootstrap = new Erc6492BootstrapFactory();
        vm.etch(address(FACTORY), type(BootstrapEndpoint).runtimeCode);
    }

    function _configure(address target, address answer, bool fail) private {
        (bool ok,) = target.call(abi.encodeCall(BootstrapEndpoint.configure, (answer, fail)));
        assert(ok);
    }

    function _endpoints(bool alternate, bool first, bool second) private {
        account = alternate ? address(0xBEEF) : address(0xCAFE);
        vm.etch(account, type(BootstrapEndpoint).runtimeCode);
        failFactory = first;
        failAccount = second;
        _configure(address(FACTORY), account, first);
        _configure(account, address(0), second);
    }

    function _received(address target) private view returns (bytes32) {
        (bool ok, bytes memory result) = target.staticcall(abi.encodeCall(FACTORY.received, ()));
        assert(ok && result.length == 32);
        return bytes32(result);
    }

    // Final storage only. testItIsStatelessAndTakesNoValueForTheCall traces writes in Foundry.
    function _prepare(
        address caller,
        uint64 value,
        bytes memory request,
        bytes memory deployment,
        bool withCall,
        bytes memory action
    ) private {
        bytes32 beforeState = SVM.snapshotStorage(address(bootstrap));
        vm.deal(caller, value);
        vm.prank(caller);
        (bool ok, bytes memory result) = address(bootstrap).call{value: value}(request);
        assert(SVM.snapshotStorage(address(bootstrap)) == beforeState);
        if (failFactory || (withCall && failAccount)) {
            bool first = failFactory;
            bytes memory expectedError = abi.encodeWithSelector(
                BootstrapEndpoint.Refused.selector,
                first ? address(FACTORY) : account,
                keccak256(first ? deployment : action)
            );
            assert(!ok && keccak256(result) == keccak256(expectedError));
            assert(_received(address(FACTORY)) == 0 && _received(account) == 0);
        } else {
            assert(ok && result.length == 32 && bytes32(result) == bytes32(uint256(uint160(account))));
            assert(_received(address(FACTORY)) == keccak256(abi.encode(address(bootstrap), uint256(value), deployment)));
            assert(
                _received(account)
                    == (!withCall ? bytes32(0) : keccak256(abi.encode(address(bootstrap), uint256(0), action)))
            );
        }
    }

    function _packages(address module, bytes32 config) private pure returns (KernelInstall[] memory packages) {
        packages = new KernelInstall[](1);
        packages[0] = KernelInstall(1, module, abi.encode(config), "");
    }

    /// Any caller can forward a deployment unchanged, including value and the factory's own revert.
    function check_deploy(
        address caller,
        address module,
        bytes32 config,
        uint256 nonce,
        uint64 value,
        bool fail,
        bool multiple,
        bool alternate
    ) public {
        _endpoints(alternate, fail, false);
        KernelInstall[] memory packages = _packages(module, config);
        if (multiple) {
            packages = new KernelInstall[](2);
            packages[0] = KernelInstall(1, module, abi.encode(config, nonce, module), hex"0102");
            packages[1] = KernelInstall(11, address(0x1234), bytes.concat(config, hex"55"), abi.encode(config));
        }
        bytes memory data = abi.encodeCall(IKernelFactoryDeploy.deploy, (packages, nonce));
        _prepare(caller, value, data, data, false, "");
    }

    /// Preparation deploys first and calls the returned account once, bubbling either endpoint's error.
    function check_deployAndCall(
        address caller,
        address module,
        bytes32 config,
        uint256 nonce,
        bytes32 argument,
        bool first,
        bool second,
        bool alternate,
        bool empty,
        bool multiple
    ) public {
        _endpoints(alternate, first, second);
        KernelInstall[] memory packages = _packages(module, config);
        if (multiple) {
            packages = new KernelInstall[](2);
            packages[0] = KernelInstall(1, module, abi.encode(config), hex"0102");
            packages[1] = KernelInstall(11, address(0x1234), hex"55", abi.encode(argument));
        }
        bytes memory action = empty ? bytes("") : abi.encodeWithSignature("take(bytes32)", argument);
        bytes memory request = abi.encodeCall(bootstrap.deployAndCall, (packages, nonce, action));
        _prepare(caller, 0, request, abi.encodeCall(IKernelFactoryDeploy.deploy, (packages, nonce)), true, action);
    }

    /// Both compressed entry points expand to the same plain calls, including zero and ff runs.
    /// @custom:halmos --loop 128
    function check_compressed(address caller, bool withCall, uint64 value, bool first, bool second, bool alternate)
        public
    {
        _endpoints(alternate, first, withCall && second);
        KernelInstall[] memory packages = _packages(address(0x1234), bytes32(type(uint256).max));
        bytes memory deployment = abi.encodeCall(IKernelFactoryDeploy.deploy, (packages, 7));
        bytes memory action = withCall ? abi.encodeWithSignature("take(bytes32)", bytes32(uint256(9))) : bytes("");
        bytes memory request = withCall ? abi.encodeCall(bootstrap.deployAndCall, (packages, 7, action)) : deployment;
        _prepare(caller, withCall ? 0 : value, LibZip.cdCompress(request), deployment, withCall, action);
    }

    // Literal RLE vectors: zero runs of 127/128/129 and ff runs of 31/32/33.
    // The aligned action ends in ff, the others end in ABI padding.
    /// @custom:halmos --loop 128
    function check_vectors(bool shorter, bool longer, bool first, bool second) public {
        _endpoints(true, first, second);
        uint256 n = shorter ? 31 : longer ? 33 : 32;
        bytes memory vector;
        if (n == 31) {
            vector =
                hex"050b3658001e60001e07001d02001f01001e20001e01001d1234001e80001d0120001e80007e11001e0122003d1f009e0000";
        } else if (n == 32) {
            vector =
            hex"050b3658001e60001e07001d0220001e01001e20001e01001d1234001e80001d0140001e81007f11003d0122003d20009f";
        } else {
            vector =
                hex"050b3658001e60001e07001d0220001e01001e20001e01001d1234001e80001d0140001e82007f000011003c0122003d21009f0080001e";
        }
        KernelInstall[] memory packages = new KernelInstall[](1);
        packages[0] = KernelInstall(1, address(0x1234), bytes.concat(new bytes(n + 96), hex"11"), hex"22");
        bytes memory action = new bytes(n);
        for (uint256 i; i < n; ++i) {
            action[i] = 0xff;
        }
        _prepare(address(this), 0, vector, abi.encodeCall(IKernelFactoryDeploy.deploy, (packages, 7)), true, action);
    }

    /// @custom:halmos --loop 128
    function check_rejectValue(bool compressed, uint64 value) public {
        vm.assume(value != 0); // Zero-value preparations are valid.
        _endpoints(false, false, false);
        bytes memory request = abi.encodeCall(bootstrap.deployAndCall, (_packages(address(0x1234), 0), 7, hex"1234"));
        if (compressed) request = LibZip.cdCompress(request);
        vm.deal(address(this), value);
        (bool ok, bytes memory reason) = address(bootstrap).call{value: value}(request);
        assert(!ok && reason.length == 0);
        assert(_received(address(FACTORY)) == 0 && _received(account) == 0);
    }
}
