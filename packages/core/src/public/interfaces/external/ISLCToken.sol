// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC20} from "@openzeppelin-4.8.0/token/ERC20/IERC20.sol";

interface ISLCToken is IERC20 {
    function mint(address to, uint256 amount) external;
}
