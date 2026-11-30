// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {BaseTest} from "../Base.t.sol";
import {VestingVault} from "../../src/VestingVault.sol";
import {IVestingVault} from "../../src/interfaces/IVestingVault.sol";
import {VulnerableVestingVault} from "./VulnerableVestingVault.sol";
import {ReserveThief} from "./ReserveThief.sol";

/// @notice Один і той самий сценарій атаки проти вразливої і правильної версій контракту
contract AttackTest is BaseTest {
    address internal attacker = makeAddr("attacker");

    /// @dev Готує резерв: створює графік і відкликає його до кінця cliff, усі токени йдуть у резерв
    function _prepareReserve(VestingVault target) internal {
        vm.startPrank(admin);
        token.approve(address(target), AMOUNT);
        uint256 id = target.createSchedule(alice, AMOUNT, start, CLIFF, DURATION, true);
        target.revoke(id);
        vm.stopPrank();
        assertEq(target.unallocated(), AMOUNT);
    }

    function test_Attack_SucceedsAgainstVulnerableVersion() public {
        VulnerableVestingVault weak = new VulnerableVestingVault(token, registry, admin);
        _prepareReserve(weak);

        vm.prank(attacker);
        ReserveThief thief = new ReserveThief(IVestingVault(address(weak)));
        vm.prank(attacker);
        uint256 stolen = thief.attack();

        assertEq(stolen, AMOUNT);
        assertEq(token.balanceOf(address(thief)), AMOUNT, "tokens stolen");
        assertEq(weak.unallocated(), 0);
    }

    function test_Attack_FailsAgainstFixedVersion() public {
        _prepareReserve(vault);

        vm.prank(attacker);
        ReserveThief thief = new ReserveThief(IVestingVault(address(vault)));

        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector,
                address(thief),
                vault.DEFAULT_ADMIN_ROLE()
            )
        );
        vm.prank(attacker);
        thief.attack();

        assertEq(token.balanceOf(address(thief)), 0);
        assertEq(vault.unallocated(), AMOUNT);
    }
}
