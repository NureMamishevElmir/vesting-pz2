import { ethers } from "https://cdn.jsdelivr.net/npm/ethers@6.13.4/+esm";
import { VestTokenAbi, BeneficiaryRegistryAbi, VestingVaultAbi } from "./abi.js";

// ---------- налаштування ----------

const NETWORKS = {
  31337: { name: "Локальна (anvil)", rpc: "http://127.0.0.1:8545", explorer: null },
  11155111: { name: "Sepolia", rpc: "https://ethereum-sepolia-rpc.publicnode.com", explorer: "https://sepolia.etherscan.io" },
};
const PAGE = 5;
const STATES = ["Очікує", "Розблоковується", "Повністю розблоковано", "Завершено", "Відкликано"];
const CATEGORIES = ["Команда", "Інвестор", "Радник"];

// Зрозумілі пояснення для власних помилок контрактів і помилок OpenZeppelin
const ERROR_TEXT = {
  ZeroAddress: () => "Адреса не може бути нульовою.",
  ZeroAmount: () => "Кількість має бути більшою за нуль.",
  EmptyName: () => "Вкажіть ім'я отримувача.",
  AlreadyRegistered: (a) => `Адресу ${short(a[0])} уже зареєстровано.`,
  NotRegistered: (a) => `Адреса ${short(a[0])} не зареєстрована в реєстрі.`,
  AlreadyInState: (a) => (a[1] ? "Отримувач уже активний." : "Отримувач уже деактивований."),
  InvalidDuration: () => "Тривалість має бути більшою за нуль, а cliff — не довшим за тривалість.",
  StartInPast: () => "Старт графіка не може бути в минулому.",
  BeneficiaryNotActive: (a) => `Отримувач ${short(a[0])} не зареєстрований або деактивований. Спершу зареєструйте його.`,
  ScheduleNotFound: (a) => `Графіка #${a[0]} не існує.`,
  NotBeneficiary: (a) => `Забрати токени графіка #${a[0]} може лише його отримувач.`,
  NothingToRelease: (a) => `Для графіка #${a[0]} зараз немає розблокованих токенів. Дочекайтеся кінця cliff.`,
  NotRevocable: (a) => `Графік #${a[0]} створено як невідкличний.`,
  AlreadyRevoked: (a) => `Графік #${a[0]} уже відкликано.`,
  AlreadyFullyVested: (a) => `Графік #${a[0]} уже повністю розблоковано — відкликати нічого.`,
  InsufficientUnallocated: (a) => `У резерві лише ${fmt(a[1])} NVT, а запитано ${fmt(a[0])}.`,
  AccessControlUnauthorizedAccount: (a) => `У акаунта ${short(a[0])} немає ролі «${roleName(a[1])}» для цієї дії.`,
  EnforcedPause: () => "Контракт аварійно зупинено. Дочекайтеся, поки його відновлять.",
  ExpectedPause: () => "Контракт і так працює, зупинки немає.",
  ERC20InsufficientBalance: (a) => `Недостатньо NVT: є ${fmt(a[1])}, потрібно ${fmt(a[2])}.`,
  ERC20InsufficientAllowance: () => "Контракту не дозволено списати стільки токенів.",
  SafeCastOverflowedUintDowncast: () => "Кількість завелика.",
};

// ---------- стан ----------

let provider, signer, account, chainId, dep;
let token, registry, vault, readVault;
let roles = {};
let schPage = 0, benPage = 0, lastBlock = 0, pollTimer;
const errIface = new ethers.Interface(
  dedupe([...VestingVaultAbi, ...BeneficiaryRegistryAbi, ...VestTokenAbi].filter((x) => x.type === "error"))
);

const $ = (id) => document.getElementById(id);
const short = (a) => (a ? `${a.slice(0, 6)}…${a.slice(-4)}` : "—");
const fmt = (v) => Number(ethers.formatUnits(v, 18)).toLocaleString("uk-UA", { maximumFractionDigits: 4 });
const date = (ts) => new Date(Number(ts) * 1000).toLocaleString("uk-UA", { dateStyle: "short", timeStyle: "short" });

function dedupe(items) {
  const seen = new Set();
  return items.filter((i) => {
    const k = i.name + i.inputs.map((x) => x.type).join(",");
    return seen.has(k) ? false : seen.add(k);
  });
}

