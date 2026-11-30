// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {VestToken} from "../../src/VestToken.sol";
import {BeneficiaryRegistry} from "../../src/BeneficiaryRegistry.sol";
import {VestingVault} from "../../src/VestingVault.sol";

/// @notice Обробник: випадкові, але допустимі дії менеджера, отримувачів і адміністратора
contract VaultHandler is Test {
    VestToken public token;
    VestingVault public vault;
    address public admin;
    address[3] public people;

    uint256 public ghostReleased;
    uint256 public ghostWithdrawn;
    uint256 public ghostDeposited;

    constructor(VestToken token_, VestingVault vault_, address admin_, address[3] memory people_) {
        token = token_;
        vault = vault_;
        admin = admin_;
        people = people_;
    }

    function create(uint256 who, uint256 amount, uint32 cliff, uint32 duration, bool revocable) external {
        amount = bound(amount, 1, 10_000 ether);
        duration = uint32(bound(duration, 1, 720 days));
        cliff = uint32(bound(cliff, 0, duration));
        vm.prank(admin);
        vault.createSchedule(people[who % 3], amount, uint64(block.timestamp), cliff, duration, revocable);
        ghostDeposited += amount;
    }

    function warp(uint32 secs) external {
        vm.warp(block.timestamp + bound(secs, 1, 60 days));
    }

    function release(uint256 idSeed) external {
        uint256 n = vault.scheduleCount();
        if (n == 0) return;
        uint256 id = idSeed % n;
        if (vault.releasable(id) == 0) return;
        vm.prank(vault.getSchedule(id).beneficiary);
        ghostReleased += vault.release(id);
    }

    function revoke(uint256 idSeed) external {
        uint256 n = vault.scheduleCount();
        if (n == 0) return;
        vm.prank(admin);
        try vault.revoke(idSeed % n) {} catch {}
    }

    function withdraw(uint256 amount) external {
        uint256 reserve = vault.unallocated();
        if (reserve == 0) return;
        amount = bound(amount, 1, reserve);
        vm.prank(admin);
        vault.withdrawUnallocated(admin, amount);
        ghostWithdrawn += amount;
    }
}

/// @notice Інваріанти: баланс контракту завжди дорівнює сумі зобов'язань перед отримувачами і резерву
contract VaultInvariantTest is Test {
    VestToken internal token;
    BeneficiaryRegistry internal registry;
    VestingVault internal vault;
    VaultHandler internal handler;

    function setUp() public {
        address admin = makeAddr("admin");
        address[3] memory people = [makeAddr("p0"), makeAddr("p1"), makeAddr("p2")];

        vm.startPrank(admin);
        token = new VestToken(admin, 1e30);
        registry = new BeneficiaryRegistry(admin);
        vault = new VestingVault(token, registry, admin);
        for (uint256 i; i < 3; ++i) {
            registry.register(people[i], "p", BeneficiaryRegistry.Category.Team);
        }
        token.approve(address(vault), type(uint256).max);
        vm.stopPrank();

        handler = new VaultHandler(token, vault, admin, people);
        targetContract(address(handler));
    }

    /// @dev Баланс токенів контракту = сума (total - released) по всіх графіках + резерв
    function invariant_BalanceCoversObligations() public view {
        uint256 n = vault.scheduleCount();
        VestingVault.Schedule[] memory all = vault.getSchedules(0, n);
        uint256 owed;
        for (uint256 i; i < all.length; ++i) {
            owed += all[i].total - all[i].released;
        }
        assertEq(token.balanceOf(address(vault)), owed + vault.unallocated());
    }

    /// @dev Усе, що зайшло в контракт, або ще в ньому, або виплачено отримувачам, або виведено адміністратором
    function invariant_NoTokensCreatedOrLost() public view {
        assertEq(
            handler.ghostDeposited(),
            token.balanceOf(address(vault)) + handler.ghostReleased() + handler.ghostWithdrawn()
        );
    }

    /// @dev Жоден графік не виплатив більше, ніж у ньому було
    function invariant_ReleasedNeverExceedsTotal() public view {
        uint256 n = vault.scheduleCount();
        VestingVault.Schedule[] memory all = vault.getSchedules(0, n);
        for (uint256 i; i < all.length; ++i) {
            assertLe(all[i].released, all[i].total);
        }
    }
}
