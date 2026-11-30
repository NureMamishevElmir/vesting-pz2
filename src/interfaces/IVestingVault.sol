// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title Контракт графіків розблокування токенів
/// @notice Зовнішній інтерфейс, яким користуються інтерфейс користувача і контракт-атакувальник у тестах
interface IVestingVault {
    /// @notice Стан графіка розблокування
    enum State {
        Scheduled, // ще не настав старт або триває період очікування (cliff)
        Vesting, // токени розблоковуються лінійно
        FullyVested, // усе розблоковано, але ще не все забрано
        Completed, // отримувач забрав усі токени
        Revoked // графік відкликано
    }

    /// @notice Створює графік і переносить токени з балансу менеджера в контракт
    function createSchedule(
        address beneficiary,
        uint256 amount,
        uint64 start,
        uint64 cliffDuration,
        uint64 duration,
        bool revocable
    ) external returns (uint256 id);

    /// @notice Отримувач забирає розблоковані токени
    function release(uint256 id) external returns (uint256 amount);

    /// @notice Менеджер відкликає графік, нерозблоковані токени повертаються в резерв
    function revoke(uint256 id) external;

    /// @notice Адміністратор виводить токени з резерву
    function withdrawUnallocated(address to, uint256 amount) external;

    /// @notice Токени з відкликаних графіків, які ще не виведено
    function unallocated() external view returns (uint256);

    /// @notice Скільки токенів отримувач може забрати зараз
    function releasable(uint256 id) external view returns (uint256);

    /// @notice Поточний стан графіка
    function stateOf(uint256 id) external view returns (State);
}