function roleName(hash) {
  const names = { [ethers.ZeroHash]: "адміністратор" };
  for (const [r, n] of [["MANAGER_ROLE", "менеджер"], ["PAUSER_ROLE", "зупинка"], ["REGISTRAR_ROLE", "реєстратор"]]) {
    names[ethers.id(r)] = n;
  }
  return names[hash] ?? hash;
}

// ---------- журнал ----------

function log(text, kind = "", link) {
  const li = document.createElement("li");
  li.className = kind;
  li.innerHTML = `<time>${new Date().toLocaleTimeString("uk-UA")}</time><span></span>`;
  li.lastChild.textContent = text;
  if (link) {
    const a = document.createElement("a");
    a.href = link; a.target = "_blank"; a.textContent = " ↗";
    li.lastChild.append(a);
  }
  $("log").prepend(li);
  return li;
}

function explainError(e) {
  if (e?.code === "ACTION_REJECTED" || e?.info?.error?.code === 4001) return "Транзакцію скасовано в гаманці.";
  const data = e?.data ?? e?.error?.data ?? e?.info?.error?.data ?? e?.info?.error?.data?.data ?? e?.revert?.data;
  const hex = typeof data === "string" ? data : data?.data;
  if (hex && hex.length >= 10) {
    try {
      const parsed = errIface.parseError(hex);
      const f = ERROR_TEXT[parsed.name];
      return f ? f(parsed.args) : `Контракт відхилив транзакцію: ${parsed.name}`;
    } catch {}
  }
  if (e?.revert?.name && ERROR_TEXT[e.revert.name]) return ERROR_TEXT[e.revert.name](e.revert.args);
  if (e?.code === "INSUFFICIENT_FUNDS") return "Недостатньо ETH для оплати газу.";
  if (e?.code === "INVALID_ARGUMENT" || e?.code === "BAD_DATA") return "Перевірте введені дані: " + (e.shortMessage ?? e.message);
  return e?.shortMessage ?? e?.message ?? String(e);
}

/** Надсилає транзакцію і показує її статус: очікує → підтверджено / помилка */
async function send(label, fn) {
  const li = log(`${label}: підпишіть транзакцію в MetaMask…`, "pending");
  try {
    const tx = await fn();
    const url = NETWORKS[chainId]?.explorer ? `${NETWORKS[chainId].explorer}/tx/${tx.hash}` : null;
    li.lastChild.textContent = `${label}: очікує підтвердження (${short(tx.hash)})`;
    const rc = await tx.wait();
    li.className = "ok";
    li.lastChild.textContent = `${label}: підтверджено в блоці ${rc.blockNumber}, газ ${rc.gasUsed}`;
    if (url) li.lastChild.append(Object.assign(document.createElement("a"), { href: url, target: "_blank", textContent: " ↗" }));
    await refresh();
    return rc;
  } catch (e) {
    li.className = "err";
    li.lastChild.textContent = `${label}: помилка — ${explainError(e)}`;
    console.error(e);
  }
}

// ---------- підключення ----------

async function connect() {
  if (!window.ethereum) {
    banner("MetaMask не знайдено. Встановіть розширення MetaMask і оновіть сторінку.");
    return;
  }
  provider = new ethers.BrowserProvider(window.ethereum);
  await provider.send("eth_requestAccounts", []);
  await setup();
  window.ethereum.on("accountsChanged", () => setup());
  window.ethereum.on("chainChanged", () => location.reload());
}

