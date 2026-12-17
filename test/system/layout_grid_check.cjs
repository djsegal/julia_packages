const assert = require("node:assert/strict");
const path = require("node:path");
const fs = require("node:fs/promises");

const qa = process.env.BROWSER_QA || `${process.env.JULIAPACKAGES_DATA || "data"}/toolchains/browser-qa`;
process.env.PLAYWRIGHT_BROWSERS_PATH ||= path.join(qa, "engines");
const { chromium } = require(path.join(qa, "node_modules/playwright"));
const origin = new URL(process.env.CATALOG_ORIGIN || "http://127.0.0.1:3778");
const timeout = Number(process.env.BROWSER_TIMEOUT || 90_000);
const routes = {
  home: "/",
  packages: "/packages",
  package: "/p/example",
  category: "/c/mathematics",
  topics: "/categories",
  compare: "/compare?left=example&right=csv",
  coverage: "/coverage",
};

async function checkGrid(page) {
  return page.locator("main [data-layout-grid], main[data-layout-grid]").evaluate(grid => {
    const positions = [];
    // A card grid, table, or list contributes its first visible text once.
    for (const section of grid.children) {
      if (section.id === "div_next_link" || section.tagName === "FOOTER") continue;
      const walker = document.createTreeWalker(section, NodeFilter.SHOW_TEXT);
      while (walker.nextNode()) {
        const node = walker.currentNode;
        const text = node.textContent.trim();
        const parent = node.parentElement;
        if (!text || parent.closest("script, style")) continue;
        if (!parent.checkVisibility({ visibilityProperty: true })) continue;
        if (parent.closest(".sr-only") && getComputedStyle(parent.closest(".sr-only")).clip !== "auto") continue;
        const range = document.createRange();
        const start = node.textContent.indexOf(text);
        range.setStart(node, start);
        range.setEnd(node, start + text.length);
        const firstLine = [...range.getClientRects()].find(rect => rect.width && rect.height);
        if (!firstLine) continue;
        positions.push({ text: text.slice(0, 60), x: firstLine.left });
        break;
      }
    }
    return positions;
  });
}

async function run() {
  const phase = process.env.LAYOUT_CAPTURE;
  assert.ok(!phase || ["before", "after"].includes(phase), "invalid capture phase");
  const directory = phase && path.resolve(__dirname, "../../docs/evidence/design1393c", phase);
  if (directory) await fs.mkdir(directory, { recursive: true });

  const browser = await chromium.launch({ timeout, channel: process.env.BROWSER_CHANNEL });
  const failures = [];
  try {
    for (const width of [1440, 390]) {
      for (const colorScheme of ["light", "dark"]) {
        const context = await browser.newContext({
          viewport: { width, height: width === 390 ? 844 : 960 },
          colorScheme, reducedMotion: "reduce", isMobile: width === 390, hasTouch: width === 390,
        });
        try {
          await context.route("**/*", route => new URL(route.request().url()).origin === origin.origin
            ? route.continue() : route.abort());
          const page = await context.newPage();
          page.setDefaultTimeout(timeout);
          for (const [name, route] of Object.entries(routes)) {
            const profile = `${name}-${width}-${colorScheme}`;
            try {
              const response = await page.goto(new URL(route, origin).href, { timeout, waitUntil: "commit" });
              assert.equal(response.status(), 200);
              await page.waitForFunction(() => getComputedStyle(document.documentElement).colorScheme !== "normal");
              const state = await page.evaluate(() => ({
                width: document.documentElement.scrollWidth,
                outerScroll: document.querySelector(".cs-index-shell")
                  ? document.documentElement.scrollHeight - window.innerHeight : 0,
                scheme: getComputedStyle(document.documentElement).colorScheme,
              }));
              assert.equal(state.outerScroll, 0, "Catalog navigation must stay inside the viewport");
              assert.equal(state.width, width, "page overflows viewport");
              assert.equal(state.scheme, colorScheme);
              if (directory) await page.screenshot({ path: path.join(directory, profile + ".png"), animations: "disabled" });
              if (phase === "before") {
                console.log(profile);
                continue;
              }
              const positions = await checkGrid(page);
              assert.ok(positions.length >= 2, "expected multiple measurable sections");
              const edges = positions.map(({ x }) => x);
              const spread = Math.max(...edges) - Math.min(...edges);
              assert.ok(spread <= 1, `${spread}px spread: ${JSON.stringify(positions)}`);
              console.log(`${profile}: ${positions.length} sections, ${spread}px spread`);
            } catch (error) {
              failures.push(`${profile}: ${error.message}`);
              console.error(failures.at(-1));
            }
          }
        } finally {
          await context.close();
        }
      }
    }
  } finally {
    await browser.close();
  }
  assert.equal(failures.length, 0, failures.join("\n"));
  console.log(`Passed ${Object.keys(routes).length * 4} profiles`);
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
