import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { join } from "node:path";

const tool = join(process.env.JULIAPACKAGES_DATA, "toolchains/browser-qa");
process.env.PLAYWRIGHT_BROWSERS_PATH = join(tool, "engines");
const { chromium, firefox, webkit } = createRequire(join(tool, "package.json"))("playwright");
const origin = "http://127.0.0.1:3777";
const out = process.argv[2];
await mkdir(out, { recursive: true });

for (const engine of [chromium, firefox, webkit]) {
  const browser = await engine.launch({ timeout: 45_000 });
  try {
    for (const [width, theme, javaScriptEnabled] of [
      [320, "dark", false], [390, "light", true], [1280, "dark", true], [1280, "light", true],
    ]) {
      const context = await browser.newContext({
        viewport: { width, height: 900 }, colorScheme: theme, javaScriptEnabled,
      });
      await context.route("https://**/*", route => route.abort());
      const page = await context.newPage();
      const layout = async () => {
        await page.locator("main h1").waitFor();
        assert.deepEqual(await page.evaluate(() => [
          getComputedStyle(document.documentElement).colorScheme,
          document.documentElement.scrollWidth <= document.documentElement.clientWidth,
        ]), [theme, true], page.url());
      };
      const screenshot = name => page.screenshot({ path: join(out, `${engine.name()}-${width}-${theme}-${name}.png`) });

      assert.equal((await page.goto(origin + "/compare")).status(), 200);
      await layout();
      await page.getByRole("link", { name: "Compare derivative-free optimization methods" }).click();
      await page.getByRole("navigation", { name: "Pairs in this guide" }).waitFor();
      await layout();
      const pairs = page.getByRole("navigation", { name: "Pairs in this guide" });
      assert.equal(await pairs.getByRole("link").count(), 3);
      await page.goto(page.url() + "&julia_version=1.10.8");
      await pairs.getByRole("link", { name: "Optim and BlackBoxOptim", exact: true }).waitFor();
      await pairs.getByRole("link", { name: "Optim and BlackBoxOptim", exact: true }).click();
      await page.getByRole("link", { name: /^0\.6\.13 · README\.md:/ }).waitFor();
      assert.equal(new URL(page.url()).searchParams.get("julia_version"), "1.10.8");
      await layout();
      assert.equal(await page.getByRole("link", { name: /^0\.6\.13 · README\.md:/ }).count(), 1);
      await screenshot("guide");

      await page.getByText("Compare a different pair", { exact: true }).click();
      const left = page.getByRole("textbox", { name: "Package 1" });
      const right = page.getByRole("textbox", { name: "Package 2" });
      assert.equal(await left.inputValue(), "Optim");
      assert.equal(await right.inputValue(), "BlackBoxOptim");
      await left.fill("Turing");
      await right.fill("OutMacro");
      await page.getByRole("textbox", { name: "Julia runtime version (optional)" }).fill("1.10.8");
      await page.getByRole("button", { name: "Compare", exact: true }).click();
      await page.getByText("Declares support for Julia 1.10.8", { exact: false }).waitFor();
      await page.getByText("No Julia declaration", { exact: false }).waitFor();
      await layout();
      await screenshot("runtime");

      assert.equal((await page.goto(origin + "/p/interpolations")).status(), 200);
      await layout();
      await page.getByText("MIT · package declaration · 0.16.3", { exact: true }).waitFor();
      await page.getByRole("link", { name: "LICENSE.md in verified 0.16.3 archive" }).waitFor();
      await screenshot("license");
      await context.close();
      console.log(JSON.stringify({ engine: engine.name(), width, theme, javaScriptEnabled, workflows: "pass" }));
    }
  } finally {
    await browser.close();
  }
}
