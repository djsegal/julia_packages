import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { join } from "node:path";

const root = process.env.JULIAPACKAGES_DATA;
const tool = join(root, "toolchains/browser-qa");
process.env.PLAYWRIGHT_BROWSERS_PATH = join(tool, "engines");
const { chromium, firefox, webkit } = createRequire(join(tool, "package.json"))("playwright");
const release = "/releases/ee78f7c6-11fb-53f2-987a-cfe4a2b5a57a/23338594-aafe-5451-b93e-139f81909106/0.24.17";
const routes = {
  "/trending": "[data-trend-window]",
  "/trending?view=requests": 'a[aria-current="page"][href*="view=requests"]',
  "/packages?search=Makie.Observable": "[data-match-evidence]",
  "/p/makie?section=tests": '[aria-label="Upstream commit checks"]',
  [release]: '[aria-label="Files in the verified release archive"]',
  "/compare?left=ordinarydiffeq&right=sundials&task=ODE+solvers+with+events": 'a[href^="/evidence/"]',
  "/p/ahocorasick": "main h1",
  "/p/amvw": "main h1",
  "/p/abaqusreader": "main h1",
  "/p/arrow": "main h1",
  "/p/tables#dependencies": "#dependencies",
  "/coverage": '[aria-label="Registered release evidence coverage"]',
};
for (const engine of [chromium, firefox, webkit]) {
  const browser = engine === chromium
    ? await chromium.launch({executablePath: process.env.JULIAPACKAGES_CHROME})
    : await engine.launch();
  try {
    for (const [width, scheme] of [[1280, "light"], [1280, "dark"], [390, "light"], [390, "dark"], [320, "light"], [320, "dark"]]) {
      const context = await browser.newContext({ viewport: { width, height: 900 }, colorScheme: scheme });
      await context.route("https://**/*", route => route.abort());
      await context.addInitScript(() => {
        Object.defineProperty(navigator, "clipboard", {
          value: { writeText: async text => { window.copiedInstallCommand = text; } },
        });
      });
      const page = await context.newPage();
      for (const [index, [path, selector]] of Object.entries(routes).entries()) {
        const response = await page.goto("http://127.0.0.1:3777" + path);
        assert.equal(response.status(), 200, path);
        assert.ok(await page.locator(selector).first().isVisible(), path);
        if (path === "/p/ahocorasick") assert.ok(page.url().includes("/p/ahocorasick-"));
        if (path === "/p/amvw") assert.ok(page.url().endsWith("/p/fastpolynomialroots"));
        if (path === "/p/abaqusreader") assert.ok(page.url().includes("/p/abaqusreader-"));
        if (path === "/p/arrow") assert.ok(page.url().endsWith("/p/arrow"));
        if (path === "/p/amvw") {
          const mark = page.locator("picture img[alt='Julia Packages']").first();
          assert.ok(await mark.evaluate((image, theme) =>
            image.currentSrc.endsWith(theme === "dark" ? "/julia-dark.svg" : "/julia.svg"), scheme));
          const command = page.locator("#install-command");
          assert.ok(await command.evaluate(node => {
            const block = node.closest("pre");
            return block.scrollWidth <= block.clientWidth;
          }));
          await page.locator("[data-copy-command='install-command']").click();
          assert.equal(await page.evaluate(() => window.copiedInstallCommand), (await command.textContent()).trim());
        }
        if (path.startsWith("/p/tables")) {
          const summary = page.getByText("Downstream source references (2)", { exact: true });
          await summary.click();
          assert.ok(await page.getByText("Arrow 2.8.1", { exact: true }).isVisible());
          await page.screenshot({path: join(process.argv[2], `${engine.name()}-${width}-${scheme}-downstream.png`)});
        }
        if (path.includes("view=requests")) assert.equal(await page.locator("[data-trend-window]").count(), 0);
        const layout = await page.evaluate(() => [document.documentElement.scrollWidth,
          document.documentElement.clientWidth, getComputedStyle(document.documentElement).colorScheme]);
        assert.ok(layout[0] <= layout[1], `${path} ${layout}`);
        assert.equal(layout[2], scheme, path);
        if (path.startsWith("/compare")) {
          const columns = await page.locator("table[aria-label='Package comparison']").evaluate(table => {
            const headings = [...table.querySelectorAll("thead th a")].map(link => link.getBoundingClientRect());
            const viewport = document.documentElement.clientWidth;
            return headings.length === 2 && headings.every(box => box.width > 0 && box.left >= 0 && box.right <= viewport)
              && table.scrollWidth <= table.clientWidth;
          });
          assert.ok(columns, `${engine.name()} ${width}px: both package columns fit`);
        }
        if (path === release || path.startsWith("/compare")) {
          await page.screenshot({path: join(process.argv[2], `${engine.name()}-${width}-${scheme}-${index}.png`), fullPage: true});
        }
        console.log(JSON.stringify({ engine: engine.name(), version: browser.version(), path, width, scheme }));
      }
      await context.close();
    }
  } finally {
    await browser.close();
  }
}
