// Копіює ABI зібраних контрактів з out/ у frontend/abi.js (запускати після forge build)
import { readFileSync, writeFileSync } from "node:fs";

const names = ["VestToken", "BeneficiaryRegistry", "VestingVault"];
const abis = Object.fromEntries(
  names.map((n) => [n, JSON.parse(readFileSync(`out/${n}.sol/${n}.json`, "utf8")).abi])
);
writeFileSync(
  "frontend/abi.js",
  "// Згенеровано scripts/export-abi.mjs, не редагувати вручну\n" +
    Object.entries(abis)
      .map(([n, abi]) => `export const ${n}Abi = ${JSON.stringify(abi)};`)
      .join("\n") +
    "\n"
);
console.log("frontend/abi.js:", names.join(", "));
