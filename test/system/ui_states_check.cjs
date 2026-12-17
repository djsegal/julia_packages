const assert = require("node:assert/strict");
const path = require("node:path");

const qa = process.env.BROWSER_QA || `${process.env.JULIAPACKAGES_DATA || "data"}/toolchains/browser-qa`;
process.env.PLAYWRIGHT_BROWSERS_PATH ||= path.join(qa, "engines");
const { chromium } = require(path.join(qa, "node_modules/playwright"));
const uiOrigin = new URL(process.env.UI_ORIGIN || "http://127.0.0.1:3799");
const catalogOrigin = new URL(process.env.CATALOG_ORIGIN || "http://127.0.0.1:3777");
const targets = "a, button, summary, [role=tab]";
const navigationTimeout = Number(process.env.BROWSER_TIMEOUT || 180000);
const referenceOnly = process.argv.includes("--reference-only");
const pages = { home: "/", packages: "/packages", package: "/p/example", topics: "/categories", releases: "/changes" };

async function audit(page, url, reference) {
  const response = await page.goto(url.href, { waitUntil: "domcontentloaded", timeout: navigationTimeout });
  assert.equal(response.status(), 200, url.href);
  if (reference) assert.equal(response.headers()["x-robots-tag"], "noindex");

  // Measure state endpoints. The catalog's reduced-motion rule still allows a
  // 0.01ms transition that Chromium samples as an intermediate color.
  await page.waitForLoadState("load");
  await page.addStyleTag({ content: "*, *::before, *::after { transition-property: none !important }" });
  await page.keyboard.press("Tab");

  const candidates = await page.evaluate(({ targets, reference }) => {
    const properties = [
      "color", "backgroundColor", "backgroundImage", "borderTopColor", "borderBottomColor",
      "boxShadow", "textDecorationLine", "textDecorationColor", "textDecorationThickness", "opacity", "transform", "translate", "scale",
      "fill", "stroke", "fontWeight",
    ];
    const elements = [...document.querySelectorAll(targets)];
    window.uiStateStyles = (index, hover = false) => {
      const element = elements[index];
      const snapshot = (node, pseudo) => {
        const styles = getComputedStyle(node, pseudo);
        if (pseudo && ["none", "normal"].includes(styles.content)) return null;
        return properties.map(property => styles[property]);
      };

      if (hover) {
        const nodes = [element, ...element.querySelectorAll("*")].filter(
          node => node.checkVisibility() && !node.classList.contains("sr-only")
        );
        return JSON.stringify(nodes.map(node => [snapshot(node), snapshot(node, "::before"), snapshot(node, "::after")]));
      }
      const styles = getComputedStyle(element);
      const outline = [styles.outlineStyle, styles.outlineWidth, styles.outlineColor, styles.outlineOffset];
      return { outline, shadow: styles.boxShadow };
    };

    window.uiStateTargets = elements;
    return elements.flatMap((element, index) => {
      if (!element.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) return [];

      const parts = [];
      for (let node = element; node && node !== document.body; node = node.parentElement) {
        if (node.id) {
          parts.unshift("#" + CSS.escape(node.id));
          break;
        }
        const siblings = node.parentElement?.children || [];
        parts.unshift(node.localName + ":nth-child(" + (Array.from(siblings).indexOf(node) + 1) + ")");
      }

      const issues = [];
      const disabled = element.matches(":disabled, [aria-disabled=true]");
      if (disabled) {
        element.focus();
        if (document.activeElement === element) issues.push("disabled element receives focus");
        return [{ index, selector: parts.join(" > "), issues, disabled }];
      }

      if (element.getAttribute("role") === "tab" &&
          !["true", "false"].includes(element.getAttribute("aria-selected"))) issues.push("missing aria-selected");
      if (element.matches(".cs-active, .cs-sidebar-tab.active, .cs-tab.active") &&
          !element.matches("[aria-current]:not([aria-current=false]), [aria-selected=true]")) {
        issues.push("active class without current or selected semantics");
      }

      const href = element instanceof HTMLAnchorElement && element.hasAttribute("href") ? new URL(element.href) : null;
      const nav = element.closest("nav, [role=tablist]");
      const matchesLocation = href && href.origin === location.origin && href.pathname === location.pathname &&
        href.search === location.search && !href.hash && element.getAttribute("href") !== "#";
      if (!reference && nav && matchesLocation && !element.matches("[aria-current]:not([aria-current=false]), [aria-selected=true]")) {
        issues.push("matched navigation destination without current semantics");
      }
      const group = element.closest("[data-ui-current-group]");
      if (group && href?.hash && !element.hasAttribute("aria-current") &&
          group.querySelector("a") === element) issues.push("missing aria-current on reference example");

      document.activeElement?.blur();
      const forcedFocus = element.dataset.preview === "focus";
      if (forcedFocus) delete element.dataset.preview;
      const rest = window.uiStateStyles(index);
      if (forcedFocus) element.dataset.preview = "focus";
      element.focus({ preventScroll: true });
      const focused = window.uiStateStyles(index);
      const outline = focused.outline[0] !== "none" && focused.outline[0] !== "auto" &&
        parseFloat(focused.outline[1]) >= 2 && !["transparent", "rgba(0, 0, 0, 0)"].includes(focused.outline[2]);
      const changed = outline && JSON.stringify(rest.outline) !== JSON.stringify(focused.outline);
      const shadowRing = focused.shadow !== "none" && focused.shadow !== rest.shadow;
      if (!element.matches(":focus-visible") || !(changed || shadowRing)) {
        issues.push("missing visible keyboard focus ring");
      }
      element.blur();
      return [{
        index, selector: parts.join(" > "), label: (element.getAttribute("aria-label") || element.textContent).trim().replace(/\s+/g, " ").slice(0, 70),
        issues, preview: element.dataset.preview,
      }];
    });
  }, { targets, reference });

  // Freeze gallery fixtures only for display. Measure the live controls without
  // those attributes, and compare the pinned hover samples with the actual state.
  const pinned = await page.evaluate(candidates => {
    const snapshots = {};
    for (const { index, preview } of candidates) {
      if (preview === "hover") snapshots[index] = window.uiStateStyles(index, true);
      if (preview) delete window.uiStateTargets[index].dataset.preview;
    }
    return snapshots;
  }, candidates);
  const cdp = await page.context().newCDPSession(page);
  try {
    await cdp.send("DOM.enable");
    await cdp.send("CSS.enable");
    const { root } = await cdp.send("DOM.getDocument");
    const { nodeIds } = await cdp.send("DOM.querySelectorAll", { nodeId: root.nodeId, selector: targets });
    for (const candidate of candidates) {
      if (candidate.disabled) continue;
      const { index } = candidate;
      const before = await page.evaluate(i => window.uiStateStyles(i, true), index);
      await cdp.send("CSS.forcePseudoState", { nodeId: nodeIds[index], forcedPseudoClasses: ["hover"] });
      const after = await page.evaluate(i => window.uiStateStyles(i, true), index);
      await cdp.send("CSS.forcePseudoState", { nodeId: nodeIds[index], forcedPseudoClasses: [] });
      if (before === after) candidate.issues.push("no computed hover change");
      if (pinned[index] && after !== pinned[index]) candidate.issues.push("pinned hover differs from actual hover");
    }
  } finally {
    await cdp.detach();
    await page.evaluate(candidates => {
      for (const { index, preview } of candidates) {
        if (preview) window.uiStateTargets[index].dataset.preview = preview;
      }
    }, candidates);
  }
  return {
    checked: candidates.filter(candidate => !candidate.disabled).length,
    disabled: candidates.filter(candidate => candidate.disabled).length,
    failures: candidates.filter(candidate => candidate.issues.length),
  };
}

