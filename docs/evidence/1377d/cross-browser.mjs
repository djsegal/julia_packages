import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { join } from "node:path";

const root = process.env.JULIAPACKAGES_DATA;
const tool = join(root, "toolchains/browser-qa");
process.env.PLAYWRIGHT_BROWSERS_PATH = join(tool, "engines");
const { firefox, webkit } = createRequire(join(tool, "package.json"))("playwright");
const routes = {
  "/trending": "[data-trend-window]",
  "/p/example": "[data-package-facts]",
  "/p/example?section=tests#pkgeval": "#pkgeval",
  "/p/arxiv#readme": '#readme + p a[href^="https://storage.julialang.net/package/"]',
  "/packages?search=read+csv+missing+values": "[data-match-evidence]",
  "/u/julialang?registered=true": "[data-catalog-filters]",
  "/c/mathematics": "#packages_table",
  "/changes": "ol",
  "/coverage": '[aria-label="Upstream PkgEval coverage"]',
};
for (const engine of [firefox, webkit]) {
  const browser = await engine.launch();
  try {
    for (const [width, scheme] of [[1280, "light"], [1280, "dark"], [390, "light"], [390, "dark"], [320, "dark"]]) {
      const context = await browser.newContext({ viewport: { width, height: 900 }, colorScheme: scheme });
      await context.route("https://**/*", route => route.abort());
      const page = await context.newPage();
      for (const [path, selector] of Object.entries(routes)) {
        const response = await page.goto("http://127.0.0.1:3777" + path);
        assert.equal(response.status(), 200, path);
        assert.ok(await page.locator(selector).first().isVisible(), path);
        const layout = await page.evaluate(() => [document.documentElement.scrollWidth,
          document.documentElement.clientWidth, getComputedStyle(document.documentElement).colorScheme]);
        assert.ok(layout[0] <= layout[1], `${path} ${layout}`);
        assert.equal(layout[2], scheme, path);
        if (path === "/p/example") {
          const logo = page.getByRole("img", { name: "Julia Packages", exact: true });
          assert.ok(await logo.isVisible());
          const source = await logo.evaluate(async image => {
            await image.decode();
            return new URL(image.currentSrc).pathname;
          });
          assert.equal(source, scheme === "dark" ? "/julia-dark.svg" : "/julia.svg", engine.name());
        }
        console.log(JSON.stringify({ engine: engine.name(), version: browser.version(), path, width, scheme }));
      }
      await context.close();
    }
  } finally {
    await browser.close();
  }
}
