// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {VestToken} from "../src/VestToken.sol";
import {BeneficiaryRegistry} from "../src/BeneficiaryRegistry.sol";
import {VestingVault} from "../src/VestingVault.sol";

/// @notice Спільне оточення для тестів: токен, реєстр, вестинг, адміністратор і два отримувачі
abstract contract BaseTest is Test {
    uint256 internal constant SUPPLY = 1_000_000 ether;
    uint256 internal constant AMOUNT = 1200 ether;
    uint64 internal constant CLIFF = 30 days;
    uint64 internal constant DURATION = 360 days;

    address internal admin = makeAddr("admin");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal stranger = makeAddr("stranger");

    VestToken internal token;
    BeneficiaryRegistry internal registry;
    VestingVault internal vault;
    uint64 internal start;

    function setUp() public virtual {
        vm.warp(1_700_000_000);
        start = uint64(block.timestamp + 1 days);

        vm.startPrank(admin);
        token = new VestToken(admin, SUPPLY);
        registry = new BeneficiaryRegistry(admin);
        vault = new VestingVault(token, registry, admin);
        registry.register(alice, "Alice", BeneficiaryRegistry.Category.Team);
        registry.register(bob, "Bob", BeneficiaryRegistry.Category.Investor);
        token.approve(address(vault), type(uint256).max);
        vm.stopPrank();
    }

    function _create(address who, bool revocable) internal returns (uint256 id) {
        vm.prank(admin);
        id = vault.createSchedule(who, AMOUNT, start, CLIFF, DURATION, revocable);
    }
}
