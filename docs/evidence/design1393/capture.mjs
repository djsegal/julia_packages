import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { join } from "node:path";

const tools = join(process.env.JULIAPACKAGES_DATA, "toolchains/browser-qa");
process.env.PLAYWRIGHT_BROWSERS_PATH = join(tools, "engines");
const { chromium } = createRequire(join(tools, "package.json"))("playwright");
const base = "http://127.0.0.1:3778";
const phase = process.argv[2];
assert.ok(["before", "review", "after"].includes(phase));
const output = new URL(`./${phase}/`, import.meta.url);
const routes = {
  home: "/",
  packages: "/packages",
  differentialequations: "/p/differentialequations",
  example: "/p/example",
  category: "/c/mathematics",
  search: "/packages?search=Makie",
  compare: "/compare?left=example&right=csv",
  coverage: "/coverage",
};
const selectedPage = process.argv[3];
if (selectedPage) assert.ok(Object.hasOwn(routes, selectedPage));
await mkdir(output, { recursive: true });
const browser = await chromium.launch();
try {
  for (const width of [1440, 390]) {
    for (const colorScheme of ["light", "dark"]) {
      const context = await browser.newContext({ viewport: { width, height: width === 390 ? 844 : 960 }, colorScheme, reducedMotion: "reduce", isMobile: width === 390, hasTouch: width === 390 });
      await context.route("**/*", route => route.request().url().startsWith(base) ? route.continue() : route.abort());
      const page = await context.newPage();
      for (const [name, path] of Object.entries(routes)) {
        if (selectedPage && name !== selectedPage) continue;
        if (phase === "review" && !["home", "packages", "differentialequations", "search"].includes(name)) continue;
        const response = await page.goto(base + path);
        assert.equal(response.status(), 200, path);
        await page.locator("main").waitFor();
        if (name === "search") {
          const input = page.locator('input[data-package-search]').filter({ visible: true }).first();
          await input.fill("Maki");
          await page.getByRole("option").first().waitFor();
        }
        const state = await page.evaluate(() => ({
          viewport: document.documentElement.clientWidth,
          page: document.documentElement.scrollWidth,
          scheme: getComputedStyle(document.documentElement).colorScheme,
        }));
        assert.equal(state.viewport, width, path);
        assert.equal(state.scheme, colorScheme, path);
        assert.ok(state.page <= width, `${path} overflows at ${width}: ${state.page}`);
        const filename = `${name}-${width}-${colorScheme}.png`;
        await page.screenshot({ path: `${output.pathname}${filename}`, animations: "disabled" });
        console.log(`${phase}/${filename}`);
      }
      await context.close();
    }
  }
} finally {
  await browser.close();
}
