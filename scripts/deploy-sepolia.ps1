# Розгортає контракти в Sepolia і верифікує код на Etherscan. Ключі беруться з .env (див. .env.example).
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

if (-not (Test-Path .env)) { throw "Немає файлу .env — скопіюйте .env.example у .env і заповніть." }

forge script script/Deploy.s.sol --rpc-url sepolia --broadcast --verify -vv
node scripts/export-abi.mjs
Get-Content frontend/deployments/11155111.json