async function setup() {
  signer = await provider.getSigner();
  account = await signer.getAddress();
  chainId = Number((await provider.getNetwork()).chainId);
  $("account").textContent = short(account);
  $("account").className = "pill ok";
  $("connect").textContent = "Підключено";

  dep = await fetch(`deployments/${chainId}.json`, { cache: "no-store" }).then((r) => (r.ok ? r.json() : null)).catch(() => null);
  if (!NETWORKS[chainId] || !dep) {
    $("network").textContent = `мережа: ${chainId} — не підтримується`;
    $("network").className = "pill bad";
    const supported = await supportedChains();
    banner(
      `Контракти не розгорнуті в мережі ${chainId}. Перемкніть MetaMask на: ${supported.map((c) => NETWORKS[c].name).join(", ")}.`,
      supported[0]
    );
    return;
  }
  hideBanner();
  $("network").textContent = `мережа: ${NETWORKS[chainId].name}`;
  $("network").className = "pill ok";
  $("dev-tools").classList.toggle("hidden", chainId !== 31337);

  token = new ethers.Contract(dep.token, VestTokenAbi, signer);
  registry = new ethers.Contract(dep.registry, BeneficiaryRegistryAbi, signer);
  vault = new ethers.Contract(dep.vault, VestingVaultAbi, signer);
  readVault = vault;

  roles = {
    admin: await vault.hasRole(ethers.ZeroHash, account),
    manager: await vault.hasRole(await vault.MANAGER_ROLE(), account),
    pauser: await vault.hasRole(await vault.PAUSER_ROLE(), account),
    registrar: await registry.hasRole(await registry.REGISTRAR_ROLE(), account),
    beneficiary: await registry.isActive(account),
  };
  lastBlock = await provider.getBlockNumber();
  await refresh();
  clearInterval(pollTimer);
  pollTimer = setInterval(pollEvents, 3000);
}

async function supportedChains() {
  const out = [];
  for (const id of Object.keys(NETWORKS)) {
    const ok = await fetch(`deployments/${id}.json`, { method: "HEAD" }).then((r) => r.ok).catch(() => false);
    if (ok) out.push(Number(id));
  }
  return out;
}

function banner(text, switchTo) {
  const b = $("banner");
  b.innerHTML = "";
  b.append(Object.assign(document.createElement("span"), { textContent: text }));
  if (switchTo) {
    const btn = Object.assign(document.createElement("button"), { textContent: `Перемкнути на ${NETWORKS[switchTo].name}` });
    btn.onclick = () => switchNetwork(switchTo);
    b.append(btn);
  }
  b.classList.remove("hidden");
}
const hideBanner = () => $("banner").classList.add("hidden");

async function switchNetwork(id) {
  const hex = "0x" + id.toString(16);
  try {
    await window.ethereum.request({ method: "wallet_switchEthereumChain", params: [{ chainId: hex }] });
  } catch (e) {
    if (e.code === 4902) {
      await window.ethereum.request({
        method: "wallet_addEthereumChain",
        params: [{ chainId: hex, chainName: NETWORKS[id].name, rpcUrls: [NETWORKS[id].rpc],
          nativeCurrency: { name: "ETH", symbol: "ETH", decimals: 18 } }],
      });
    } else banner(explainError(e));
  }
}

// ---------- читання стану ----------

async function refresh() {
  if (!vault) return;
  const [bal, locked, unalloc, count, paused, blk] = await Promise.all([
    token.balanceOf(account), token.balanceOf(dep.vault), vault.unallocated(), vault.scheduleCount(),
    vault.paused(), provider.getBlock("latest"),
  ]);
  $("s-balance").textContent = fmt(bal);
  $("s-locked").textContent = fmt(locked);
  $("s-unallocated").textContent = fmt(unalloc);
  $("s-count").textContent = count.toString();
  $("s-paused").textContent = paused ? "зупинено" : "працює";
  $("s-paused").style.color = paused ? "var(--err)" : "var(--ok)";
  $("s-time").textContent = date(blk.timestamp);
  $("roles").innerHTML =
    Object.entries({ admin: "адміністратор", manager: "менеджер", pauser: "зупинка", registrar: "реєстратор", beneficiary: "отримувач" })
      .filter(([k]) => roles[k]).map(([, v]) => `<span class="badge">${v}</span>`).join("") || "немає (гість)";
  await Promise.all([renderSchedules(Number(count), blk.timestamp), renderBeneficiaries()]);
}

