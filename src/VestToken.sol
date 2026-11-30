// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title Токен NURE Vest (NVT)
/// @notice Стандартний ERC-20 з фіксованою емісією; весь обсяг випускається на адресу скарбниці під час розгортання
contract VestToken is ERC20 {
    /// @param treasury адреса, яка отримує всю емісію
    /// @param supply загальна кількість токенів (з урахуванням 18 знаків)
    constructor(address treasury, uint256 supply) ERC20("NURE Vest Token", "NVT") {
        _mint(treasury, supply);
    }
}
