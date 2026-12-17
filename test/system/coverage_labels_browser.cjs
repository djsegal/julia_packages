// Label quality by batch on /coverage: rows match the JSON endpoint, light and dark mode,
// keyboard focus, no section overflow on a phone, and no 404 among the page's own links.
const assert = require("node:assert/strict");
const path = require("node:path");

const qa = process.env.BROWSER_QA || `${process.env.JULIAPACKAGES_DATA || "data"}/toolchains/browser-qa`;
process.env.PLAYWRIGHT_BROWSERS_PATH ||= path.join(qa, "engines");
const playwright = require(path.join(qa, "node_modules/playwright"));
const origin = new URL(process.env.CATALOG_ORIGIN || "http://127.0.0.1:3778");
const fixed = value => (Math.round(value * 1000) / 1000).toFixed(3);
const luminance = color => {
  // Tailwind 4 colors compute as oklch(L C H); L is perceptual lightness in [0, 1] (or a percentage).
  if (color.startsWith("oklch")) return parseFloat(color.slice(6)) / (color.slice(6).trim().split(/\s/)[0].endsWith("%") ? 100 : 1);
  const [r, g, b] = color.match(/[\d.]+/g).slice(0, 3).map(Number);
  return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
};

// Consume status-only responses so pending bodies cannot keep Node alive.
async function statusOf(url) {
  const response = await fetch(url, { redirect: "manual" });
  await response.body?.cancel();
  return response.status;
}

async function run() {
  const labels = await fetch(new URL("/api/v1/coverage/labels", origin));
  assert.equal(labels.status, 200);
  const data = await labels.json();
  assert.equal(await statusOf(new URL("/api/v1/coverage", origin)), 200);
  const report = [];
  for (const engine of ["chromium", "firefox", "webkit"]) {
    const browser = await playwright[engine].launch();
    try {
      for (const colorScheme of ["light", "dark"]) {
        for (const width of [1440, 390]) {
          const page = await browser.newPage({ viewport: { width, height: 900 }, colorScheme, hasTouch: width < 600 });
          await page.route("**/*", route => new URL(route.request().url()).origin === origin.origin ? route.continue() : route.abort());
          const response = await page.goto(new URL("/coverage", origin).href, { waitUntil: "domcontentloaded" });
          assert.equal(response.status(), 200);
          const section = page.locator("section[aria-labelledby=label-batches]");
          await section.waitFor();
          assert.equal(await section.locator("tr[id^=label-batch-]").count(), data.batches.length);
          for (const batch of data.batches) {
            const row = section.locator(`#label-batch-${batch.id}`);
            const text = (await row.textContent()).replace(/\s+/g, " ");
            const check = batch.spot_check;
            if (check) {
              assert.ok(text.includes(fixed(check.precision)), `${batch.id} precision`);
              assert.ok(text.includes(check.precision_ci95.map(fixed).join("–")), `${batch.id} precision interval`);
              assert.ok(text.includes(fixed(check.recall)), `${batch.id} recall`);
            } else {
              assert.ok(text.includes("Not measured"), `${batch.id} state`);
            }
          }
          const heading = await section.locator("h2").evaluate(node => getComputedStyle(node).color);
          assert.equal(luminance(heading) > 0.5, colorScheme === "dark", `${engine} ${colorScheme} heading color ${heading}`);

          // The tables scroll inside their focusable regions; the section itself must not overflow.
          const overflow = await section.evaluate(node => node.scrollWidth - node.clientWidth);
          assert.ok(overflow <= 1, `${engine} ${width} section overflows by ${overflow}px`);

          if (width > 600) {
            const link = section.getByRole("link", { name: "Label quality JSON" });
            await page.keyboard.press("Tab");
            await link.focus();
            const ring = await link.evaluate(node => {
              const style = getComputedStyle(node);
              return { outline: style.outlineStyle, shadow: style.boxShadow };
            });
            assert.ok(ring.outline !== "none" || ring.shadow !== "none", `${engine} ${colorScheme} focus ${JSON.stringify(ring)}`);
          }
          report.push({ engine, colorScheme, width, overflow });
          await page.close();
        }
      }
    } finally {
      await browser.close();
    }
  }

  const page = await (await playwright.chromium.launch()).newPage();
  await page.route("**/*", route => new URL(route.request().url()).origin === origin.origin ? route.continue() : route.abort());
  await page.goto(new URL("/coverage", origin).href, { waitUntil: "domcontentloaded" });
  const hrefs = [...new Set(await page.$$eval("a[href]", links => links.map(link => link.href)))]
    .filter(href => new URL(href).origin === origin.origin);
  const statuses = {};
  for (const href of hrefs) {
    const status = await statusOf(href);
    statuses[status] = (statuses[status] || 0) + 1;
    assert.notEqual(status, 404, href);
  }
  await page.context().browser().close();
  console.log(JSON.stringify({ views: report, links: hrefs.length, statuses }));
}

run().catch(error => {
  console.error(error);
  process.exit(1);
});
