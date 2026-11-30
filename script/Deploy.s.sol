// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {VestToken} from "../src/VestToken.sol";
import {BeneficiaryRegistry} from "../src/BeneficiaryRegistry.sol";
import {VestingVault} from "../src/VestingVault.sol";

/// @notice Розгортає токен, реєстр і контракт вестингу та записує адреси у frontend/deployments/<chainId>.json
/// @dev Ключ у коді не зберігається: він береться зі змінної оточення PRIVATE_KEY (файл .env)
///      або з параметра forge script (--private-key / --account).
///      Параметри з оточення (необов'язкові):
///        ADMIN         адреса адміністратора (за замовчуванням той, хто розгортає)
///        TOKEN_SUPPLY  емісія у цілих токенах (за замовчуванням 1 000 000)
contract Deploy is Script {
    function run() external returns (VestToken token, BeneficiaryRegistry registry, VestingVault vault) {
        uint256 pk = vm.envOr("PRIVATE_KEY", uint256(0)); // з .env; якщо порожньо — акаунт із параметрів forge
        if (pk != 0) vm.startBroadcast(pk);
        else vm.startBroadcast();
        (, address deployer,) = vm.readCallers();
        address admin = vm.envOr("ADMIN", deployer);
        uint256 supply = vm.envOr("TOKEN_SUPPLY", uint256(1_000_000)) * 1e18;

        token = new VestToken(admin, supply);
        registry = new BeneficiaryRegistry(admin);
        vault = new VestingVault(token, registry, admin);
        vm.stopBroadcast();

        console.log("VestToken          ", address(token));
        console.log("BeneficiaryRegistry", address(registry));
        console.log("VestingVault       ", address(vault));

        string memory key = "deployment";
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeUint(key, "block", block.number);
        vm.serializeAddress(key, "admin", admin);
        vm.serializeAddress(key, "token", address(token));
        vm.serializeAddress(key, "registry", address(registry));
        string memory json = vm.serializeAddress(key, "vault", address(vault));
        vm.writeJson(json, string.concat("frontend/deployments/", vm.toString(block.chainid), ".json"));
    }
}
