// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {DepositAmount} from "../types/DepositAmount.sol";

interface IFundsModule {
    /**
     * @notice Returns the account and protocol balances for a given account and currency.
     * @param account Address to query balance for
     * @param currency Currency address (address(0) for ETH)
     * @return accountBalance The account's withdrawable balance
     * @return protocolPayment The accumulated protocol fees
     */
    function balances(address account, address currency)
        external
        view
        returns (uint128 accountBalance, uint128 protocolPayment);

    /**
     * @notice Sum of every account and protocol balance in a currency.
     * @param currency Currency address (address(0) for ETH)
     * @return total What FundsModule owes in `currency`; every call that moves value ends with
     *         the FundsModule balance of `currency` at least this high.
     */
    function totalCredited(address currency) external view returns (uint256 total);

    /**
     * @notice Deposit ETH or tokens to multiple accounts from Slice contracts.
     * @param deposits Array of deposits to process
     * @param currency Currency address (address(0) for ETH)
     * @param tokenId ID of the slicer calling the function
     * @dev Can only be called by slicers or ProductsModule.
     *      ETH deposits require `msg.value` to equal the total amount.
     *      ERC20 deposits require funds to already be transferred to this contract.
     */
    function depositToAccountsFromSlice(DepositAmount[] calldata deposits, address currency, uint256 tokenId)
        external
        payable;

    /**
     * @notice Deposit ETH or tokens to multiple accounts.
     * @param deposits Array of deposits to process
     * @param currency Currency address (address(0) for ETH)
     * @dev Token deposits require prior approval of this contract
     */
    function depositToAccounts(DepositAmount[] calldata deposits, address currency) external payable;

    /**
     * @notice Move part of the caller's ETH or token balance to another account. No funds leave FundsModule.
     * @param to Account credited with `amount`
     * @param currency Currency address (address(0) for ETH)
     * @param amount Amount moved; the caller keeps at least the 1-unit residue of its balance
     * @param data ERC-8204 metadata payloads, such as `Memo(string)` or `MerchantReference(bytes32)`, one
     *        ABI-encoded payload per element. Only emitted, never read.
     */
    function transferBalance(address to, address currency, uint256 amount, bytes[] calldata data) external;

    /**
     * @notice Withdraw ETH or tokens to an account.
     * @param account Address receiving the withdrawal
     * @param currency Currency address (address(0) for ETH)
     */
    function withdraw(address account, address currency) external;

    /**
     * @notice Withdraw multiple currencies to an account.
     * @param account Address receiving the withdrawals
     * @param currencies Array of currency addresses to withdraw
     */
    function batchWithdraw(address account, address[] memory currencies) external;

    /**
     * @notice Optimized withdraw during slicer release.
     * @param tokenId ID of the slicer calling the function
     * @param account Address receiving the withdrawal
     * @param creator Address credited with the creator fee
     * @param currency Currency address (address(0) for ETH)
     * @param amount Amount being deposited from release
     * @param creatorPayment Creator fee from the release
     * @param protocolPayment Protocol fee from the release
     * @dev Combines deposit and withdraw for gas efficiency
     */
    function withdrawOnRelease(
        uint256 tokenId,
        address account,
        address creator,
        address currency,
        uint256 amount,
        uint256 creatorPayment,
        uint256 protocolPayment
    ) external payable;

    /**
     * @notice Release funds from multiple slicers to an account.
     * @param slicerIds Array of slicer IDs to release from
     * @param account Address receiving the released funds
     * @param currency Currency address (address(0) for ETH)
     * @param toWithdraw Whether to withdraw immediately after release
     */
    function batchReleaseSlicers(uint256[] memory slicerIds, address account, address currency, bool toWithdraw)
        external;

    /**
     * @notice Returns whether withdrawer must be msg.sender for a given account.
     * @param account Address to query
     * @return restricted True if only the account itself can trigger withdrawals/releases
     */
    function withdrawerRestricted(address account) external view returns (bool restricted);

    /**
     * @notice Set whether withdrawer must be msg.sender for the caller's account.
     * @param restricted True to restrict withdrawals/releases to msg.sender only
     */
    function setWithdrawerRestricted(bool restricted) external;

    /**
     * @notice Returns whether deposits, releases and withdrawals are paused.
     */
    function paused() external view returns (bool);

    /**
     * @notice Toggles the contract pause state.
     * @dev When paused, deposits, disperses, slicer releases and withdrawals are disabled.
     *      Only callable by contract owner.
     */
    function _togglePause() external;

    /**
     * @notice Returns the owner address of the FundsModule.
     * @return owner The owner address
     */
    function owner() external view returns (address owner);
}