async function renderSchedules(count, now) {
  const tbody = $("schedules");
  let ids;
  if ($("only-mine").checked) {
    const n = Number(await vault.scheduleCountOf(account));
    ids = (await vault.schedulesOf(account, schPage * PAGE, PAGE)).map(Number);
    $("sch-page").textContent = `${schPage + 1} / ${Math.max(1, Math.ceil(n / PAGE))}`;
  } else {
    ids = [];
    for (let i = schPage * PAGE; i < Math.min(count, (schPage + 1) * PAGE); i++) ids.push(i);
    $("sch-page").textContent = `${schPage + 1} / ${Math.max(1, Math.ceil(count / PAGE))}`;
  }
  if (!ids.length) {
    tbody.innerHTML = `<tr><td colspan="8" class="muted">Графіків немає</td></tr>`;
    return;
  }
  const rows = await Promise.all(ids.map(async (id) => {
    const [s, st, rel] = await Promise.all([vault.getSchedule(id), vault.stateOf(id), vault.releasable(id)]);
    return { id, s, st: Number(st), rel };
  }));
  tbody.innerHTML = "";
  for (const { id, s, st, rel } of rows) {
    const tr = document.createElement("tr");
    const mine = s.beneficiary.toLowerCase() === account.toLowerCase();
    tr.innerHTML = `<td>${id}</td><td><code>${short(s.beneficiary)}</code>${mine ? " (я)" : ""}</td>
      <td><span class="state s${st}">${STATES[st]}</span></td>
      <td class="num">${fmt(s.total)}</td><td class="num">${fmt(s.released)}</td><td class="num">${fmt(rel)}</td>
      <td>${date(s.start + s.cliffDuration)}<br><span class="muted">${date(s.start + s.duration)}</span></td><td></td>`;
    const cell = tr.lastElementChild;
    if (mine) {
      const b = Object.assign(document.createElement("button"), { className: "small", textContent: "Забрати" });
      b.onclick = () => send(`Забрати токени #${id}`, () => vault.release(id));
      cell.append(b);
    }
    if (roles.manager && s.revocable && !s.revoked && st < 2) {
      const b = Object.assign(document.createElement("button"), { className: "small ghost", textContent: "Відкликати" });
      b.onclick = () => send(`Відкликати графік #${id}`, () => vault.revoke(id));
      cell.append(" ", b);
    }
    tbody.append(tr);
  }
}

async function renderBeneficiaries() {
  const total = Number(await registry.count());
  const [addrs, recs] = await registry.list(benPage * PAGE, PAGE);
  $("ben-page").textContent = `${benPage + 1} / ${Math.max(1, Math.ceil(total / PAGE))}`;
  const tbody = $("beneficiaries");
  tbody.innerHTML = addrs.length ? "" : `<tr><td colspan="5" class="muted">Отримувачів немає</td></tr>`;
  addrs.forEach((a, i) => {
    const r = recs[i];
    const tr = document.createElement("tr");
    tr.innerHTML = `<td><code>${a}</code></td><td></td><td>${CATEGORIES[Number(r.category)]}</td><td>${r.active ? "так" : "ні"}</td><td></td>`;
    tr.children[1].textContent = ethers.decodeBytes32String(r.name);
    if (roles.registrar) {
      const b = Object.assign(document.createElement("button"), { className: "small ghost", textContent: r.active ? "Деактивувати" : "Активувати" });
      b.onclick = () => send(`${r.active ? "Деактивувати" : "Активувати"} ${short(a)}`, () => (r.active ? registry.deactivate(a) : registry.reactivate(a)));
      tr.lastElementChild.append(b);
    }
    tbody.append(tr);
  });
}

// ---------- події ----------

const EVENT_TEXT = {
  BeneficiaryRegistered: (a) => `зареєстровано отримувача ${short(a[0])} (${ethers.decodeBytes32String(a[1])})`,
  BeneficiaryDeactivated: (a) => `деактивовано ${short(a[0])}`,
  BeneficiaryReactivated: (a) => `знову активовано ${short(a[0])}`,
  ScheduleCreated: (a) => `створено графік #${a[0]} для ${short(a[1])} на ${fmt(a[2])} NVT`,
  TokensReleased: (a) => `${short(a[1])} забрав ${fmt(a[2])} NVT з графіка #${a[0]}`,
  ScheduleRevoked: (a) => `графік #${a[0]} відкликано: лишилось отримувачу ${fmt(a[1])}, у резерв ${fmt(a[2])}`,
  UnallocatedWithdrawn: (a) => `з резерву виведено ${fmt(a[1])} NVT на ${short(a[0])}`,
  Paused: () => "контракт аварійно зупинено",
  Unpaused: () => "роботу контракту відновлено",
};

