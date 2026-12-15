# NURE Vesting — поступове розблокування токенів (ПЗ 2)

Система з трьох смарт-контрактів на Solidity і вебінтерфейс до неї. Сценарій E «Поступове
розблокування токенів (вестинг)». Практичне заняття № 2 з дисципліни «Блокчейн-технології», ХНУРЕ.
Автор: Мамішев Е. І., гр. ПЗПІ-23-6.

| Контракт | Що робить |
|---|---|
| [`VestToken`](src/VestToken.sol) | токен NVT стандарту ERC-20 (OpenZeppelin), фіксована емісія |
| [`BeneficiaryRegistry`](src/BeneficiaryRegistry.sol) | реєстр отримувачів з ролями, читання частинами |
| [`VestingVault`](src/VestingVault.sol) | графіки: cliff, лінійне розблокування, відкликання, резерв, аварійна зупинка |

`VestingVault` звертається до реєстру через [`IBeneficiaryRegistry`](src/interfaces/IBeneficiaryRegistry.sol),
до токена — через `IERC20`; вебінтерфейс і контракт-атакувальник — через [`IVestingVault`](src/interfaces/IVestingVault.sol).
Ролі, користувацькі сценарії і діаграма станів: [docs/requirements.md](docs/requirements.md).

## Вимоги

- [Foundry](https://getfoundry.sh) 1.x (`forge`, `anvil`, `cast`)
- Node.js 18+ (лише для експорту ABI у вебінтерфейс)
- Python 3 (статичний сервер для інтерфейсу; `pip install slither-analyzer` для аналізу)
- MetaMask у браузері

```bash
git clone --recursive https://github.com/NureMamishevElmir/vesting-pz2
cd vesting-pz2
forge build
```

## Тести, покриття, газ, Slither

```bash
forge test                      # 50 тестів: модульні, фазинг, інваріанти, атака
forge coverage --no-match-coverage "test|script" --report summary
forge test --gas-report --no-match-path "test/invariant/*"
slither .                       # налаштування у slither.config.json
```

Покриття: рядки 100 % (136/136), гілки 97,7 % (42/43), функції 100 %.

## Локальний запуск

```powershell
.\scripts\deploy-local.ps1      # anvil + розгортання + інтерфейс на http://127.0.0.1:5173
```

У MetaMask додайте мережу `http://127.0.0.1:8545` (chain id 31337) та імпортуйте два тестові акаунти anvil:
перший — адміністратор з усіма ролями і всією емісією, другий — отримувач. На локальній мережі в інтерфейсі є
кнопки перемотування часу (+1, +30, +180 днів).

## Розгортання в Sepolia

1. Скопіюйте `.env.example` у `.env` і заповніть `SEPOLIA_RPC_URL`, `PRIVATE_KEY` (тестовий акаунт з Sepolia ETH
   із крана) та `ETHERSCAN_API_KEY`.
2. Запустіть:

```powershell
.\scripts\deploy-sepolia.ps1    # forge script ... --broadcast --verify
```

Скрипт пише адреси у `frontend/deployments/11155111.json`, інтерфейс підхоплює їх автоматично.

| Контракт | Адреса в Sepolia |
|---|---|
| VestToken | [`0xcfF7A9e1422A6124f33936b68F6575988E082668`](https://sepolia.etherscan.io/address/0xcfF7A9e1422A6124f33936b68F6575988E082668#code) (код верифіковано) |
| BeneficiaryRegistry | [`0xE52fCaf4e1253Ef294F9a23fd8CC8d30a7EE3a95`](https://sepolia.etherscan.io/address/0xE52fCaf4e1253Ef294F9a23fd8CC8d30a7EE3a95#code) (код верифіковано) |
| VestingVault | [`0x971b961bC0b8c115A00290b4d676d752D8d815d2`](https://sepolia.etherscan.io/address/0x971b961bC0b8c115A00290b4d676d752D8d815d2#code) (код верифіковано) |

## Вебінтерфейс

[`frontend/`](frontend) — статична сторінка на ethers.js без збирання. Підключає MetaMask, перевіряє мережу
і пропонує перемкнутися, показує стан контрактів, графіки і отримувачів сторінками, надсилає транзакції зі
статусом «очікує → підтверджено / помилка», сама оновлюється за подіями контрактів і перекладає власні
помилки контрактів у зрозумілі повідомлення. Кожен коміт у `main` після зелених тестів викладається на
GitHub Pages (`.github/workflows/test.yml`).

## Атака на власний контракт

[`test/attack/VulnerableVestingVault.sol`](test/attack/VulnerableVestingVault.sol) — копія контракту, де у функції
`withdrawUnallocated` навмисно пропущено перевірку ролі адміністратора. Контракт-атакувальник
[`ReserveThief`](test/attack/ReserveThief.sol) виводить увесь резерв відкликаних токенів собі.
[`Attack.t.sol`](test/attack/Attack.t.sol) запускає ту саму атаку проти обох версій: на вразливій викрадено
1200 NVT, на правильній транзакція відхиляється з `AccessControlUnauthorizedAccount`, резерв цілий.

## Оптимізації газу

Медіанний газ за `forge test --gas-report` (повні звіти: [до](results/gas_before.txt), [після](results/gas_after.txt)).

| Функція | До | Після | Економія | Що зроблено |
|---|---:|---:|---:|---|
| `VestingVault.createSchedule` | 254 426 | 165 896 | 88 530 (−34,8 %) | структура `Schedule` упакована з 7 слотів у 3 (`uint64` для часу, `uint128` для сум, `bool` поруч з адресою) |
| `BeneficiaryRegistry.register` | 141 365 | 98 840 | 42 525 (−30,1 %) | ім'я `string` → `bytes32`, решта полів в одному слоті |
| `VestingVault.release` | 63 165 | 54 966 | 8 199 (−13,0 %) | наслідок упаковки: `released` і `total` в одному слоті, одне читання і один запис |

## Slither

Після виправлень лишилося 13 зауважень двох типів, усі розібрано ([повний звіт](results/slither.txt)):

- **incorrect-equality** (2): `registeredAt == 0` — перевірка, що запис існує, а не порівняння балансу;
  `amount == 0` у `release` — сума рахується з власного обліку контракту (`total`, `released`), а не з
  `balanceOf`, тому підкинути токени і зламати порівняння не можна. Третє зауваження (`vested == s.total`
  у `revoke`) виправлено на `>=`.
- **timestamp** (11): розблокування за визначенням залежить від часу. Валідатор може зсунути мітку часу на
  секунди, а cliff і тривалість вимірюються днями, тож вигода від зсуву мізерна. Частина зауважень
  хибні: Slither позначає всю функцію, якщо в ній є будь-яке порівняння з часом (`id >= length` тощо).

## Структура

```
src/                 контракти та інтерфейси
test/                тести (модульні, фазинг), test/invariant — інваріанти, test/attack — атака
script/Deploy.s.sol  розгортання з параметрами з оточення
frontend/            вебінтерфейс (index.html, app.js, abi.js, deployments/)
docs/                вимоги, діаграми (.drawio + PNG)
results/             звіти газу і Slither
scripts/             запуск локально, розгортання в Sepolia, експорт ABI
```

Ключів у репозиторії немає: `.env` у `.gitignore`, приклад — `.env.example`.
