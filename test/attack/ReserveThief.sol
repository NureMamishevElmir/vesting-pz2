// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IVestingVault} from "../../src/interfaces/IVestingVault.sol";

/// @title Контракт-атакувальник
/// @notice Намагається вивести весь резерв відкликаних токенів на власну адресу
contract ReserveThief {
    IVestingVault public immutable vault;
    address public immutable owner;

    constructor(IVestingVault vault_) {
        vault = vault_;
        owner = msg.sender;
    }

    /// @notice Виводить усе, що лежить у резерві контракту вестингу
    function attack() external returns (uint256 stolen) {
        stolen = vault.unallocated();
        vault.withdrawUnallocated(address(this), stolen);
    }
}
