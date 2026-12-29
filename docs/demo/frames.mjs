// Takes a picture of each frame of index.html with a headless Chrome. Usage: node frames.mjs <folder> [seconds…]
// Writes the pictures and frames.txt, with a file and its duration in hundredths of a second on each line.
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const STEP = 7;
const [folder, ...moments] = process.argv.slice(2);
const profile = mkdtempSync(join(tmpdir(), "saywright-demo-"));
const chrome = spawn(process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  ["--headless", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "--no-first-run", "--hide-scrollbars", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
try {
  const address = await new Promise((resolve, reject) => {
    let log = "";
    chrome.stderr.on("data", (data) => { log += data; const found = log.match(/ws:\/\/\S+/); if (found) resolve(new URL(found[0])); });
    chrome.on("error", reject);
    chrome.on("exit", () => reject(new Error(`Chrome did not start: ${log}`)));
  });
  const page = (await (await fetch(`http://${address.host}/json`)).json()).find((target) => target.type === "page");
  const socket = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve) => { socket.onopen = resolve; });
  const waiting = new Map();
  let loaded;
  const isLoaded = new Promise((resolve) => { loaded = resolve; });
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    if (message.method === "Page.loadEventFired") loaded();
    if (message.error) throw new Error(message.error.message);
    waiting.get(message.id)?.(message.result);
    waiting.delete(message.id);
  };
  let id = 0;
  const send = (method, params = {}) => new Promise((resolve) => { waiting.set(++id, resolve); socket.send(JSON.stringify({ id, method, params })); });
  const evaluate = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result.value;

  await send("Page.enable");
  await send("Emulation.setDeviceMetricsOverride", { width: 880, height: 560, deviceScaleFactor: 2, mobile: false });
  await send("Page.navigate", { url: `${pathToFileURL(join(import.meta.dirname, "index.html"))}#frames` });
  await isLoaded;
  await evaluate("document.fonts.ready.then(() => true)");

  const duration = Math.round(await evaluate("duration") * 100);
  const times = moments.length ? moments.map((moment) => moment * 100) : Array.from({ length: Math.floor(duration / STEP) }, (_, i) => i * STEP);
  const frames = [];
  let last;
  for (const time of times) {
    await evaluate(`draw(${time / 100})`);
    const { data } = await send("Page.captureScreenshot", { format: "png" });
    if (data === last) { frames.at(-1).length += STEP; continue; }
    last = data;
    const name = `${String(frames.length).padStart(4, "0")}.png`;
    writeFileSync(join(folder, name), Buffer.from(data, "base64"));
    frames.push({ name, length: STEP });
  }
  writeFileSync(join(folder, "frames.txt"), frames.map((frame) => `${frame.name} ${frame.length}\n`).join(""));
  socket.close();
} finally {
  const gone = new Promise((resolve) => (chrome.exitCode === null ? chrome.once("exit", resolve) : resolve()));
  chrome.kill();
  await gone;
  rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
}
