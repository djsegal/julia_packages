import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { join } from "node:path";

const data = process.env.JULIAPACKAGES_DATA;
const tool = join(data, "toolchains/browser-qa");
const out = process.argv[2];
await mkdir(out, { recursive: true });
process.env.PLAYWRIGHT_BROWSERS_PATH = join(tool, "engines");
const { chromium, webkit } = createRequire(join(tool, "package.json"))("playwright");
const base = "http://127.0.0.1:3777";

for (const [engine, width, theme] of [[chromium, 1280, "light"], [chromium, 390, "dark"],
  [webkit, 320, "dark"], [webkit, 1280, "dark"], [webkit, 320, "light"]]) {
  const browser = await engine.launch(engine === chromium ? { channel: "chrome" } : {});
  try {
    const context = await browser.newContext({ viewport: { width, height: 900 }, colorScheme: theme, hasTouch: width < 500 });
    await context.route("https://**/*", route => route.abort());
    if (engine === chromium) await context.grantPermissions(["clipboard-read", "clipboard-write"], { origin: base });
    const page = await context.newPage();
    const visit = async path => assert.equal((await page.goto(base + path, { waitUntil: "domcontentloaded" })).status(), 200, path);
    const screenshot = async name => {
      const layout = await page.evaluate(() => [document.documentElement.scrollWidth,
        document.documentElement.clientWidth, getComputedStyle(document.documentElement).colorScheme]);
      assert.ok(layout[0] <= layout[1], `${name}: ${layout}`);
      assert.equal(layout[2], theme);
      await page.screenshot({ path: join(out, `${engine.name()}-${width}-${theme}-${name}.png`) });
    };

    await visit("/p/linearalgebra?from=history");
    assert.equal(new URL(page.url()).pathname, "/p/genericlinearalgebra");
    assert.equal(new URL(page.url()).searchParams.get("from"), "history");
    const official = await (await page.request.get(base + "/api/v1/packages/37e2e46d-f89d-539d-b4ee-838fcccc9c8e")).json();
    await visit(official.url);
    const code = page.locator("#install-command");
    assert.match(await code.innerText(), /@stdlib.*using LinearAlgebra/);
    if (engine === chromium) {
      await page.getByRole("button", { name: "Copy usage command" }).click();
      assert.equal(await page.evaluate(() => navigator.clipboard.readText()), await code.textContent());
    }
    await screenshot("stdlib");

    await visit("/p/tables#dependencies");
    const checkbox = page.getByRole("checkbox", { name: "Include transitive packages" }).first();
    const transitive = checkbox.locator("xpath=ancestor::section").locator(".transitive-package").first();
    assert.equal(await transitive.isVisible(), false);
    if (width < 500) await checkbox.locator("xpath=ancestor::label").tap();
    else {
      await checkbox.focus();
      await page.keyboard.press("Space");
    }
    assert.equal(await checkbox.isChecked(), true);
    assert.equal(await transitive.isVisible(), true);

    await visit("/compare?left=LinearAlgebra&right=%2Fp%2Flinearalgebra");
    const comparison = page.getByRole("table", { name: "Package comparison" });
    assert.equal(await comparison.getByRole("columnheader").count(), 3);
    assert.ok(await comparison.getByRole("link", { name: "LinearAlgebra", exact: true }).isVisible());
    assert.ok(await comparison.getByRole("link", { name: "GenericLinearAlgebra", exact: true }).isVisible());
    await screenshot("comparison");

    for (const [route, destination] of [
      ["/u/gitlab-com-nsajko", "https://gitlab.com/nsajko"],
      ["/u/codeberg-org-adamwysokinski", "https://codeberg.org/AdamWysokinski"],
      ["/u/julialang", "https://github.com/JuliaLang"],
      ["/u/unknown", null],
    ]) {
      await visit(route);
      const link = page.getByRole("link", { name: "Forge namespace" });
      if (destination) assert.equal((await link.getAttribute("href")).toLowerCase(), destination.toLowerCase());
      else assert.equal(await link.count(), 0);
    }
    await visit("/users");
    await screenshot("namespaces");
    console.log(JSON.stringify({ engine: engine.name(), width, theme, status: "passed" }));
  } finally { await browser.close(); }
}
