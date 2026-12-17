const assert = require("node:assert/strict");
const path = require("node:path");

const qa = process.env.BROWSER_QA || `${process.env.JULIAPACKAGES_DATA || "data"}/toolchains/browser-qa`;
process.env.PLAYWRIGHT_BROWSERS_PATH ||= path.join(qa, "engines");
const playwright = require(path.join(qa, "node_modules/playwright"));
const origin = "http://127.0.0.1:3778";
const timeout = Number(process.env.BROWSER_TIMEOUT || 30_000);

async function visit(page, route) {
  const response = await page.goto(origin + route, { waitUntil: "domcontentloaded" });
  assert.equal(response.status(), 200, route);
}

async function preview(page, field, query) {
  await field.fill(query);
  await page.waitForFunction(id => document.getElementById(id).getAttribute("aria-expanded") === "true",
    await field.getAttribute("id"));
  const list = page.locator("#" + await field.getAttribute("aria-controls"));
  assert.ok(await list.isVisible());
  assert.equal(await list.getAttribute("role"), "listbox");
  assert.equal(await list.evaluate(element => getComputedStyle(element).backgroundColor),
    await field.evaluate(element => getComputedStyle(element).backgroundColor));
  const option = list.getByRole("option").first();
  assert.ok((await option.locator(".search-preview-name").textContent()).trim());
  assert.ok((await option.locator(".search-preview-description").textContent()).trim());
  assert.ok((await option.locator(".search-preview-category").textContent()).trim());
  assert.ok((await option.boundingBox()).height >= 44, "preview touch target");
  return option;
}

