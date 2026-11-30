// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {IBeneficiaryRegistry} from "./interfaces/IBeneficiaryRegistry.sol";

/// @title Реєстр отримувачів
/// @notice Реєстратор додає отримувачів (працівників, інвесторів, радників) і може їх деактивувати.
///         Контракт вестингу створює графіки лише для активних отримувачів.
contract BeneficiaryRegistry is AccessControl, IBeneficiaryRegistry {
    /// @notice Роль, яка може реєструвати і деактивувати отримувачів
    bytes32 public constant REGISTRAR_ROLE = keccak256("REGISTRAR_ROLE");

    /// @notice Категорія отримувача
    enum Category {
        Team,
        Investor,
        Advisor
    }

    /// @notice Запис про отримувача
    /// @dev Ім'я зберігається як bytes32 (до 32 байт UTF-8), а решта полів упакована в один слот
    struct Beneficiary {
        bytes32 name; //         слот 0
        uint64 registeredAt; //  слот 1
        Category category; //    слот 1
        bool active; //          слот 1
    }

    mapping(address => Beneficiary) private _beneficiaries;
    address[] private _accounts;

    /// @notice Отримувача зареєстровано
    event BeneficiaryRegistered(address indexed account, bytes32 name, Category category);
    /// @notice Отримувача деактивовано
    event BeneficiaryDeactivated(address indexed account);
    /// @notice Отримувача знову активовано
    event BeneficiaryReactivated(address indexed account);

    /// @notice Нульова адреса там, де потрібна справжня
    error ZeroAddress();
    /// @notice Порожнє ім'я отримувача
    error EmptyName();
    /// @notice Отримувач уже зареєстрований
    error AlreadyRegistered(address account);
    /// @notice Отримувач не зареєстрований
    error NotRegistered(address account);
    /// @notice Отримувач уже в потрібному стані
    error AlreadyInState(address account, bool active);

    /// @param admin адреса адміністратора, яка отримує ролі адміністратора і реєстратора
    constructor(address admin) {
        if (admin == address(0)) revert ZeroAddress();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(REGISTRAR_ROLE, admin);
    }

    /// @notice Реєструє нового отримувача
    /// @param account адреса отримувача
    /// @param name ім'я або назва в UTF-8, до 32 байт (непорожнє)
    /// @param category категорія отримувача
    function register(address account, bytes32 name, Category category) external onlyRole(REGISTRAR_ROLE) {
        if (account == address(0)) revert ZeroAddress();
        if (name == bytes32(0)) revert EmptyName();
        if (_beneficiaries[account].registeredAt != 0) revert AlreadyRegistered(account);

        _beneficiaries[account] = Beneficiary({
            name: name, registeredAt: uint64(block.timestamp), category: category, active: true
        });
        _accounts.push(account);
        emit BeneficiaryRegistered(account, name, category);
    }

    /// @notice Деактивує отримувача: нові графіки для нього створювати не можна, наявні продовжують діяти
    /// @param account адреса отримувача
    function deactivate(address account) external onlyRole(REGISTRAR_ROLE) {
        _setActive(account, false);
        emit BeneficiaryDeactivated(account);
    }

    /// @notice Знову активує отримувача
    /// @param account адреса отримувача
    function reactivate(address account) external onlyRole(REGISTRAR_ROLE) {
        _setActive(account, true);
        emit BeneficiaryReactivated(account);
    }

    /// @inheritdoc IBeneficiaryRegistry
    function isActive(address account) external view returns (bool) {
        return _beneficiaries[account].active;
    }

    /// @notice Повертає запис про отримувача
    /// @param account адреса отримувача
    function getBeneficiary(address account) external view returns (Beneficiary memory) {
        if (_beneficiaries[account].registeredAt == 0) revert NotRegistered(account);
        return _beneficiaries[account];
    }

    /// @notice Кількість зареєстрованих отримувачів
    function count() external view returns (uint256) {
        return _accounts.length;
    }

    /// @notice Повертає отримувачів частинами
    /// @param offset з якого запису почати
    /// @param limit скільки записів повернути щонайбільше
    /// @return accounts адреси
    /// @return records відповідні записи
    function list(uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory accounts, Beneficiary[] memory records)
    {
        uint256 total = _accounts.length;
        if (offset >= total) return (new address[](0), new Beneficiary[](0));
        uint256 end = offset + limit > total ? total : offset + limit;
        accounts = new address[](end - offset);
        records = new Beneficiary[](end - offset);
        for (uint256 i = offset; i < end; ++i) {
            accounts[i - offset] = _accounts[i];
            records[i - offset] = _beneficiaries[_accounts[i]];
        }
    }

    function _setActive(address account, bool active) private {
        Beneficiary storage b = _beneficiaries[account];
        if (b.registeredAt == 0) revert NotRegistered(account);
        if (b.active == active) revert AlreadyInState(account, active);
        b.active = active;
    }
}
