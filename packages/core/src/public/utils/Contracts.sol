// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ISliceCore, ISlicerManager, IProductsModule, IFundsModule, IPriceFeed, ISLCToken} from "../interfaces.sol";

// Storage variables for production contracts on Base chain
library Contracts {
    ISliceCore constant SLICE_CORE = ISliceCore(0x5Cef0380cE0aD3DAEefef8bDb85dBDeD7965adf9);

    ISlicerManager constant SLICER_MANAGER = ISlicerManager(0xcA6b9D59849EC880e82210e9cb8237E1d0cAA69e);

    IProductsModule constant PRODUCTS_MODULE = IProductsModule(0xb9d5B99d5D0fA04dD7eb2b0CD7753317C2ea1a84);

    IFundsModule constant FUNDS_MODULE = IFundsModule(0x2ef37eF1240de87AC95aA8278c7DdC45861DbF8A);

    IPriceFeed constant PRICE_FEED = IPriceFeed(0x2b3eEe365CE2c8A21096a348fc9005233229b58F);

    ISLCToken constant SLC = ISLCToken(0x32E840B5DB950003D796E02507B996b8bC0E5828);

    address payable constant SLICE_PROTOCOL_ADDRESS = payable(0xC64563B8a9776C47E68Ed9891A60cC81FB7c3f64);

    address constant ETH_ADDRESS = 0x4200000000000000000000000000000000000006;

    address constant USDC_ADDRESS = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;

    address constant EURC_ADDRESS = 0x60a3E35Cc302bFA44Cb288Bc5a4F316Fdb1adb42;
}