async function checkReferenceBehavior(page) {
  await page.getByText("Actions", { exact: true }).click();
  assert.equal(await page.locator("details[open]").count(), 2);
  await page.getByText("Actions", { exact: true }).press("Space");
  assert.equal(await page.locator("details[open]").count(), 1);
  await page.getByRole("button", { name: "Review notice" }).click();
  const dialog = page.getByRole("alertdialog", { name: "Registry snapshot" });
  assert.equal(await dialog.isVisible(), true);
  assert.equal(await dialog.getByRole("button", { name: "Close" }).evaluate(el => el === document.activeElement), true);
  await page.keyboard.press("Escape");
  assert.equal(await dialog.isVisible(), false);
  assert.equal(await page.getByRole("button", { name: "Review notice" }).evaluate(el => el === document.activeElement), true);
  const copy = page.getByRole("button", { name: "Copy command" });
  await copy.click();
  await page.getByRole("button", { name: /^(Copied|Command selected)$/ }).waitFor();
  await page.locator("#registry-rest").selectOption("other");
  assert.equal(await page.locator("#registry-rest").inputValue(), "other");
  for (const group of await page.locator("[data-ui-current-group]").all()) {
    const current = group.locator('[aria-current="page"]');
    assert.equal(await current.count(), 1);
    const marked = await current.evaluate(node => {
      const styles = () => {
        const { backgroundColor, borderBottomColor, color } = getComputedStyle(node);
        return [backgroundColor, borderBottomColor, color, getComputedStyle(node, "::before").content].join("|");
      };
      const selected = styles();
      node.removeAttribute("aria-current");
      const plain = styles();
      node.setAttribute("aria-current", "page");
      return selected !== plain;
    });
    assert.equal(marked, true, "current destination has a computed visual marker");
  }
  assert.equal(await page.locator("#query-invalid").getAttribute("aria-invalid"), "true");
  assert.equal(await page.locator("#query-invalid-error").isVisible(), true);
  for (const kind of ["query", "registry"]) {
    const rest = page.locator(`#${kind}-rest`);
    const invalid = page.locator(`#${kind}-invalid`);
    const border = node => getComputedStyle(node).borderTopColor;
    assert.notEqual(await rest.evaluate(border), await invalid.evaluate(border), `${kind} invalid border`);
    assert.equal(await page.locator(`#${kind}-disabled`).isDisabled(), true);
    await rest.press("Tab");
    await rest.focus();
    assert.equal(await rest.evaluate(node => node.matches(":focus-visible") && parseFloat(getComputedStyle(node).outlineWidth) >= 2), true);
  }
}

