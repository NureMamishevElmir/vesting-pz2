// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {VestingVault} from "../../src/VestingVault.sol";
import {IBeneficiaryRegistry} from "../../src/interfaces/IBeneficiaryRegistry.sol";

/// @title НАВМИСНО ВРАЗЛИВА копія контракту вестингу (лише для тестів, не розгортати)
/// @notice Функція виведення резерву скопійована без модифікатора onlyRole(DEFAULT_ADMIN_ROLE):
///         пропущено перевірку ролі, тому вивести резерв може будь-хто
contract VulnerableVestingVault is VestingVault {
    constructor(IERC20 token_, IBeneficiaryRegistry registry_, address admin)
        VestingVault(token_, registry_, admin)
    {}

    /// @dev ВРАЗЛИВІСТЬ: немає onlyRole(DEFAULT_ADMIN_ROLE)
    function withdrawUnallocated(address to, uint256 amount) external override {
        _withdrawUnallocated(to, amount);
    }
}