/** Опитує нові блоки і показує події контрактів; сторінка оновлюється сама */
async function pollEvents() {
  try {
    const latest = await provider.getBlockNumber();
    if (latest <= lastBlock) return;
    const from = lastBlock + 1;
    lastBlock = latest;
    const found = [];
    for (const c of [registry, vault]) {
      for (const ev of await c.queryFilter("*", from, latest)) {
        if (ev.fragment && EVENT_TEXT[ev.fragment.name]) found.push(ev);
      }
    }
    found.sort((a, b) => a.blockNumber - b.blockNumber || a.index - b.index);
    for (const ev of found) log(`Подія: ${EVENT_TEXT[ev.fragment.name](ev.args)}`, "event");
    if (found.length) {
      roles.beneficiary = await registry.isActive(account);
    }
    await refresh();
  } catch (e) {
    console.warn(e);
  }
}

// ---------- форми ----------

function requireAddress(v) {
  if (!ethers.isAddress(v)) throw new Error("Некоректна адреса: " + v);
  return ethers.getAddress(v);
}

function formHandler(id, fn) {
  $(id).addEventListener("submit", async (e) => {
    e.preventDefault();
    if (!vault) return banner("Спершу підключіть гаманець.");
    try {
      await fn(Object.fromEntries(new FormData(e.target)), e.target);
    } catch (err) {
      log(`Помилка: ${explainError(err)}`, "err");
    }
  });
}

formHandler("f-register", async (f) => {
  const name = f.name.trim();
  if (ethers.toUtf8Bytes(name).length > 31) throw new Error("Ім'я задовге: до 31 байта UTF-8 (≈15 кириличних літер).");
  await send(`Реєстрація ${name}`, () => registry.register(requireAddress(f.account.trim()), ethers.encodeBytes32String(name), Number(f.category)));
});

formHandler("f-create", async (f, form) => {
  const who = requireAddress(f.beneficiary.trim());
  const amount = ethers.parseUnits(f.amount, 18);
  // Останній блок може бути старим (локальна мережа без нових блоків), тому беремо пізніший із двох часів
  const now = Math.max((await provider.getBlock("latest")).timestamp, Math.floor(Date.now() / 1000));
  const start = BigInt(now) + BigInt(Math.round(Number(f.startIn) * 60)) + 15n; // запас на час до включення в блок
  const day = 86400;
  const cliff = BigInt(Math.round(Number(f.cliff) * day));
  const duration = BigInt(Math.round(Number(f.duration) * day));
  const allowance = await token.allowance(account, dep.vault);
  if (allowance < amount) {
    const ok = await send(`Дозвіл на списання ${f.amount} NVT`, () => token.approve(dep.vault, amount));
    if (!ok) return;
  }
  await send(`Створити графік для ${short(who)}`, () => vault.createSchedule(who, amount, start, cliff, duration, form.revocable.checked));
});

formHandler("f-withdraw", async (f) => {
  await send(`Вивести ${f.amount} NVT з резерву`, () => vault.withdrawUnallocated(requireAddress(f.to.trim()), ethers.parseUnits(f.amount, 18)));
});

$("pause").onclick = () => vault && send("Аварійна зупинка", () => vault.pause());
$("unpause").onclick = () => vault && send("Відновлення роботи", () => vault.unpause());
$("connect").onclick = () => connect().catch((e) => banner(explainError(e)));
$("only-mine").onchange = () => { schPage = 0; refresh(); };
$("sch-prev").onclick = () => { if (schPage > 0) { schPage--; refresh(); } };
$("sch-next").onclick = () => { schPage++; refresh().then(() => { if ($("schedules").textContent.includes("Графіків немає") && schPage > 0) { schPage--; refresh(); } }); };
$("ben-prev").onclick = () => { if (benPage > 0) { benPage--; refresh(); } };
$("ben-next").onclick = () => { benPage++; refresh().then(() => { if ($("beneficiaries").textContent.includes("Отримувачів немає") && benPage > 0) { benPage--; refresh(); } }); };

// Перемотування часу лише для локальної мережі anvil (через її RPC напряму, не через гаманець)
document.querySelectorAll("[data-warp]").forEach((b) => {
  b.onclick = async () => {
    const local = new ethers.JsonRpcProvider(NETWORKS[31337].rpc);
    await local.send("evm_increaseTime", [Number(b.dataset.warp)]);
    await local.send("evm_mine", []);
    log(`Час локальної мережі перемотано на ${Number(b.dataset.warp) / 86400} дн.`, "event");
    await refresh();
  };
});

// Якщо гаманець уже дозволив доступ — підключаємось без натискання кнопки
if (window.ethereum) {
  window.ethereum.request({ method: "eth_accounts" }).then((a) => a.length && connect()).catch(() => {});
}
