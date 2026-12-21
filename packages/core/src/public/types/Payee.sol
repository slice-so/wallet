// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

struct Payee {
    address account;
    uint32 shares;
    bool transfersAllowedWhileLocked;
}
