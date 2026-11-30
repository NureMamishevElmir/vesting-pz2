// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title Реєстр отримувачів токенів за графіками розблокування
/// @notice Інтерфейс, через який контракт вестингу перевіряє отримувачів
interface IBeneficiaryRegistry {
    /// @notice Чи зареєстрований і активний отримувач
    /// @param account адреса отримувача
    /// @return true, якщо отримувачу можна створювати графіки
    function isActive(address account) external view returns (bool);
}
