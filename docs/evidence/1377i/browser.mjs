import assert from "node:assert/strict";
import { readFile, mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { join } from "node:path";

const root = process.env.JULIAPACKAGES_DATA;
const tool = join(root, "toolchains/browser-qa");
const out = process.argv[2];
await mkdir(out, { recursive: true });
process.env.PLAYWRIGHT_BROWSERS_PATH = join(tool, "engines");
const { chromium, firefox, webkit } = createRequire(join(tool, "package.json"))("playwright");
const axe = await readFile(join(root, "toolchains/accessibility-qa/axe.min.js"), "utf8");
const base = "http://127.0.0.1:3777";
const baseline = ["/", "/packages?search=stiff+differential+equations", "/categories", "/users",
  "/p/example", "/p/tables", "/p/crc32c", "/coverage",
  "/compare?left=ordinarydiffeq&right=sundials&task=ODE+solvers+with+events"];

for (const engine of [chromium, firefox, webkit]) {
  if (process.env.BROWSER_ENGINE && process.env.BROWSER_ENGINE !== engine.name()) continue;
  const cdp = engine === chromium && process.env.CHROME_CDP_URL;
  const browser = cdp ? await chromium.connectOverCDP(cdp, { timeout: 15_000 }) :
    await engine.launch({ timeout: 45_000, ...(engine === chromium ? { channel: "chrome" } : {}) });
  try {
    for (const [width, theme] of [[320, "dark"], [390, "light"], [1280, "light"], [1280, "dark"]]) {
      const context = await browser.newContext({ viewport: { width, height: 900 }, colorScheme: theme });
      await context.route("https://**/*", route => route.abort());
      if (engine === chromium) await context.grantPermissions(["clipboard-read", "clipboard-write"], { origin: base });
      const page = await context.newPage();
      const visit = async path => {
        assert.equal((await page.goto(base + path, { waitUntil: "domcontentloaded" })).status(), 200, path);
        assert.deepEqual(await page.evaluate(() => [
          getComputedStyle(document.documentElement).colorScheme,
          document.documentElement.scrollWidth <= document.documentElement.clientWidth
        ]), [theme, true], path);
      };
      const screenshot = name => page.screenshot({ path: join(out, `${engine.name()}-${width}-${theme}-${name}.png`) });
      if (engine === chromium) for (const route of baseline) {
        await visit(route);
        await page.addScriptTag({ content: axe });
        const violations = await page.evaluate(async () => (await window.axe.run({
          runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "best-practice"] }
        })).violations.map(rule => rule.id));
        console.log(JSON.stringify({ engine: engine.name(), width, theme, route, violations }));
        assert.deepEqual(violations, [], route);
      }

      await visit("/users");
      const row = page.getByRole("link", { name: /JuliaBinaryWrappers.*verified/ }).first();
      await row.focus();
      assert.equal(await row.evaluate(el => el.matches(":focus-visible") && getComputedStyle(el).outlineStyle !== "none"), true);
      assert.equal(await row.evaluate(el => {
        const name = el.querySelector(".wrap-anywhere");
        const count = name.querySelector("span");
        return name.scrollWidth <= name.clientWidth && getComputedStyle(name).textOverflow !== "ellipsis" &&
          (innerWidth >= 640 || getComputedStyle(count).display === "block");
      }), true);
      await screenshot("namespaces");

      await visit("/p/crc32c");
      assert.equal(await page.locator("#stdlib-usage-command").textContent(), "using CRC32c");
      const usage = page.getByRole("button", { name: "Copy Julia usage" });
      await usage.focus();
      await page.keyboard.press("Enter");
      const pinned = page.getByText("Run with Julia 1.13.5", { exact: true });
      await pinned.focus();
      await page.keyboard.press("Enter");
      const command = page.locator("#install-command");
      assert.match(await command.innerText(), /@stdlib.*using CRC32c/);
      if (engine === chromium) {
        assert.equal(await page.evaluate(() => navigator.clipboard.readText()), "using CRC32c");
        await page.getByRole("button", { name: "Copy runtime-pinned command" }).click();
        assert.equal(await page.evaluate(() => navigator.clipboard.readText()), await command.textContent());
      }
      await screenshot("stdlib");

      for (const route of ["/p/forwarddiff", "/p/ncdatasets"]) {
        await visit(route);
        const code = page.locator(".markdown-body pre").first();
        await code.scrollIntoViewIfNeeded();
        assert.ok(await code.evaluate(el => el.getBoundingClientRect().right <= innerWidth));
        await screenshot(route.split("/").at(-1) + "-readme");
      }
      await visit("/compare?left=LinearAlgebra&right=%2Fp%2Flinearalgebra");
      const comparison = page.getByRole("table", { name: "Package comparison" });
      assert.equal(await comparison.getByRole("columnheader").count(), 3);
      assert.ok(await comparison.getByRole("link", { name: "LinearAlgebra", exact: true }).isVisible());
      assert.ok(await comparison.getByRole("link", { name: "GenericLinearAlgebra", exact: true }).isVisible());
      await screenshot("comparison");
      console.log(JSON.stringify({ engine: engine.name(), width, theme, workflows: "pass" }));
      await context.close();
    }
  } finally { await browser.close(); }
}
