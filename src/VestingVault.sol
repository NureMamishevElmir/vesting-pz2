// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {IBeneficiaryRegistry} from "./interfaces/IBeneficiaryRegistry.sol";
import {IVestingVault} from "./interfaces/IVestingVault.sol";

/// @title Графіки поступового розблокування токенів
/// @notice Менеджер блокує токени для отримувача з періодом очікування (cliff) і лінійним розблокуванням.
///         Отримувач сам забирає розблоковане окремою транзакцією. Відкликаний графік повертає
///         нерозблоковані токени в резерв, звідки їх виводить адміністратор.
contract VestingVault is AccessControl, Pausable, IVestingVault {
    using SafeERC20 for IERC20;

    /// @notice Роль, яка створює і відкликає графіки
    bytes32 public constant MANAGER_ROLE = keccak256("MANAGER_ROLE");
    /// @notice Роль, яка може аварійно зупинити контракт
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

    /// @notice Графік розблокування
    /// @dev Поля впорядковано так, щоб запис займав 3 слоти сховища замість 7
    struct Schedule {
        address beneficiary; // слот 0: 20 байт
        uint64 start; //         слот 0: +8 байт
        bool revocable; //       слот 0: +1 байт
        bool revoked; //         слот 0: +1 байт
        uint64 cliffDuration; // слот 1
        uint64 duration; //      слот 1
        uint128 total; //        слот 2
        uint128 released; //     слот 2
    }

    /// @notice Токен, який розблоковується
    IERC20 public immutable token;
    /// @notice Реєстр отримувачів
    IBeneficiaryRegistry public immutable registry;

    /// @notice Токени з відкликаних графіків, які адміністратор може вивести
    uint256 public unallocated;

    Schedule[] private _schedules;
    mapping(address => uint256[]) private _byBeneficiary;

    /// @notice Створено графік
    event ScheduleCreated(
        uint256 indexed id,
        address indexed beneficiary,
        uint256 amount,
        uint64 start,
        uint64 cliffDuration,
        uint64 duration,
        bool revocable
    );
    /// @notice Отримувач забрав токени
    event TokensReleased(uint256 indexed id, address indexed beneficiary, uint256 amount);
    /// @notice Графік відкликано
    event ScheduleRevoked(uint256 indexed id, uint256 vested, uint256 returned);
    /// @notice Адміністратор вивів токени з резерву
    event UnallocatedWithdrawn(address indexed to, uint256 amount);

    /// @notice Нульова адреса там, де потрібна справжня
    error ZeroAddress();
    /// @notice Нульова кількість токенів
    error ZeroAmount();
    /// @notice Некоректні параметри часу графіка
    error InvalidDuration(uint64 cliffDuration, uint64 duration);
    /// @notice Старт графіка в минулому
    error StartInPast(uint64 start, uint256 nowTs);
    /// @notice Отримувач не зареєстрований або деактивований у реєстрі
    error BeneficiaryNotActive(address beneficiary);
    /// @notice Графіка з таким номером немає
    error ScheduleNotFound(uint256 id);
    /// @notice Функцію викликає не отримувач графіка
    error NotBeneficiary(uint256 id, address caller);
    /// @notice Немає розблокованих токенів, які можна забрати
    error NothingToRelease(uint256 id);
    /// @notice Графік не можна відкликати
    error NotRevocable(uint256 id);
    /// @notice Графік уже відкликано
    error AlreadyRevoked(uint256 id);
    /// @notice Графік уже повністю розблоковано, відкликати нічого
    error AlreadyFullyVested(uint256 id);
    /// @notice У резерві недостатньо токенів
    error InsufficientUnallocated(uint256 requested, uint256 available);

    /// @param token_ адреса ERC-20 токена
    /// @param registry_ адреса реєстру отримувачів
    /// @param admin адреса, яка отримує ролі адміністратора, менеджера і зупинки
    constructor(IERC20 token_, IBeneficiaryRegistry registry_, address admin) {
        if (address(token_) == address(0) || address(registry_) == address(0) || admin == address(0)) {
            revert ZeroAddress();
        }
        token = token_;
        registry = registry_;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(MANAGER_ROLE, admin);
        _grantRole(PAUSER_ROLE, admin);
    }

    /// @inheritdoc IVestingVault
    /// @dev Менеджер повинен заздалегідь дозволити контракту списати `amount` токенів (approve)
    /// @param beneficiary отримувач, активний у реєстрі
    /// @param amount кількість токенів
    /// @param start момент старту (не раніше поточного блоку)
    /// @param cliffDuration період очікування від старту, до кінця якого нічого не розблоковано
    /// @param duration загальна тривалість розблокування від старту
    /// @param revocable чи може менеджер відкликати графік
    /// @return id номер нового графіка
    function createSchedule(
        address beneficiary,
        uint256 amount,
        uint64 start,
        uint64 cliffDuration,
        uint64 duration,
        bool revocable
    ) external onlyRole(MANAGER_ROLE) whenNotPaused returns (uint256 id) {
        if (beneficiary == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (duration == 0 || cliffDuration > duration) revert InvalidDuration(cliffDuration, duration);
        if (start < block.timestamp) revert StartInPast(start, block.timestamp);
        if (!registry.isActive(beneficiary)) revert BeneficiaryNotActive(beneficiary);

        id = _schedules.length;
        _schedules.push(
            Schedule({
                beneficiary: beneficiary,
                start: start,
                cliffDuration: cliffDuration,
                duration: duration,
                total: SafeCast.toUint128(amount),
                released: 0,
                revocable: revocable,
                revoked: false
            })
        );
        _byBeneficiary[beneficiary].push(id);
        emit ScheduleCreated(id, beneficiary, amount, start, cliffDuration, duration, revocable);

        token.safeTransferFrom(msg.sender, address(this), amount);
    }

    /// @inheritdoc IVestingVault
    /// @param id номер графіка
    /// @return amount скільки токенів переказано отримувачу
    function release(uint256 id) external whenNotPaused returns (uint256 amount) {
        if (id >= _schedules.length) revert ScheduleNotFound(id);
        Schedule storage s = _schedules[id];
        if (s.beneficiary != msg.sender) revert NotBeneficiary(id, msg.sender);

        uint128 released = s.released;
        amount = _vestedAmount(s, block.timestamp) - released;
        if (amount == 0) revert NothingToRelease(id);

        s.released = released + uint128(amount);
        emit TokensReleased(id, msg.sender, amount);

        token.safeTransfer(msg.sender, amount);
    }

    /// @inheritdoc IVestingVault
    /// @dev Уже розблокована частина лишається отримувачу, він може забрати її і після відкликання
    /// @param id номер графіка
    function revoke(uint256 id) external onlyRole(MANAGER_ROLE) whenNotPaused {
        if (id >= _schedules.length) revert ScheduleNotFound(id);
        Schedule storage s = _schedules[id];
        if (!s.revocable) revert NotRevocable(id);
        if (s.revoked) revert AlreadyRevoked(id);

        uint256 vested = _vestedAmount(s, block.timestamp);
        if (vested >= s.total) revert AlreadyFullyVested(id);
        uint256 returned = s.total - vested;

        s.total = uint128(vested);
        s.revoked = true;
        unallocated += returned;
        emit ScheduleRevoked(id, vested, returned);
    }

    /// @inheritdoc IVestingVault
    /// @param to куди переказати токени
    /// @param amount скільки токенів вивести
    function withdrawUnallocated(address to, uint256 amount) external virtual onlyRole(DEFAULT_ADMIN_ROLE) {
        _withdrawUnallocated(to, amount);
    }

    /// @notice Аварійно зупиняє створення графіків, виплати і відкликання
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    /// @notice Знімає аварійну зупинку
    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    /// @inheritdoc IVestingVault
    function releasable(uint256 id) external view returns (uint256) {
        if (id >= _schedules.length) revert ScheduleNotFound(id);
        Schedule storage s = _schedules[id];
        return _vestedAmount(s, block.timestamp) - s.released;
    }

    /// @notice Скільки токенів розблоковано на момент `timestamp`
    /// @param id номер графіка
    /// @param timestamp момент часу
    function vestedAmount(uint256 id, uint256 timestamp) external view returns (uint256) {
        if (id >= _schedules.length) revert ScheduleNotFound(id);
        return _vestedAmount(_schedules[id], timestamp);
    }

    /// @inheritdoc IVestingVault
    function stateOf(uint256 id) external view returns (State) {
        if (id >= _schedules.length) revert ScheduleNotFound(id);
        Schedule storage s = _schedules[id];
        if (s.revoked) return State.Revoked;
        if (s.released == s.total) return State.Completed;
        if (block.timestamp >= s.start + s.duration) return State.FullyVested;
        if (block.timestamp < s.start + s.cliffDuration) return State.Scheduled;
        return State.Vesting;
    }

    /// @notice Повертає графік за номером
    /// @param id номер графіка
    function getSchedule(uint256 id) external view returns (Schedule memory) {
        if (id >= _schedules.length) revert ScheduleNotFound(id);
        return _schedules[id];
    }

    /// @notice Загальна кількість графіків
    function scheduleCount() external view returns (uint256) {
        return _schedules.length;
    }

    /// @notice Повертає графіки частинами
    /// @param offset номер першого графіка
    /// @param limit скільки графіків повернути щонайбільше
    function getSchedules(uint256 offset, uint256 limit) external view returns (Schedule[] memory page) {
        uint256 total = _schedules.length;
        if (offset >= total) return new Schedule[](0);
        uint256 end = offset + limit > total ? total : offset + limit;
        page = new Schedule[](end - offset);
        for (uint256 i = offset; i < end; ++i) {
            page[i - offset] = _schedules[i];
        }
    }

    /// @notice Повертає номери графіків отримувача частинами
    /// @param beneficiary отримувач
    /// @param offset з якої позиції почати
    /// @param limit скільки номерів повернути щонайбільше
    function schedulesOf(address beneficiary, uint256 offset, uint256 limit)
        external
        view
        returns (uint256[] memory ids)
    {
        uint256[] storage all = _byBeneficiary[beneficiary];
        uint256 total = all.length;
        if (offset >= total) return new uint256[](0);
        uint256 end = offset + limit > total ? total : offset + limit;
        ids = new uint256[](end - offset);
        for (uint256 i = offset; i < end; ++i) {
            ids[i - offset] = all[i];
        }
    }

    /// @notice Кількість графіків отримувача
    /// @param beneficiary отримувач
    function scheduleCountOf(address beneficiary) external view returns (uint256) {
        return _byBeneficiary[beneficiary].length;
    }

    function _withdrawUnallocated(address to, uint256 amount) internal {
        if (to == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (amount > unallocated) revert InsufficientUnallocated(amount, unallocated);

        unallocated -= amount;
        emit UnallocatedWithdrawn(to, amount);

        token.safeTransfer(to, amount);
    }

    function _vestedAmount(Schedule storage s, uint256 timestamp) private view returns (uint256) {
        if (s.revoked) return s.total;
        if (timestamp < s.start + s.cliffDuration) return 0;
        if (timestamp >= s.start + s.duration) return s.total;
        return (s.total * (timestamp - s.start)) / s.duration;
    }
}
