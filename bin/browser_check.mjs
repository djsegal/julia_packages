#!/usr/bin/env node
// Run with Chrome's loopback DevTools port and an isolated Sandia profile.
import assert from "node:assert/strict";
import { once } from "node:events";
import { writeFile } from "node:fs/promises";
import { join } from "node:path";

const port = process.argv[2];
assert.match(port ?? "", /^\d+$/);
const base = "http://127.0.0.1:3777";
const screenshots = process.argv[3];
const page = await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: "PUT" }).then(r => r.json());
const socket = new WebSocket(page.webSocketDebuggerUrl);
await once(socket, "open");
let id = 0;
const pending = new Map();
const events = new Map();
socket.addEventListener("message", event => {
  const { id, result, error, method } = JSON.parse(event.data);
  if (id) {
    const { resolve, reject } = pending.get(id);
    pending.delete(id);
    if (error) reject(new Error(error.message));
    else resolve(result);
  } else if (events.has(method)) {
    events.get(method)();
    events.delete(method);
  }
});
function send(method, params = {}) {
  const request = ++id;
  return new Promise((resolve, reject) => {
    pending.set(request, { resolve, reject });
    socket.send(JSON.stringify({ id: request, method, params }));
  });
}
function event(method) {
  return new Promise(resolve => events.set(method, resolve));
}
function luminance(rgb) {
  const [red, green, blue] = rgb.match(/\d+/g).slice(0, 3).map(value => {
    const channel = Number(value) / 255;
    return channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
}
function contrast(first, second) {
  const shades = [luminance(first), luminance(second)];
  return (Math.max(...shades) + 0.05) / (Math.min(...shades) + 0.05);
}
async function evaluate(expression) {
  const data = await send("Runtime.evaluate", { expression, returnByValue: true });
  assert.equal(data.exceptionDetails, undefined, expression);
  return data.result.value;
}
async function navigate(path) {
  const loaded = event("Page.domContentEventFired");
  await send("Page.navigate", { url: base + path });
  await loaded;
  await evaluate("document.fonts.ready");
}

try {
  await send("Page.enable");
  await send("Network.enable");
  await send("Network.setBlockedURLs", { urls: ["https://*", "http://localhost:*/*"] });
  for (const [scheme, width] of [["light", 1280], ["dark", 1280], ["light", 390], ["dark", 390], ["dark", 320]]) {
    await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: scheme },
                                                           { name: "prefers-reduced-motion", value: "reduce" }] });
    await send("Emulation.setDeviceMetricsOverride", { width, height: width < 500 ? 844 : 900, deviceScaleFactor: 1, mobile: width < 500 });
    await send("Emulation.setTouchEmulationEnabled", { enabled: width < 500 });
    for (const path of ["/", "/packages?search=Makie", "/packages?search=Dataframse",
                        "/p/example", "/p/example?section=tests#pkgeval", "/p/dataframes#readme", "/p/arxiv#readme",
                        "/categories", "/coverage",
                        "/trending", "/trending?view=requests", "/u/julialang", "/c/mathematics",
                        "/packages?search=read+csv+missing+values", "/changes",
                        "/compare?left=example&right=csv", "/evidence?search=sparse",
                        "/releases/7876af07-990d-54b4-ab0e-23690620f79a/23338594-aafe-5451-b93e-139f81909106/0.5.5"]) {
      await navigate(path);
      const state = await evaluate(`({
        scheme: getComputedStyle(document.documentElement).colorScheme,
        panel: getComputedStyle(document.body).backgroundColor,
        text: getComputedStyle(document.body).color,
        width: document.documentElement.scrollWidth,
        viewport: document.documentElement.clientWidth,
        main: Boolean(document.querySelector("main")),
        motion: matchMedia("(prefers-reduced-motion: reduce)").matches,
        error: document.body.innerText.includes("Action Controller: Exception")
      })`);
      assert.equal(state.scheme, scheme, path);
      assert.equal(state.panel, scheme === "dark" ? "rgb(22, 29, 46)" : "rgb(255, 255, 255)", path);
      assert.ok(state.width <= state.viewport, `${path}: ${JSON.stringify(state)}`);
      assert.ok(state.main && state.motion && !state.error, path);
      const textContrast = contrast(state.panel, state.text);
      assert.ok(textContrast >= 4.5, path);
      if (path === "/trending") {
        assert.ok(await evaluate('document.querySelector("[data-trend-window]").innerText.includes("14-day")'));
        assert.equal(await evaluate('document.querySelector(".ranking-tabs .cs-active").textContent'), "Trending");
      }
      if (path === "/p/example?section=tests#pkgeval") {
        assert.ok(await evaluate('document.querySelector("#pkgeval").parentElement.innerText.includes("development commit")'));
      }
      if (path === "/p/example") {
        assert.ok(await evaluate('document.querySelector("[data-package-facts]").innerText.includes("Pkg server requests")'));
        assert.ok(await evaluate(`Boolean(document.querySelector('header a[href="/u/julialang"]'))`));
      }
      if (path === "/p/arxiv#readme") {
        assert.ok(await evaluate(`Boolean(document.querySelector('#readme + p a[href^="https://storage.julialang.net/package/"]'))`));
      }
      if (path === "/packages?search=read+csv+missing+values") {
        assert.ok(await evaluate('document.querySelector("[data-match-evidence]").innerText.includes("missingstring")'));
      }
      if (path === "/" || path === "/packages?search=Dataframse") {
        const borders = await evaluate(`(() => {
          const panel = getComputedStyle(document.querySelector("[data-package-list-panel]"));
          const row = getComputedStyle(document.querySelector("#packages_table li"));
          const sort = document.querySelector("select#sort");
          return {
            panelWidth: panel.borderLeftWidth,
            panelColor: panel.borderLeftColor,
            rowWidth: row.borderTopWidth,
            rowColor: row.borderTopColor,
            background: panel.backgroundColor,
            sort: sort ? sort.selectedOptions[0].text : document.querySelector(".ranking-tabs .cs-active").textContent
          };
        })()`);
        assert.equal(borders.panelWidth, "1px", path);
        assert.equal(borders.rowWidth, "1px", path);
        assert.ok(contrast(borders.panelColor, borders.background) >= 3, path);
        assert.ok(contrast(borders.rowColor, borders.background) >= 3, path);
        assert.equal(borders.sort, path === "/" ? "Most requested" : "Relevance");
      }
      const capture = { "/": "home", "/trending": "trending", "/u/julialang": "owner", "/p/example": "package",
        "/c/mathematics": "category", "/p/example?section=tests#pkgeval": "detail", "/p/arxiv#readme": "release-readme",
        "/coverage": "coverage", "/changes": "changes",
        "/packages?search=read+csv+missing+values": "search" }[path];
      if (screenshots && capture && width > 320) {
        if (path === "/u/julialang") await evaluate('document.querySelector("[data-catalog-filters]").parentElement.open = true');
        const { data } = await send("Page.captureScreenshot", { format: "png" });
        await writeFile(join(screenshots, `${scheme}-${width}-${capture}.png`), Buffer.from(data, "base64"));
      }
      console.log(JSON.stringify({ path, viewport: width, ...state, contrast: Math.round(textContrast * 10) / 10 }));
    }
  }

  await navigate("/");
  const point = await evaluate(`(() => {
    const bounds = document.querySelector("[data-package-jump]").getBoundingClientRect();
    return { x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2 };
  })()`);
  await send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [point] });
  await send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  assert.equal(await evaluate('document.activeElement.id'), "package-jump-query");
  await send("Input.insertText", { text: "Examp" });
  let actual = false;
  for (let step = 0; step < 20; step++) {
    actual = await evaluate(`Boolean(document.querySelector('#package-jump-results a[href="/p/example"]'))`);
    if (actual) break;
    await new Promise(resolve => setTimeout(resolve, 150));
  }
  assert.ok(actual, "Package jump returns the official Example permalink");
  await send("Input.dispatchKeyEvent", { type: "keyDown", key: "Escape", code: "Escape", windowsVirtualKeyCode: 27 });
  await send("Input.dispatchKeyEvent", { type: "keyUp", key: "Escape", code: "Escape", windowsVirtualKeyCode: 27 });
  assert.ok(await evaluate('!document.querySelector("#package-jump").open'));
  await navigate("/p/example#install");
  assert.ok(await evaluate('window.find("Pkg.add")'));

  await send("Emulation.setScriptExecutionDisabled", { value: true });
  await send("Emulation.setEmulatedMedia", { features: [{ name: "forced-colors", value: "active" }] });
  await navigate("/");
  assert.equal(await evaluate('document.querySelector("#landing-search").form.getAttribute("action")'), "/packages");
  await navigate("/packages?search=Dataframse");
  assert.equal(await evaluate('document.querySelector("#packages_table a").getAttribute("href")'), "/p/dataframes");
  await navigate("/u/julialang?s=Example&registered=true&depth=shallow&since=01-2012&sort=name&order=asc");
  const filter = await evaluate(`(() => {
    const form = document.querySelector("[data-catalog-filters]");
    return { action: form.getAttribute("action"), opened: form.parentElement.open,
      fields: Object.fromEntries(new FormData(form)), result: document.querySelector("#packages_table a").getAttribute("href") };
  })()`);
  assert.equal(filter.action, "/u/julialang");
  assert.ok(filter.opened);
  assert.equal(filter.fields.registration, "registered");
  assert.equal(filter.fields.depth, "shallow");
  assert.equal(filter.fields.s, "Example");
  assert.equal(filter.fields.since, "01-2012");
  assert.equal(filter.result, "/p/example");
  assert.ok(await evaluate(`Boolean(document.querySelector('noscript nav a[href="/trending"]')) ||
    document.querySelector("noscript").textContent.includes('/trending')`));
  await navigate("/p/example#install");
  assert.ok(await evaluate('document.querySelector("#install-command").innerText.includes("Pkg.add")'));
  assert.ok(await evaluate('matchMedia("(forced-colors: active)").matches'));
  console.log("Forced colors and no-JavaScript search and install passed.");
} finally {
  socket.close();
}
