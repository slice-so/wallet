// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {LibClone} from "solady/utils/LibClone.sol";

/// @dev Wallet accounts as modules see them: an address with the code KernelFactory deploys every
///      account with (Solady's ERC-1967 proxy). Modules log only for such an address
///      (src/utils/SliceAccount.sol), so tests that check logs call from one.
library WalletAccountCode {
    Vm private constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    bytes32 private constant ERC1967_IMPLEMENTATION_SLOT =
        bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1);

    /// @dev Gives `account` the wallet proxy's code. The implementation it would delegate to is
    ///      never reached: tests only call modules from it, with `vm.prank`.
    function give(address account) internal returns (address) {
        VM.etch(account, LibClone.deployERC1967(address(0xDEAD)).code);
        return account;
    }

    /// @dev The same, for a module that calls the account back: `implementation` answers for it.
    function give(address account, address implementation) internal returns (address) {
        VM.store(account, ERC1967_IMPLEMENTATION_SLOT, bytes32(uint256(uint160(implementation))));
        return give(account);
    }
}
