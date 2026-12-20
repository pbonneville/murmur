#!/usr/bin/env node
// Murmur's Claude Desktop extension: a stdio bridge to the MCP server that
// the Murmur app runs on this Mac at http://127.0.0.1:<port>/mcp.
//
// Claude Desktop talks to extensions over stdin/stdout, one JSON-RPC message
// per line; Murmur speaks MCP over HTTP on localhost. This forwards each
// message to Murmur and writes back its reply. Nothing leaves the machine.
// No dependencies: Node 18+ (bundled with Claude Desktop) has fetch.
"use strict";

const { execFile } = require("node:child_process");
const readline = require("node:readline");

const port = parseInt(process.env.MURMUR_PORT || "7531", 10) || 7531;
const url = `http://127.0.0.1:${port}/mcp`;
const openMurmur = (process.env.MURMUR_OPEN_APP || "true") !== "false";
const bundleID = "com.paulbonneville.Murmur";

let launched = false;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const log = (...a) => console.error("[murmur-bridge]", ...a);

/** Opens Murmur in the background (without taking focus), once. */
function launchMurmur() {
  if (launched || !openMurmur) return;
  launched = true;
  log("Murmur isn't answering; opening it");
  execFile("/usr/bin/open", ["-g", "-b", bundleID], (err) => {
    if (err) log("couldn't open Murmur:", err.message);
  });
}

/** POSTs one message; returns the reply text, or "" for a notification. */
async function post(body) {
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json, text/event-stream" },
    body,
  });
  if (res.status === 202) return "";
  if (!res.ok) throw new Error(`Murmur answered HTTP ${res.status}`);
  return (await res.text()).trim();
}

/** Forwards a message, opening Murmur and retrying for a while if it's not running. */
async function forward(body) {
  const deadline = Date.now() + 15000;
  for (;;) {
    try {
      return await post(body);
    } catch (err) {
      const refused = err.cause && ["ECONNREFUSED", "ECONNRESET"].includes(err.cause.code);
      if (!refused || Date.now() > deadline) throw err;
      launchMurmur();
      await sleep(500);
    }
  }
}

function errorReply(msg, text) {
  if (msg === null || typeof msg !== "object" || msg.id === undefined) return null;
  return JSON.stringify({
    jsonrpc: "2.0",
    id: msg.id,
    error: {
      code: -32000,
      message: text + (openMurmur ? "" : " Open the Murmur app and try again."),
    },
  });
}

// Messages are handled in order, so replies keep the order Claude sent them.
let queue = Promise.resolve();
readline.createInterface({ input: process.stdin }).on("line", (line) => {
  if (!line.trim()) return;
  queue = queue.then(async () => {
    try {
      const reply = await forward(line);
      if (reply) process.stdout.write(reply + "\n");
    } catch (err) {
      log(err.message);
      let msg = null;
      try { msg = JSON.parse(line); } catch {}
      const reply = errorReply(msg, `Couldn't reach Murmur on port ${port} (${err.message}).`);
      if (reply) process.stdout.write(reply + "\n");
    }
  });
});
process.stdin.on("end", () => queue.then(() => process.exit(0)));