async function audit(browser, engine, width, colorScheme) {
  const context = await browser.newContext({ viewport: { width, height: 900 }, colorScheme, hasTouch: width < 600 });
  await context.route(/^https?:\/\/(?!127\.0\.0\.1:3778\/)/, route => route.abort());
  if (engine === "chromium") await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  const page = await context.newPage();
  page.setDefaultTimeout(timeout);
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  try {
    await visit(page, "/explore");
    const back = page.getByRole("navigation", { name: "Explore navigation" }).getByRole("link").first();
    await back.focus();
    for (const key of ["/", "Control+k", "Meta+k"]) {
      await page.keyboard.press(key);
      assert.equal(await page.evaluate(() => document.activeElement.id), "package-jump-query");
      await page.keyboard.press("Escape");
      await page.locator("#package-jump").waitFor({ state: "hidden" });
      assert.ok(await back.evaluate(link => document.activeElement === link));
    }
    await visit(page, "/");
    await page.waitForFunction(() => getComputedStyle(document.documentElement).colorScheme !== "normal");
    assert.equal(await page.evaluate(() => getComputedStyle(document.documentElement).colorScheme), colorScheme);
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
    assert.equal(await page.locator('input[data-package-search]:visible').count(), 1);
    const navbar = page.locator("#landing-search");
    await navbar.waitFor({ state: "visible" });
    assert.ok((await navbar.boundingBox()).height >= 44, "navbar touch target");
    await page.keyboard.press("/");
    assert.equal(await page.evaluate(() => document.activeElement.id), "landing-search");
    await page.keyboard.press("/");
    assert.equal(await navbar.inputValue(), "/");
    await page.getByRole("link", { name: "Search shortcut", exact: true }).focus();
    await page.keyboard.press("Control+k");
    assert.equal(await page.evaluate(() => document.activeElement.id), "landing-search");
    await page.getByRole("link", { name: "Search shortcut", exact: true }).focus();
    await page.keyboard.press("Meta+k");
    assert.equal(await page.evaluate(() => document.activeElement.id), "landing-search");

    const landing = page.locator("#landing-search");
    await preview(page, landing, "CSV");
    await landing.press("Escape");
    assert.equal(await landing.getAttribute("aria-expanded"), "false");

    await page.getByRole("link", { name: "Search shortcut", exact: true }).click();
    const jump = page.locator("#package-jump-query");
    await preview(page, jump, "CSV");
    await jump.press("Escape");
    assert.ok(await page.locator("#package-jump").isVisible());
    await jump.press("Escape");
    await page.locator("#package-jump").waitFor({ state: "hidden" });

    const sent = [];
    page.on("request", request => {
      const url = new URL(request.url());
      if (url.pathname === "/api/v1/search/preview") sent.push(url.searchParams.get("search"));
    });
    await page.evaluate(() => {
      const fetchPreview = window.fetch;
      window.fetch = (url, options) => {
        if (typeof url === "string" && new URL(url, location.href).searchParams.get("search") === "Stalled") {
          window.stalledPreview = options.signal;
          return new Promise((resolve, reject) => {
            options.signal.addEventListener("abort", () => reject(new DOMException("Aborted", "AbortError")));
          });
        }
        return fetchPreview(url, options);
      };
    });
    await navbar.evaluate(element => {
      for (const value of ["Dat", "Stalled"]) {
        element.value = value;
        element.dispatchEvent(new Event("input", { bubbles: true }));
      }
    });
    await page.waitForFunction(() => window.stalledPreview);
    const option = await preview(page, navbar, "CSV");
    assert.ok(!sent.includes("Dat"), "debounced intermediate input");
    assert.ok(await page.evaluate(() => window.stalledPreview.aborted), "superseded request was canceled");
    await navbar.press("ArrowDown");
    assert.equal(await navbar.getAttribute("aria-activedescendant"), await option.getAttribute("id"));
    assert.equal(await option.getAttribute("aria-selected"), "true");
    await navbar.press("ArrowUp");
    await navbar.press("ArrowDown");
    assert.equal(await navbar.getAttribute("aria-activedescendant"), await option.getAttribute("id"));
    await Promise.all([page.waitForURL("**/p/csv"), width < 600 ? option.tap() : navbar.press("Enter")]);
    await page.waitForFunction(() => /CSV/.test(document.title));
    const showNavbar = page.locator("#search");
    await preview(page, showNavbar, "DataFra");
    await showNavbar.press("Escape");
    for (const [label, command] of [["Copy REPL command", "] add CSV"], ["Copy Julia command", 'using Pkg; Pkg.add("CSV")']]) {
      const button = page.getByRole("button", { name: label });
      await button.waitFor({ state: "visible" });
      assert.ok((await button.boundingBox()).height >= 44, label);
      const id = await button.getAttribute("data-copy-command");
      assert.equal(await page.locator("#" + id).textContent(), command);
      await button.click();
      const confirmation = page.locator(`[data-copy-command="${id}"]`);
      await page.waitForFunction(id => /^(Copied|Command selected)$/.test(
        document.querySelector(`[data-copy-command="${id}"]`).textContent), id);
      if (engine === "chromium") {
        assert.equal(await page.evaluate(() => navigator.clipboard.readText()), command);
      } else if ((await confirmation.textContent()) === "Command selected") {
        assert.equal(await page.evaluate(() => getSelection().toString()), command);
      }
    }
    const header = page.locator("header").first();
    for (const label of [/manual|Docs/i, /^Source$/, /^Issues$/]) {
      const link = header.getByRole("link", { name: label }).first();
      assert.ok(await link.isVisible(), String(label));
      assert.ok((await link.boundingBox()).height >= 44, String(label));
    }

    await showNavbar.fill("plot");
    await Promise.all([page.waitForURL("**/packages?search=plot"), showNavbar.press("Enter")]);
    await page.waitForFunction(() => /Search results for plot/.test(document.title));
    assert.ok(await page.locator("#packages_table mark").count());
    assert.ok(await page.locator("[data-result-stats]").count());
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
    await Promise.all([page.waitForURL(url => url.searchParams.get("sort") === "downloads"),
      page.getByRole("combobox", { name: "Sort packages" }).selectOption("downloads")]);
    const filters = page.locator('button[aria-controls="package-filters"]');
    await filters.click();
    const filterField = page.getByLabel("Declared Julia version");
    await filterField.waitFor({ state: "visible" });
    assert.ok(await filterField.isVisible());
    const panel = await page.locator("form[data-catalog-filters]").boundingBox();
    assert.ok(panel.y + panel.height <= (await page.locator("#packages_table").boundingBox()).y);
    await filters.click();
    assert.equal(new URL(page.url()).searchParams.get("search"), "plot");
    const main = page.locator('[data-search-results="true"]');
    const rows = main.locator("#packages_table > li > a");
    const row = rows.nth(Math.min(9, await rows.count() - 1));
    await row.scrollIntoViewIfNeeded();
    const position = await main.evaluate(element => element.scrollTop);
    assert.ok(position > 0, "search results can scroll");
    const name = await rows.first().getAttribute("href");
    await Promise.all([page.waitForURL(new URL(await row.getAttribute("href"), origin).href), row.click()]);
    await page.goBack({ waitUntil: "domcontentloaded" });
    assert.equal(new URL(page.url()).searchParams.get("sort"), "downloads");
    assert.equal(await rows.first().getAttribute("href"), name);
    await page.waitForFunction(position =>
      document.querySelector('[data-search-results="true"]').scrollTop === position, position);

    await visit(page, "/packages?search=DataFrmaes");
    assert.ok(await page.getByText("Did you mean", { exact: false }).isVisible());
    await visit(page, "/packages?search=quuxxyz");
    assert.ok(await page.getByText("Nearest package names").isVisible());
    assert.ok(await page.getByText("Top categories").isVisible());
    assert.ok(await page.locator("link[rel=search]").count());
    assert.deepEqual(errors, []);
    console.log(`${engine} ${width}px ${colorScheme} PASS`);
  } finally {
    await context.close();
  }
}

async function main() {
  for (const engine of process.env.BROWSER_ENGINE ? [process.env.BROWSER_ENGINE] : ["chromium", "firefox", "webkit"]) {
    const browser = await playwright[engine].launch({ timeout, ...(engine === "chromium" ? { channel: "chrome" } : {}) });
    try {
      for (const width of [320, 1280]) {
        for (const theme of ["light", "dark"]) await audit(browser, engine, width, theme);
      }
      const context = await browser.newContext({ javaScriptEnabled: false });
      await context.route(/^https?:\/\/(?!127\.0\.0\.1:3778\/)/, route => route.abort());
      const page = await context.newPage();
      page.setDefaultTimeout(timeout);
      await visit(page, "/");
      const field = page.locator("#landing-search");
      await field.fill("Csv.jl");
      await Promise.all([page.waitForURL("**/packages?search=Csv.jl"), field.press("Enter")]);
      assert.equal(await page.locator("#packages_table > li:first-child > a").getAttribute("href"), "/p/csv");
      await context.close();
      console.log(`${engine} JavaScript disabled PASS`);
    } finally {
      await browser.close();
    }
  }
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
