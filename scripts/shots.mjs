// Screenshots through headless Chrome's debugging protocol. Node 22+, no packages.
//   node scripts/shots.mjs <out-dir> <base-url> <shots.json>
// shots.json: [{ "name", "path", "width", "height", "dark"?, "full"?, "js"?, "touch"? }]; "js" runs first and its result is printed.
import { spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const [out, base, list] = process.argv.slice(2);
const shots = JSON.parse(readFileSync(list, "utf8"));
const profile = mkdtempSync(join(tmpdir(), "daemondex-chrome-"));
const chrome = spawn(process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  ["--headless=new", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "--no-first-run", "--hide-scrollbars", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
const wsUrl = await new Promise((ok, no) => {
  let text = "";
  chrome.stderr.on("data", (d) => { text += d; const m = text.match(/ws:\/\/\S+/); if (m) ok(m[0]); });
  setTimeout(() => no(new Error("Chrome did not start: " + text)), 20000);
});
const ws = new WebSocket(wsUrl);
await new Promise((ok) => (ws.onopen = ok));
let id = 0;
const waiting = new Map(), listeners = new Set();
ws.onmessage = ({ data }) => { const m = JSON.parse(data); if (m.id) { const [ok, no] = waiting.get(m.id); m.error ? no(new Error(m.error.message)) : ok(m.result); } else listeners.forEach((f) => f(m)); };
const send = (method, params = {}, sessionId) => new Promise((ok, no) => { waiting.set(++id, [ok, no]); ws.send(JSON.stringify({ id, method, params, sessionId })); });
let failed = false;
try {
  for (const s of shots) {
    const { targetId } = await send("Target.createTarget", { url: "about:blank" });
    const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });
    const on = (m, p) => send(m, p, sessionId);
    const problems = [];
    const watch = (m) => { if (m.sessionId === sessionId && (m.method === "Runtime.exceptionThrown" || (m.method === "Log.entryAdded" && m.params.entry.level === "error"))) problems.push(JSON.stringify(m.params).slice(0, 300)); };
    listeners.add(watch);
    await on("Page.enable"); await on("Runtime.enable"); await on("Log.enable");
    await on("Emulation.setDeviceMetricsOverride", { width: s.width, height: s.height, deviceScaleFactor: s.scale || 1, mobile: !!s.touch });
    await on("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: s.dark ? "dark" : "light" }] });
    const loaded = new Promise((ok) => { const f = (m) => { if (m.sessionId === sessionId && m.method === "Page.loadEventFired") { listeners.delete(f); ok(); } }; listeners.add(f); });
    await on("Page.navigate", { url: base + s.path });
    await loaded;
    await on("Runtime.evaluate", { expression: "document.fonts.ready", awaitPromise: true });
    if (s.js) {
      const r = await on("Runtime.evaluate", { expression: s.js, awaitPromise: true, returnByValue: true });
      console.log(s.name, r.exceptionDetails ? "FAILED " + r.exceptionDetails.exception?.description : JSON.stringify(r.result.value));
      if (r.exceptionDetails) failed = true;
    }
    const { data } = await on("Page.captureScreenshot", { format: "png", captureBeyondViewport: !!s.full });
    writeFileSync(join(out, s.name + ".png"), Buffer.from(data, "base64"));
    if (problems.length) { failed = true; console.log(s.name, "page errors:", problems.join("\n")); }
    await send("Target.closeTarget", { targetId });
  }
} finally {
  await send("Browser.close").catch(() => {});
  await new Promise((ok) => (chrome.exitCode !== null ? ok() : chrome.once("exit", ok)));
  rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
}
process.exit(failed ? 1 : 0);
