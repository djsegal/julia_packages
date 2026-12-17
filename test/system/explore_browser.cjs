const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { mkdirSync } = require("node:fs");
const path = require("node:path");

const qa = process.env.BROWSER_QA || `${process.env.JULIAPACKAGES_DATA || "data"}/toolchains/browser-qa`;
process.env.PLAYWRIGHT_BROWSERS_PATH ||= path.join(qa, "engines");
const playwright = require(path.join(qa, "node_modules/playwright"));
const origin = process.env.EXPLORE_ORIGIN || "http://127.0.0.1:3840";
const screenshots = process.env.EXPLORE_SCREENSHOTS;

async function waitForLoad() {
  if (process.platform !== "darwin") return;

  while (true) {
    const uptime = execFileSync("uptime", { encoding: "utf8" }).trim();
    const load = Number(uptime.split("load averages:")[1].trim().split(/\s+/)[0]);
    if (load < 35) return;

    console.log(uptime);
    await new Promise(resolve => setTimeout(resolve, 30_000));
  }
}

async function audit(engine, width, colorScheme) {
  await waitForLoad();
  const browser = await playwright[engine].launch();
  try {
    const page = await browser.newPage({ viewport: { width, height: 900 }, colorScheme });
    page.setDefaultNavigationTimeout(120_000);
    await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort());
    const errors = [];
    page.on("pageerror", error => errors.push(error.message));
    const checkLayout = async route => {
      await page.waitForFunction(() => getComputedStyle(document.documentElement).colorScheme !== "normal");
      assert.equal(await page.evaluate(() => getComputedStyle(document.documentElement).colorScheme), colorScheme, route);
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width, route);
      assert.ok(await page.evaluate(() => getComputedStyle(document.body).backgroundColor !== "rgba(0, 0, 0, 0)"), route);
    };
    const capture = async (name, focus) => {
      if (!screenshots || engine !== "chromium") return;

      if (focus) await focus.scrollIntoViewIfNeeded();
      await page.screenshot({
        path: path.join(screenshots, `${name}-${width}-${colorScheme}.png`),
        fullPage: !focus,
        animations: "disabled"
      });
    };
    const visit = async (route, name) => {
      await waitForLoad();
      const response = await page.goto(origin + route);
      assert.equal(response.status(), 200, route);
      await checkLayout(route);
      if (name) await capture(name);
    };
    await visit("/explore", "explore");
    assert.equal(await page.getByRole("heading", { level: 1 }).textContent(), "Explore Julia packages");
    const topic = await page.locator('a[href^="/explore/topics/"]').first().getAttribute("href");
    await visit(topic, "topic");
    assert.ok(await page.getByRole("heading", { name: "Start here" }).isVisible());
    assert.ok(await page.getByRole("heading", { name: "How do I…" }).isVisible());
    assert.ok(await page.locator('section[aria-labelledby="topic-examples"] a[href*="#L"]').count(), "pinned learning example");
    await visit("/explore/ecosystems", "ecosystems");
    await page.getByRole("searchbox", { name: "Repository owner" }).fill("sciml");
    await page.getByRole("button", { name: "Search", exact: true }).click();
    await page.waitForURL(/\/explore\/ecosystems\?owner=sciml/);
    const ecosystem = await page.locator('a[href="/explore/ecosystems/github.com/sciml"]').getAttribute("href");
    await visit(ecosystem, "ecosystem");
    assert.ok(await page.getByRole("heading", { name: "Shared dependencies" }).isVisible());
    await visit("/p/graphs");
    const related = page.getByRole("heading", { name: "Related packages", level: 2, exact: true });
    assert.ok(await related.isVisible());
    await capture("package-related", related);
    await waitForLoad();
    await page.getByRole("link", { name: "Explore Julia packages" }).click();
    await page.waitForURL(origin + "/explore");
    await page.getByRole("heading", { level: 1, name: "Explore Julia packages" }).waitFor();
    await page.getByRole("link", { name: "What's new" }).click();
    await page.waitForURL(origin + "/explore/weekly");
    await page.getByRole("heading", { level: 1, name: "What's new in Julia packages" }).waitFor();
    await checkLayout("/explore/weekly");
    await capture("weekly");
    const atom = await page.getByRole("link", { name: "Atom feed" }).getAttribute("href");
    const feed = await page.request.get(origin + atom);
    assert.equal(feed.status(), 200);
    assert.match(feed.headers()["content-type"], /application\/atom\+xml/);
    assert.deepEqual(errors, []);
    console.log(JSON.stringify({ engine, width, colorScheme, topic, ecosystem, atom, status: "passed" }));
  } finally {
    await browser.close();
  }
}

(async () => {
  if (screenshots) mkdirSync(screenshots, { recursive: true });
  for (const engine of ["chromium", "firefox", "webkit"]) {
    for (const width of [390, 1440]) {
      for (const colorScheme of ["light", "dark"]) await audit(engine, width, colorScheme);
    }
  }
})().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
