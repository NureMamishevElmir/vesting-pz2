// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {BaseTest} from "./Base.t.sol";
import {BeneficiaryRegistry} from "../src/BeneficiaryRegistry.sol";

contract BeneficiaryRegistryTest is BaseTest {
    function test_Token_MetadataAndSupply() public view {
        assertEq(token.name(), "NURE Vest Token");
        assertEq(token.symbol(), "NVT");
        assertEq(token.totalSupply(), SUPPLY);
        assertEq(token.balanceOf(admin), SUPPLY);
    }

    function test_Constructor_RevertsOnZeroAdmin() public {
        vm.expectRevert(BeneficiaryRegistry.ZeroAddress.selector);
        new BeneficiaryRegistry(address(0));
    }

    function test_Register_StoresRecordAndEmits() public {
        vm.expectEmit(true, false, false, true, address(registry));
        emit BeneficiaryRegistry.BeneficiaryRegistered(
            stranger, "Carol", BeneficiaryRegistry.Category.Advisor
        );
        vm.prank(admin);
        registry.register(stranger, "Carol", BeneficiaryRegistry.Category.Advisor);

        BeneficiaryRegistry.Beneficiary memory b = registry.getBeneficiary(stranger);
        assertEq(b.name, bytes32("Carol"));
        assertEq(uint8(b.category), uint8(BeneficiaryRegistry.Category.Advisor));
        assertEq(b.registeredAt, block.timestamp);
        assertTrue(b.active);
        assertTrue(registry.isActive(stranger));
        assertEq(registry.count(), 3);
    }

    function test_Register_RevertsForNonRegistrar() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, registry.REGISTRAR_ROLE()
            )
        );
        vm.prank(stranger);
        registry.register(stranger, "Carol", BeneficiaryRegistry.Category.Team);
    }

    function test_Register_RevertsOnZeroAddress() public {
        vm.expectRevert(BeneficiaryRegistry.ZeroAddress.selector);
        vm.prank(admin);
        registry.register(address(0), "Zero", BeneficiaryRegistry.Category.Team);
    }

    function test_Register_RevertsOnEmptyName() public {
        vm.expectRevert(BeneficiaryRegistry.EmptyName.selector);
        vm.prank(admin);
        registry.register(stranger, "", BeneficiaryRegistry.Category.Team);
    }

    function test_Register_RevertsWhenAlreadyRegistered() public {
        vm.expectRevert(abi.encodeWithSelector(BeneficiaryRegistry.AlreadyRegistered.selector, alice));
        vm.prank(admin);
        registry.register(alice, "Alice 2", BeneficiaryRegistry.Category.Team);
    }

    function test_DeactivateAndReactivate_EmitAndSwitchState() public {
        vm.expectEmit(true, false, false, false, address(registry));
        emit BeneficiaryRegistry.BeneficiaryDeactivated(alice);
        vm.prank(admin);
        registry.deactivate(alice);
        assertFalse(registry.isActive(alice));

        vm.expectEmit(true, false, false, false, address(registry));
        emit BeneficiaryRegistry.BeneficiaryReactivated(alice);
        vm.prank(admin);
        registry.reactivate(alice);
        assertTrue(registry.isActive(alice));
    }

    function test_Deactivate_RevertsForUnknownAccount() public {
        vm.expectRevert(abi.encodeWithSelector(BeneficiaryRegistry.NotRegistered.selector, stranger));
        vm.prank(admin);
        registry.deactivate(stranger);
    }

    function test_Reactivate_RevertsWhenAlreadyActive() public {
        vm.expectRevert(abi.encodeWithSelector(BeneficiaryRegistry.AlreadyInState.selector, alice, true));
        vm.prank(admin);
        registry.reactivate(alice);
    }

    function test_GetBeneficiary_RevertsForUnknownAccount() public {
        vm.expectRevert(abi.encodeWithSelector(BeneficiaryRegistry.NotRegistered.selector, stranger));
        registry.getBeneficiary(stranger);
    }

    function test_List_ReturnsPages() public view {
        (address[] memory a, BeneficiaryRegistry.Beneficiary[] memory r) = registry.list(0, 1);
        assertEq(a.length, 1);
        assertEq(a[0], alice);
        assertEq(r[0].name, bytes32("Alice"));

        (a, r) = registry.list(1, 10);
        assertEq(a.length, 1);
        assertEq(a[0], bob);

        (a, r) = registry.list(2, 10);
        assertEq(a.length, 0);
        assertEq(r.length, 0);
    }
}
