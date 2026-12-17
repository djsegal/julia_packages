const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const path = require("node:path");

const qa = process.env.BROWSER_QA || `${process.env.JULIAPACKAGES_DATA || "data"}/toolchains/browser-qa`;
process.env.PLAYWRIGHT_BROWSERS_PATH ||= path.join(qa, "engines");
const playwright = require(path.join(qa, "node_modules/playwright"));
const origin = new URL(process.env.CATALOG_ORIGIN || "http://127.0.0.1:3778");
const juliaRoot = process.env.JULIAPACKAGES_JULIA_ROOT || path.resolve(__dirname, "../../../JuliaPackages.jl");
const taxonomy = readFileSync(path.join(juliaRoot, "data", "taxonomy.toml"), "utf8");
const subjectTable = taxonomy.split(/^\s*\[subjects\]\s*$/m)[1]?.split(/^\s*\[/m)[0] || "";
const topicLists = subjectTable.split(/\r?\n/)
  .filter(line => line.trim() && !line.trimStart().startsWith("#"))
  .map(line => JSON.parse(line.match(/^\s*"(?:[^"\\]|\\.)*"\s*=\s*(\[.*\])\s*(?:#.*)?$/)[1]));
assert.ok(topicLists.length, "Expected entries in the taxonomy's [subjects] table");

async function run() {
  const { subjects, topics } = await fetch(new URL("/api/v1/topics", origin)).then(response => response.json());
  assert.equal(subjects.length, topicLists.length);
  assert.equal(topics.length, topicLists.flat().length);
  const mathematics = subjects.find(subject => subject.slug === "mathematics");
  const topic = topics.find(row => row.subject_slug === mathematics.slug && row.package_count > 0);
  for (const engine of ["chromium", "firefox", "webkit"]) {
    const browser = await playwright[engine].launch();
    try {
      for (const width of [1440, 390]) {
        const page = await browser.newPage({ viewport: { width, height: 900 }, hasTouch: width < 600 });
        await page.route("**/*", route => new URL(route.request().url()).origin === origin.origin ? route.continue() : route.abort());
        await page.goto(new URL("/packages", origin).href, { waitUntil: "domcontentloaded" });
        const mobile = width < 600;
        if (mobile) await page.getByRole("link", { name: "Open navigation" }).click();
        const sidebar = page.locator(mobile ? ".cs-sidebar-nav__mobile" : ".cs-sidebar-nav__desktop");
        assert.equal(await sidebar.locator("[data-taxonomy-subject]").count(), topicLists.length);
        const subject = sidebar.locator('[data-taxonomy-subject="mathematics"]');
        const summary = subject.locator(":scope > summary");
        assert.match(await summary.textContent(), new RegExp(mathematics.package_count.toLocaleString("en-US")));
        const link = subject.locator(`a[href="${topic.url}"]`);
        assert.equal(await link.isVisible(), false);
        await summary.press("Enter");
        await link.waitFor({ state: "visible" });
        await link.click();
        await page.waitForURL(new URL(topic.url, origin).href);
        const count = topic.package_count.toLocaleString("en-US");
        await page.getByText(`${count} labeled package${topic.package_count === 1 ? "" : "s"}`, { exact: true }).waitFor({ state: "visible" });
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
        await page.close();
        console.log(`${engine} ${width}px taxonomy navigation passed`);
      }
    } finally {
      await browser.close();
    }
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
