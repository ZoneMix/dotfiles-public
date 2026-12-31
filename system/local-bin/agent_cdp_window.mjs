// node agent_cdp_window.mjs USER_DATA_DIR URL X Y WIDTH HEIGHT
// Opens URL in a new background window at the given screen frame, in the Chrome running on USER_DATA_DIR,
// through the DevTools port it wrote to DevToolsActivePort. A background window never takes focus.
// Prints the new target id. Exit 1 when Chrome refuses or cannot be reached.
import { readFileSync } from "node:fs";

const [udd, url, x, y, width, height] = process.argv.slice(2);
if (!udd || !url || [x, y, width, height].some((v) => !Number.isFinite(Number(v)))) {
  console.error("usage: node agent_cdp_window.mjs USER_DATA_DIR URL X Y WIDTH HEIGHT");
  process.exit(64);
}
const [port, path] = readFileSync(`${udd}/DevToolsActivePort`, "utf8").trim().split("\n");
const ws = new WebSocket(`ws://127.0.0.1:${port}${path}`);
const timer = setTimeout(() => fail("no answer from Chrome within 10 seconds"), 10000);

function fail(why) {
  console.error(`agent_cdp_window: ${why}`);
  process.exit(1);
}

ws.onopen = () => ws.send(JSON.stringify({
  id: 1,
  method: "Target.createTarget",
  params: { url, newWindow: true, background: true, left: +x, top: +y, width: +width, height: +height },
}));
ws.onmessage = (m) => {
  const r = JSON.parse(m.data);
  if (r.id !== 1) return;
  clearTimeout(timer);
  if (r.error) fail(`Target.createTarget refused: ${r.error.message}`);
  console.log(r.result.targetId);
  ws.close();
};
ws.onerror = (e) => fail(`cannot reach Chrome's DevTools port ${port}: ${e.message ?? e}`);
