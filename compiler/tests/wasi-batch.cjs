// Test-only Preview 1 host. Python generates cases and checks every result.
// Compile the immutable module once; each input gets a fresh WASI host,
// WebAssembly instance and truncated private I/O files, with no preopens.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const { WASI } = require("node:wasi");

const moduleBytes = fs.readFileSync(process.argv[2]);
const moduleCode = new WebAssembly.Module(moduleBytes);
const inputs = JSON.parse(fs.readFileSync(0, "utf8"));
if (!Array.isArray(inputs)) throw new Error("Expected a JSON input array.");
const temp = process.argv[3];
const file = name => path.join(temp, name);

function invoke(encoded) {
  const input = Buffer.from(encoded, "base64");
  if (input.toString("base64") !== encoded || input.length > 65536) {
    throw new Error("Invalid bounded test input.");
  }
  fs.writeFileSync(file("in"), input, { mode: 0o600 });
  const stdin = fs.openSync(file("in"), "r");
  const stdout = fs.openSync(file("out"), "w", 0o600);
  const stderr = fs.openSync(file("err"), "w", 0o600);
  try {
    const wasi = new WASI({ version: "preview1", args: [], env: {},
      stdin, stdout, stderr, returnOnExit: true });
    const instance = new WebAssembly.Instance(moduleCode, wasi.getImportObject());
    const exit = wasi.start(instance);
    return { exit, stdout: fs.readFileSync(file("out")).toString("base64"),
      stderr: fs.readFileSync(file("err")).toString("base64") };
  } finally {
    fs.closeSync(stdin);
    fs.closeSync(stdout);
    fs.closeSync(stderr);
  }
}
const actual = inputs.map(invoke);
process.stdout.write(JSON.stringify(actual) + "\n");
