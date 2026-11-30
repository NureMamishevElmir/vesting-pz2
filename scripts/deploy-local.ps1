# Запускає локальну мережу anvil (якщо ще не запущена), розгортає контракти і вебінтерфейс на http://127.0.0.1:5173
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

if (-not (Test-NetConnection 127.0.0.1 -Port 8545 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
    Start-Process anvil -ArgumentList "--chain-id", "31337" -WindowStyle Minimized
    Start-Sleep -Seconds 2
}

# Відомий тестовий ключ першого акаунта anvil; .env не перекриває вже задану змінну
$env:PRIVATE_KEY = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
forge script script/Deploy.s.sol --rpc-url localhost --broadcast
node scripts/export-abi.mjs

Write-Host "Інтерфейс: http://127.0.0.1:5173  (Ctrl+C зупиняє сервер)"
python -m http.server 5173 --bind 127.0.0.1 --directory frontend
