import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { join } from "node:path";

const root = process.env.JULIAPACKAGES_DATA;
const tool = join(root, "toolchains/browser-qa");
const out = process.argv[2];
await mkdir(out, { recursive: true });
process.env.PLAYWRIGHT_BROWSERS_PATH = join(tool, "engines");
const { chromium, webkit } = createRequire(join(tool, "package.json"))("playwright");
const host = "http://127.0.0.1:3777";

for (const engine of [chromium, webkit]) {
  const browser = await engine.launch(engine === chromium ? { executablePath: process.env.JULIAPACKAGES_CHROME } : {});
  try {
    for (const [width, theme] of [[320, "light"], [320, "dark"], [1280, "light"], [1280, "dark"]]) {
      const context = await browser.newContext({
        viewport: { width, height: 900 }, colorScheme: theme, hasTouch: width === 320,
      });
      await context.route("https://**/*", route => route.abort());
      const page = await context.newPage();
      const navigate = async path => {
        assert.equal((await page.goto(host + path)).status(), 200, path);
      };
      const save = async name => {
        const layout = await page.evaluate(() => [document.documentElement.scrollWidth,
          document.documentElement.clientWidth, getComputedStyle(document.documentElement).colorScheme]);
        assert.ok(layout[0] <= layout[1], `${name}: ${layout}`);
        assert.equal(layout[2], theme);
        await page.screenshot({ path: join(out, `${engine.name()}-${width}-${theme}-${name}.png`), fullPage: true });
      };

      await navigate("/p/tables#dependencies");
      const checkbox = page.getByRole("checkbox", { name: "Include transitive packages" }).first();
      assert.equal(await checkbox.getAttribute("type"), "checkbox");
      const transitive = checkbox.locator("xpath=ancestor::section").locator(".transitive-package").first();
      assert.equal(await transitive.isVisible(), false);
      if (width === 320) {
        await checkbox.locator("xpath=ancestor::label").tap();
      } else {
        await checkbox.focus();
        await page.keyboard.press("Space");
      }
      assert.equal(await checkbox.isChecked(), true);
      assert.equal(await transitive.isVisible(), true);
      await save("dependencies");

      await navigate("/c/numerical-linear-algebra?sort=name");
      await page.getByRole("link", { name: "Compare ways to solve a sparse linear system" }).click();
      const comparison = page.getByRole("table", { name: "Package comparison" });
      await comparison.waitFor();
      assert.equal(await comparison.getByRole("columnheader").count(), 3);
      assert.ok(await comparison.getByRole("link", { name: "Julia 1.13.5 manual" }).isVisible());
      assert.ok(await comparison.getByText("Solver interface with explicit sparse factorization selection").isVisible());
      await save("comparison");
      await page.getByRole("link", { name: "Numerical linear algebra" }).click();
      await page.waitForURL(/numerical-linear-algebra/);
      assert.equal(new URL(page.url()).searchParams.get("sort"), "name");

      const example = await (await page.request.get(host + "/api/v1/packages/7876af07-990d-54b4-ab0e-23690620f79a")).json();
      await navigate(example.url);
      await page.getByRole("link", { name: "Release 0.5.5 provenance" }).click();
      await page.getByRole("heading", { name: "Release provenance" }).waitFor();
      assert.ok(await page.getByRole("link", { name: "Verified package-server archive" }).isVisible());
      assert.ok(await page.getByText("Source archive SHA-256").isVisible());
      await save("release");

      const linear = await (await page.request.get(host + "/api/v1/packages/37e2e46d-f89d-539d-b4ee-838fcccc9c8e")).json();
      await navigate(linear.url);
      assert.ok(await page.getByText("Standard library · Julia 1.13.5", { exact: true }).isVisible());
      const command = await page.locator("#install-command").textContent();
      assert.ok(command.includes("@stdlib") && command.includes("using LinearAlgebra") && !command.includes("Pkg.add"));
      assert.ok(await page.getByRole("link", { name: "Official manual" }).isVisible());
      await save("stdlib");

      console.log(JSON.stringify({ engine: engine.name(), version: browser.version(), width, theme, paths: 4 }));
      await context.close();
    }
  } finally {
    await browser.close();
  }
}
