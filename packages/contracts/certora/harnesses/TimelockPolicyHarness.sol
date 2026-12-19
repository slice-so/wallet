// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {TimelockPolicy} from "../../src/policies/TimelockPolicy.sol";
import {InstallData} from "./InstallData.sol";

contract TimelockPolicyHarness is TimelockPolicy, InstallData {
    function requested(bytes calldata data) external pure returns (uint48, uint48, address, address) {
        (uint48 delay, uint48 duration, address guardian) = abi.decode(data[32:128], (uint48, uint48, address));
        address point = data.length == 128 ? DEFAULT_ENTRYPOINT_V09 : abi.decode(data[128:], (address));
        return (delay, duration, guardian, point);
    }
}