function printResult(label, { checked, disabled, failures }) {
  console.log(`${label}: ${failures.length} of ${checked} failed (${disabled} disabled)`);
  for (const { selector, label: text, issues } of failures) {
    console.log(`  ${selector} ${JSON.stringify(text || "")} — ${issues.join(", ")}`);
  }
}

(async () => {
  const browser = await chromium.launch({ executablePath: process.env.BROWSER_EXECUTABLE });
  const report = {};
  try {
    for (const colorScheme of ["light", "dark"]) {
      const page = await browser.newPage({ viewport: { width: 1440, height: 1000 }, colorScheme, reducedMotion: "reduce" });
      try {
        report[`ui-${colorScheme}`] = await audit(page, new URL("/ui", uiOrigin), true);
        printResult(`ui-${colorScheme}`, report[`ui-${colorScheme}`]);
        await checkReferenceBehavior(page);
        await page.setViewportSize({ width: 390, height: 844 });
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), 390, "reference fits a narrow viewport");
      } finally {
        await page.close();
      }
    }

    if (!referenceOnly) {
      const page = await browser.newPage({ viewport: { width: 1440, height: 1000 }, colorScheme: "light", reducedMotion: "reduce" });
      for (const [label, pathname] of Object.entries(pages)) {
        report[label] = await audit(page, new URL(pathname, catalogOrigin), false);
        printResult(label, report[label]);
      }
    }
  } finally {
    await browser.close();
  }

  if (!referenceOnly) {
    const real = Object.keys(pages).map(label => report[label]);
    console.log(`Baseline: ${real.reduce((sum, page) => sum + page.failures.length, 0)} of ${real.reduce((sum, page) => sum + page.checked, 0)} elements failed.`);
  }
  assert.equal(report["ui-light"].failures.length + report["ui-dark"].failures.length, 0, "UI reference states");
})().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
