#!/usr/bin/env node
// Test runner for gesture-classify
// Scans data/*.jsonl, pipes each through gesture-classify -v --json,
// compares detected gestures+lines against data/*.json expectations.

const { execSync } = require("child_process");
const fs = require("fs");
const path = require("path");

const dataDir = path.join(__dirname, "data");
const classify = path.join(__dirname, "dist", "gesture-classify");

const files = fs
  .readdirSync(dataDir)
  .filter((f) => f.endsWith(".jsonl"))
  .sort();

let pass = 0;
let fail = 0;

for (const jsonlFile of files) {
  const base = jsonlFile.replace(/\.jsonl$/, "");
  const jsonFile = path.join(dataDir, base + ".json");
  const jsonlPath = path.join(dataDir, jsonlFile);

  if (!fs.existsSync(jsonFile)) {
    console.log(`? ${jsonlFile.padEnd(34)} NO EXPECTATION FILE`);
    fail++;
    continue;
  }

  const expected = JSON.parse(fs.readFileSync(jsonFile, "utf8"));

  let stdout;
  try {
    stdout = execSync(`cat "${jsonlPath}" | "${classify}" -v --json`, {
      encoding: "utf8",
      stdio: ["pipe", "pipe", "pipe"],
    }).trim();
  } catch (e) {
    console.log(`✗ ${jsonlFile.padEnd(34)} CRASHED`);
    fail++;
    continue;
  }

  const detected = JSON.parse(stdout);

  const ok = JSON.stringify(detected) === JSON.stringify(expected);

  if (ok) {
    const names = detected.map((d) => d.gesture);
    const unique = [...new Set(names)].sort();
    const label =
      detected.length === 0
        ? "none"
        : `${names.length}x [${unique.join(", ")}]`;
    console.log(`✓ ${jsonlFile.padEnd(34)} detected: ${label}`);
    pass++;
  } else {
    const names = detected.map((d) => d.gesture);
    const unique = [...new Set(names)].sort();
    const detLabel =
      detected.length === 0
        ? "none"
        : `${names.length}x [${unique.join(", ")}]`;
    console.log(`✗ ${jsonlFile.padEnd(34)} detected: ${detLabel}`);
    console.log(`    expected: ${JSON.stringify(expected)}`);
    console.log(`    actual:   ${JSON.stringify(detected)}`);
    fail++;
  }
}

console.log(`\n${pass}/${pass + fail} passed`);
process.exit(fail > 0 ? 1 : 0);
