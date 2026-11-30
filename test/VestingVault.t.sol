// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {BaseTest} from "./Base.t.sol";
import {VestingVault} from "../src/VestingVault.sol";
import {IVestingVault} from "../src/interfaces/IVestingVault.sol";
import {IBeneficiaryRegistry} from "../src/interfaces/IBeneficiaryRegistry.sol";
import {VestToken} from "../src/VestToken.sol";

contract VestingVaultTest is BaseTest {
    // ---------- розгортання ----------

    function test_Constructor_RevertsOnZeroAddresses() public {
        vm.expectRevert(VestingVault.ZeroAddress.selector);
        new VestingVault(VestToken(address(0)), registry, admin);
        vm.expectRevert(VestingVault.ZeroAddress.selector);
        new VestingVault(token, IBeneficiaryRegistry(address(0)), admin);
        vm.expectRevert(VestingVault.ZeroAddress.selector);
        new VestingVault(token, registry, address(0));
    }

    // ---------- створення графіка ----------

    function test_Create_StoresScheduleMovesTokensAndEmits() public {
        vm.expectEmit(true, true, false, true, address(vault));
        emit VestingVault.ScheduleCreated(0, alice, AMOUNT, start, CLIFF, DURATION, true);
        uint256 id = _create(alice, true);

        assertEq(id, 0);
        assertEq(vault.scheduleCount(), 1);
        assertEq(token.balanceOf(address(vault)), AMOUNT);
        assertEq(token.balanceOf(admin), SUPPLY - AMOUNT);

        VestingVault.Schedule memory s = vault.getSchedule(id);
        assertEq(s.beneficiary, alice);
        assertEq(s.total, AMOUNT);
        assertEq(s.start, start);
        assertEq(s.cliffDuration, CLIFF);
        assertEq(s.duration, DURATION);
        assertTrue(s.revocable);
        assertFalse(s.revoked);
        assertEq(uint8(vault.stateOf(id)), uint8(IVestingVault.State.Scheduled));
    }

    function test_Create_RevertsForNonManager() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, vault.MANAGER_ROLE()
            )
        );
        vm.prank(stranger);
        vault.createSchedule(alice, AMOUNT, start, CLIFF, DURATION, true);
    }

    function test_Create_RevertsOnZeroBeneficiary() public {
        vm.expectRevert(VestingVault.ZeroAddress.selector);
        vm.prank(admin);
        vault.createSchedule(address(0), AMOUNT, start, CLIFF, DURATION, true);
    }

    function test_Create_RevertsOnZeroAmount() public {
        vm.expectRevert(VestingVault.ZeroAmount.selector);
        vm.prank(admin);
        vault.createSchedule(alice, 0, start, CLIFF, DURATION, true);
    }

    function test_Create_RevertsOnZeroDuration() public {
        vm.expectRevert(abi.encodeWithSelector(VestingVault.InvalidDuration.selector, 0, 0));
        vm.prank(admin);
        vault.createSchedule(alice, AMOUNT, start, 0, 0, true);
    }

    function test_Create_RevertsWhenCliffLongerThanDuration() public {
        vm.expectRevert(abi.encodeWithSelector(VestingVault.InvalidDuration.selector, DURATION + 1, DURATION));
        vm.prank(admin);
        vault.createSchedule(alice, AMOUNT, start, DURATION + 1, DURATION, true);
    }

    function test_Create_AcceptsStartAtCurrentSecond() public {
        vm.prank(admin);
        uint256 id = vault.createSchedule(alice, AMOUNT, uint64(block.timestamp), 0, DURATION, false);
        assertEq(uint8(vault.stateOf(id)), uint8(IVestingVault.State.Vesting));
    }

    function test_Create_RevertsWhenStartInPast() public {
        uint64 past = uint64(block.timestamp - 1);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.StartInPast.selector, past, block.timestamp));
        vm.prank(admin);
        vault.createSchedule(alice, AMOUNT, past, CLIFF, DURATION, true);
    }

    function test_Create_RevertsForInactiveBeneficiary() public {
        vm.prank(admin);
        registry.deactivate(alice);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.BeneficiaryNotActive.selector, alice));
        vm.prank(admin);
        vault.createSchedule(alice, AMOUNT, start, CLIFF, DURATION, true);
    }

    function test_Create_RevertsForUnregisteredBeneficiary() public {
        vm.expectRevert(abi.encodeWithSelector(VestingVault.BeneficiaryNotActive.selector, stranger));
        vm.prank(admin);
        vault.createSchedule(stranger, AMOUNT, start, CLIFF, DURATION, true);
    }

    // ---------- розблокування в часі ----------

    function test_Vesting_NothingUntilLastSecondOfCliff() public {
        uint256 id = _create(alice, true);
        vm.warp(start + CLIFF - 1);
        assertEq(vault.releasable(id), 0);
        assertEq(uint8(vault.stateOf(id)), uint8(IVestingVault.State.Scheduled));

        vm.expectRevert(abi.encodeWithSelector(VestingVault.NothingToRelease.selector, id));
        vm.prank(alice);
        vault.release(id);
    }

    function test_Vesting_UnlocksAtFirstSecondOfCliff() public {
        uint256 id = _create(alice, true);
        vm.warp(start + CLIFF);
        assertEq(vault.releasable(id), 100 ether); // 1200 * 30 / 360
        assertEq(uint8(vault.stateOf(id)), uint8(IVestingVault.State.Vesting));
    }

    function test_Vesting_LinearInTheMiddle() public {
        uint256 id = _create(alice, true);
        assertEq(vault.vestedAmount(id, start + 180 days), 600 ether);
        assertEq(vault.vestedAmount(id, start + DURATION - 1), (AMOUNT * (DURATION - 1)) / DURATION);
        assertEq(vault.vestedAmount(id, start + DURATION), AMOUNT);
        assertEq(vault.vestedAmount(id, start + DURATION * 2), AMOUNT);
    }

    function test_Release_TransfersVestedPartAndEmits() public {
        uint256 id = _create(alice, true);
        vm.warp(start + 180 days);

        vm.expectEmit(true, true, false, true, address(vault));
        emit VestingVault.TokensReleased(id, alice, 600 ether);
        vm.prank(alice);
        uint256 got = vault.release(id);

        assertEq(got, 600 ether);
        assertEq(token.balanceOf(alice), 600 ether);
        assertEq(vault.getSchedule(id).released, 600 ether);
        assertEq(vault.releasable(id), 0);
    }

    function test_Release_SecondCallInSameBlockReverts() public {
        uint256 id = _create(alice, true);
        vm.warp(start + 180 days);
        vm.prank(alice);
        vault.release(id);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.NothingToRelease.selector, id));
        vm.prank(alice);
        vault.release(id);
    }

    function test_Release_FullCycleReachesCompleted() public {
        uint256 id = _create(alice, false);
        vm.warp(start + 90 days);
        vm.prank(alice);
        vault.release(id);

        vm.warp(start + DURATION);
        assertEq(uint8(vault.stateOf(id)), uint8(IVestingVault.State.FullyVested));
        vm.prank(alice);
        vault.release(id);

        assertEq(token.balanceOf(alice), AMOUNT);
        assertEq(token.balanceOf(address(vault)), 0);
        assertEq(uint8(vault.stateOf(id)), uint8(IVestingVault.State.Completed));
    }

    function test_Release_RevertsForNotBeneficiary() public {
        uint256 id = _create(alice, true);
        vm.warp(start + 180 days);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.NotBeneficiary.selector, id, bob));
        vm.prank(bob);
        vault.release(id);
    }

    function test_Release_RevertsForUnknownSchedule() public {
        vm.expectRevert(abi.encodeWithSelector(VestingVault.ScheduleNotFound.selector, 7));
        vm.prank(alice);
        vault.release(7);
    }

    // ---------- відкликання і резерв ----------

    function test_Revoke_KeepsVestedPartAndMovesRestToReserve() public {
        uint256 id = _create(alice, true);
        vm.warp(start + 90 days); // розблоковано 300

        vm.expectEmit(true, false, false, true, address(vault));
        emit VestingVault.ScheduleRevoked(id, 300 ether, 900 ether);
        vm.prank(admin);
        vault.revoke(id);

        assertEq(vault.unallocated(), 900 ether);
        assertEq(uint8(vault.stateOf(id)), uint8(IVestingVault.State.Revoked));

        vm.warp(start + DURATION); // після відкликання більше не розблоковується
        assertEq(vault.releasable(id), 300 ether);
        vm.prank(alice);
        vault.release(id);
        assertEq(token.balanceOf(alice), 300 ether);
    }

    function test_Revoke_BeforeCliffReturnsEverything() public {
        uint256 id = _create(alice, true);
        vm.prank(admin);
        vault.revoke(id);
        assertEq(vault.unallocated(), AMOUNT);
        assertEq(vault.releasable(id), 0);
    }

    function test_Revoke_RevertsWhenNotRevocable() public {
        uint256 id = _create(alice, false);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.NotRevocable.selector, id));
        vm.prank(admin);
        vault.revoke(id);
    }

    function test_Revoke_RevertsWhenAlreadyRevoked() public {
        uint256 id = _create(alice, true);
        vm.startPrank(admin);
        vault.revoke(id);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.AlreadyRevoked.selector, id));
        vault.revoke(id);
        vm.stopPrank();
    }

    function test_Revoke_RevertsWhenFullyVested() public {
        uint256 id = _create(alice, true);
        vm.warp(start + DURATION);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.AlreadyFullyVested.selector, id));
        vm.prank(admin);
        vault.revoke(id);
    }

    function test_Revoke_RevertsForNonManager() public {
        uint256 id = _create(alice, true);
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, alice, vault.MANAGER_ROLE()
            )
        );
        vm.prank(alice);
        vault.revoke(id);
    }

    function test_Revoke_RevertsForUnknownSchedule() public {
        vm.expectRevert(abi.encodeWithSelector(VestingVault.ScheduleNotFound.selector, 3));
        vm.prank(admin);
        vault.revoke(3);
    }

    function test_Withdraw_AdminTakesReserve() public {
        uint256 id = _create(alice, true);
        vm.prank(admin);
        vault.revoke(id);

        vm.expectEmit(true, false, false, true, address(vault));
        emit VestingVault.UnallocatedWithdrawn(bob, 200 ether);
        vm.prank(admin);
        vault.withdrawUnallocated(bob, 200 ether);

        assertEq(token.balanceOf(bob), 200 ether);
        assertEq(vault.unallocated(), AMOUNT - 200 ether);
    }

    function test_Withdraw_RevertsForNonAdmin() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, vault.DEFAULT_ADMIN_ROLE()
            )
        );
        vm.prank(stranger);
        vault.withdrawUnallocated(stranger, 1);
    }

    function test_Withdraw_RevertsOnBadArguments() public {
        vm.startPrank(admin);
        vm.expectRevert(VestingVault.ZeroAddress.selector);
        vault.withdrawUnallocated(address(0), 1);
        vm.expectRevert(VestingVault.ZeroAmount.selector);
        vault.withdrawUnallocated(bob, 0);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.InsufficientUnallocated.selector, 1, 0));
        vault.withdrawUnallocated(bob, 1);
        vm.stopPrank();
    }

    // ---------- аварійна зупинка ----------

    function test_Pause_BlocksCreateReleaseAndRevoke() public {
        uint256 id = _create(alice, true);
        vm.warp(start + 180 days);
        vm.prank(admin);
        vault.pause();

        vm.expectRevert(Pausable.EnforcedPause.selector);
        vm.prank(alice);
        vault.release(id);

        vm.startPrank(admin);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        vault.revoke(id);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        vault.createSchedule(bob, AMOUNT, uint64(block.timestamp), 0, DURATION, true);
        vault.unpause();
        vm.stopPrank();

        vm.prank(alice);
        vault.release(id);
        assertEq(token.balanceOf(alice), 600 ether);
    }

    function test_Pause_RevertsForNonPauser() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, vault.PAUSER_ROLE()
            )
        );
        vm.prank(stranger);
        vault.pause();
    }

    // ---------- читання частинами ----------

    function test_Pagination_SchedulesAndBeneficiaryIndex() public {
        _create(alice, true);
        _create(bob, true);
        _create(alice, false);

        VestingVault.Schedule[] memory page = vault.getSchedules(1, 5);
        assertEq(page.length, 2);
        assertEq(page[0].beneficiary, bob);
        assertEq(page[1].beneficiary, alice);
        assertEq(vault.getSchedules(3, 5).length, 0);

        assertEq(vault.scheduleCountOf(alice), 2);
        uint256[] memory ids = vault.schedulesOf(alice, 0, 1);
        assertEq(ids.length, 1);
        assertEq(ids[0], 0);
        ids = vault.schedulesOf(alice, 1, 10);
        assertEq(ids[0], 2);
        assertEq(vault.schedulesOf(alice, 2, 10).length, 0);
    }

    function test_Views_RevertForUnknownSchedule() public {
        vm.expectRevert(abi.encodeWithSelector(VestingVault.ScheduleNotFound.selector, 0));
        vault.releasable(0);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.ScheduleNotFound.selector, 0));
        vault.vestedAmount(0, block.timestamp);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.ScheduleNotFound.selector, 0));
        vault.stateOf(0);
        vm.expectRevert(abi.encodeWithSelector(VestingVault.ScheduleNotFound.selector, 0));
        vault.getSchedule(0);
    }

    // ---------- фазинг ----------

    /// @dev Розблокована сума не спадає з часом і ніколи не перевищує загальну
    function testFuzz_VestedIsMonotonicAndBounded(uint64 t1, uint64 t2) public {
        uint256 id = _create(alice, true);
        t1 = uint64(bound(t1, block.timestamp, start + DURATION * 2));
        t2 = uint64(bound(t2, t1, start + DURATION * 2));
        uint256 v1 = vault.vestedAmount(id, t1);
        uint256 v2 = vault.vestedAmount(id, t2);
        assertLe(v1, v2);
        assertLe(v2, AMOUNT);
    }

    /// @dev Будь-яка послідовність виплат у сумі дає рівно загальну кількість
    function testFuzz_ReleasesSumToTotal(uint64 step1, uint64 step2, uint128 amount) public {
        amount = uint128(bound(amount, 1, SUPPLY));
        step1 = uint64(bound(step1, CLIFF, DURATION));
        step2 = uint64(bound(step2, step1, DURATION));
        vm.prank(admin);
        uint256 id = vault.createSchedule(alice, amount, start, CLIFF, DURATION, false);

        vm.startPrank(alice);
        vm.warp(start + step1);
        if (vault.releasable(id) > 0) vault.release(id);
        vm.warp(start + step2);
        if (vault.releasable(id) > 0) vault.release(id);
        vm.warp(start + DURATION);
        if (vault.releasable(id) > 0) vault.release(id);
        vm.stopPrank();

        assertEq(token.balanceOf(alice), amount);
        assertEq(token.balanceOf(address(vault)), 0);
    }
}
