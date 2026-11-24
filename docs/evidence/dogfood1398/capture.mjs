import { createRequire } from 'node:module';
import { readFile, writeFile } from 'node:fs/promises';
import { performance } from 'node:perf_hooks';

const toolchain = '${JULIAPACKAGES_DATA}/toolchains/browser-qa';
process.env.PLAYWRIGHT_BROWSERS_PATH = toolchain + '/engines';
const { chromium } = createRequire(toolchain + '/package.json')('playwright');
const output = new URL(process.argv[2] === 'handoffs' ? './follow-up/' : './packet/', import.meta.url);
const base = 'http://127.0.0.1:3777';
const routes = {
  home: '/', packages: '/packages', differentialequations: '/p/differentialequations',
  topic: '/c/physics', search: '/packages?search=Makie',
  compare: '/compare?left=forwarddiff&right=zygote', coverage: '/coverage',
};
process.env.PW_TEST_SCREENSHOT_NO_FONTS_READY = '1';
const browser = await chromium.launch(process.env.DOGFOOD_CHROME === '1' ? { channel: 'chrome' } : {});
const assets = new Map();
const metrics = {};
const tasks = {};
const selectedTask = process.argv[3];
const measurementsOnly = process.argv[2] === 'metrics';
const domLedger = measurementsOnly ? 'settled-dom.json' : 'dom.json';
const taskLedger = process.env.DOGFOOD_TASK_LEDGER ?? 'tasks.json';
const recovery = ['handoffs', 'metrics'].includes(process.argv[2]);
async function context(width, colorScheme) {
  const ctx = await browser.newContext({
    viewport: { width, height: width === 390 ? 844 : 960 },
    isMobile: width === 390, hasTouch: width === 390, colorScheme, reducedMotion: 'reduce',
  });
  await ctx.route('**/*', async route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin !== base || !['GET', 'HEAD'].includes(request.method())) return route.abort();
    const asset = url.pathname.startsWith('/assets/');
    if (!asset && !(recovery && request.isNavigationRequest())) return route.continue();
    async function read() {
      const response = await fetch(url.href, {redirect:'manual', signal:AbortSignal.timeout(30000)});
      return {
        status: response.status, headers: Object.fromEntries([...response.headers].filter(([key]) =>
          ['content-type', 'cache-control', 'location'].includes(key))),
        body: Buffer.from(await response.arrayBuffer()),
      };
    }
    if (asset && !assets.has(url.href)) assets.set(url.href, read());
    try { await route.fulfill(await (asset ? assets.get(url.href) : read())); }
    catch {
      assets.delete(url.href);
      await route.continue().catch(() => {});
    }
  });
  await ctx.grantPermissions(['clipboard-read', 'clipboard-write']);
  return ctx;
}
async function inspect(page) {
  return page.evaluate(() => {
    const visible = el => el.getClientRects().length && getComputedStyle(el).visibility === 'visible';
    const round = n => Math.round(n * 10) / 10;
    const sections = [...document.querySelectorAll('header, nav, aside, footer, main, main > *, main section, main article, main [role=region]')]
      .filter(el => visible(el) && el.getBoundingClientRect().height > 0);
    const sizes = new Map(), colors = new Map();
    const count = (map, key) => map.set(key, (map.get(key) || 0) + 1);
    for (const el of [...document.querySelectorAll('body *')].filter(visible)) {
      const css = getComputedStyle(el);
      if ([...el.childNodes].some(n => n.nodeType === 3 && n.textContent.trim()) || el.matches('input,select,textarea')) {
        count(sizes, css.fontSize);
        count(colors, 'text ' + css.color);
      }
      if (css.backgroundColor !== 'rgba(0, 0, 0, 0)') count(colors, 'background ' + css.backgroundColor);
      if (parseFloat(css.borderTopWidth)) count(colors, 'border ' + css.borderTopColor);
      if (css.fill !== 'none' && el.matches('svg,path')) count(colors, 'icon ' + css.fill);
    }
    const previousInParent = new Map();
    return {
      title: document.title, route: location.pathname + location.search,
      scheme: getComputedStyle(document.documentElement).colorScheme,
      viewport: document.documentElement.clientWidth, scrollWidth: document.documentElement.scrollWidth,
      sections: sections.map(el => {
        const rect = el.getBoundingClientRect();
        const preceding = previousInParent.get(el.parentElement);
        previousInParent.set(el.parentElement, rect);
        const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
        let textX = null;
        while (walker.nextNode()) {
          const node = walker.currentNode;
          if (!node.textContent.trim() || !visible(node.parentElement)) continue;
          const range = document.createRange();
          range.selectNodeContents(node);
          const textRect = range.getBoundingClientRect();
          if (!textRect.width) continue;
          textX = round(textRect.x);
          break;
        }
        return { element: el.tagName.toLowerCase(), id: el.id || undefined,
          label: (el.querySelector('h1,h2,h3')?.textContent || el.textContent).trim().replace(/\s+/g, ' ').slice(0, 85),
          x: round(rect.x), textX, y: round(rect.top + scrollY), height: round(rect.height),
          gapFromPreviousSiblingSection: preceding ? round(rect.top - preceding.bottom) : null };
      }),
      fontSizes: Object.fromEntries(sizes), colors: Object.fromEntries(colors),
    };
  });
}
async function save(page, name, fullPage = false) {
  await page.screenshot({ path: new URL(name + '.png', output).pathname, animations: 'disabled', fullPage, timeout: 30000 });
}
async function go(page, path) {
  const res = await page.goto(base + path, { waitUntil: 'commit', timeout: 45000 });
  if (res.ok()) await page.locator('main').first().waitFor({state:'attached', timeout:30000});
  if (res.ok()) await page.waitForFunction(() => document.styleSheets.length > 0, null, {timeout:30000});
  return res.status();
}
const search = page => page.locator('input[data-package-search]:visible').first();
const exact = (page, role, name) => page.getByRole(role, { name, exact: true }).filter({ visible: true }).first();
async function capture() {
  const ctx = await context(1440, 'light');
  const page = await ctx.newPage();

  async function snapshot(name, status, mobileOnly = false) {
    for (const width of mobileOnly ? [390] : [1440, 390]) {
      await page.setViewportSize({width, height: width === 390 ? 844 : 960});
      for (const scheme of ['light', 'dark']) {
        await page.emulateMedia({ colorScheme: scheme });
        const key = name + '-' + width + '-' + scheme;
        if (!measurementsOnly) await save(page, 'pages/' + key);
        metrics[key] = { status, ...await inspect(page) };
        console.log(key, status);
      }
    }
  }

  if (selectedTask) Object.assign(metrics, JSON.parse(await readFile(new URL(domLedger, output), 'utf8')));
  const stylesheets = new Map();
  async function replayPublicHtml(path) {
    const fetchPage = () => fetch(base + path, {redirect:'error', signal:AbortSignal.timeout(35000)});
    const response = await fetchPage().catch(fetchPage);
    let html = await response.text();
    html = html.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '');
    for (const link of html.matchAll(/<link\b[^>]*rel="stylesheet"[^>]*>/gi)) {
      const match = link[0].match(/href="([^"]+)"/i);
      if (!match) continue;
      const asset = new URL(match[1], base);
      if (asset.origin !== base) continue;
      if (!stylesheets.has(asset.href)) {
        const css = await fetch(asset, {redirect:'error', signal:AbortSignal.timeout(15000)});
        if (!css.ok) throw new Error('Public stylesheet returned HTTP ' + css.status);
        stylesheets.set(asset.href, await css.text());
      }
      html = html.replace(link[0], () => '<style>' + stylesheets.get(asset.href) + '</style>');
    }
    await page.setContent(html, {waitUntil:'domcontentloaded', timeout:20000});
    return response.status;
  }

  for (const [name, path] of Object.entries(routes)) {
    if (selectedTask && !selectedTask.split(',').includes(name)) continue;
    try {
      await page.setViewportSize({width:1440,height:960});
      let status = measurementsOnly ? await replayPublicHtml(path) : await go(page, path);
      if (!measurementsOnly && status >= 500) status = await go(page, path);
      await page.addStyleTag({content: '*, *::before, *::after { transition-duration: 0s !important; animation-duration: 0s !important; }'});
      await snapshot(name, status);
      delete metrics[name + '-capture-error'];
      if (measurementsOnly) {
        for (const [key, profile] of Object.entries(metrics)) {
          if (key.startsWith(name + '-')) Object.assign(profile, {route:path, sample:'public HTML and CSS replay'});
        }
      }
      if (!measurementsOnly && name === 'home') {
        await page.getByLabel("Open navigation", { exact: true }).click({timeout:3000});
        await page.locator("#catalog-navigation:visible").waitFor({timeout:3000});
        await snapshot('mobile-sidebar', status, true);
      }
      if (!measurementsOnly && name === 'packages') {
        await page.locator("summary:visible").filter({hasText: /filter/i}).first().click({timeout:3000});
        await snapshot('filters-open', status);
      }
      if (!measurementsOnly && name === 'search') {
        await search(page).fill('Maki', {timeout:3000});
        await page.getByRole('option').first().waitFor({timeout:12000});
        await snapshot('search-preview', status);
      }
    } catch (error) {
      metrics[name + '-capture-error'] = { error: error.message.split('\n')[0] };
      console.log(name, metrics[name + '-capture-error'].error);
    }
    await writeFile(new URL(domLedger, output), JSON.stringify(metrics, null, 2) + '\n');
  }
  await ctx.close();
}
async function task(name, run) {
  if (selectedTask && !selectedTask.split(',').includes(name)) return;
  const ctx = await context(1440, 'light');
  const page = await ctx.newPage();
  const log = tasks[name] = { clicks: 0, steps: [] };
  let elapsed = 0;
  async function step(label, action, clicks = 0) {
    const start = performance.now();
    let error;
    try {
      const status = await action();
      log.clicks += clicks;
      if (typeof status === 'number' && status !== 200) throw new Error('HTTP ' + status);
    }
    catch (failure) { error = failure.message.split('\n')[0]; }
    const ms = Math.round(performance.now() - start);
    elapsed += ms;
    log.steps.push({ label, ms, clicks: error ? 0 : clicks, path: page.url().replace(base, ''), ...(error ? { error } : {}) });
    try {
      await save(page, 'tasks/' + name + '-' + log.steps.length);
    } catch (failure) {
      log.steps.at(-1).screenshotError = failure.message.split('\n')[0];
    }
    return !error;
  }
  async function click(locator) { await locator.click({timeout:8000}); }
  async function submit(query) {
    await search(page).fill(query, {timeout:4500});
    await Promise.all([page.waitForURL(url => url.searchParams.get('search') === query || url.pathname.startsWith('/p/'), {timeout:35000, waitUntil:'commit'}), search(page).press('Enter', {timeout:8000})]);
    await page.locator('main').first().waitFor({state:'attached', timeout:15000});
  }
  try { log.outcome = await run({ page, step, click, submit }); }
  catch (error) { log.outcome = error.message.split('\n')[0]; }
  log.ms = elapsed;
  await ctx.close();
  await writeFile(new URL(taskLedger, output), JSON.stringify(tasks, null, 2) + '\n');
}

try {
  if (process.argv[2] === 'handoffs') {
    await task('install-handoff', async ({page,step,click}) => {
      if (!await step('Open the known solver OrdinaryDiffEq', () => go(page, '/p/ordinarydiffeq'))) return 'Package route did not render.';
      if (!await step('Jump to the install section', () => click(page.locator('a[href="#install"]:visible').first()), 1)) return 'Install action unavailable.';
      const copy = page.locator('button[data-copy-command="install-command"]:visible');
      if (!await step('Copy the install command', () => click(copy), 1)) return 'Copy action unavailable.';
      const clipboard = await page.evaluate(() => navigator.clipboard.readText());
      return clipboard.includes('Pkg.add(') && clipboard.includes('OrdinaryDiffEq') ? 'OrdinaryDiffEq install command verified in clipboard.' : 'Clipboard did not contain the expected install command.';
    });
    await task('build-handoff', async ({page,step}) => {
      if (!await step('Open ForwardDiff versus Zygote', () => go(page, routes.compare))) return 'Comparison route did not render.';
      const runtime = page.getByText('Exact release runtime', {exact:true}).first();
      const found = await step('Read the Julia 1.13 runtime evidence row', () => runtime.scrollIntoViewIfNeeded({timeout:15000}));
      const rendered = found ? await runtime.evaluate(el => el.closest('tr')?.innerText ?? el.parentElement.innerText) : '';
      return rendered.replace(/\s+/g,' ').slice(0,400) || 'Runtime evidence row unavailable.';
    });
    await task('physics-handoff', async ({page,step}) => {
      const loaded = await step('Open Physics and inspect the subject heading', async () => {
        await go(page, routes.topic);
        await page.getByRole('heading', {name:'Physics Packages', exact:true}).waitFor({timeout:15000});
      });
      return loaded ? 'Physics package catalog rendered.' : 'Physics heading did not render.';
    });
    await task('uuid-handoff', async ({page,step,click}) => {
      const uuid = '0c46a032-eb83-5123-abaf-570d42b7fbaa';
      await step('Open package results for the DifferentialEquations UUID', () => go(page, '/packages?search=' + uuid));
      const link = page.locator('main a[href="/p/differentialequations"]:visible').first();
      const found = await step('Open the matching package', () => click(link), 1);
      const detail = found && await step('Verify the DifferentialEquations heading', () =>
        page.getByRole('heading', {name:/^DifferentialEquations/}).first().waitFor({timeout:15000}));
      return detail ? 'Exact UUID result opened DifferentialEquations.' : 'Exact identity was not confirmed.';
    });
  }
  if (!['tasks', 'handoffs'].includes(process.argv[2])) {
    await capture();
    await writeFile(new URL(domLedger, output), JSON.stringify(metrics, null, 2) + '\n');
  }
  if (!['pages', 'metrics', 'handoffs'].includes(process.argv[2])) {
    if (selectedTask && taskLedger === 'tasks.json') Object.assign(tasks, JSON.parse(await readFile(new URL('tasks.json', output), 'utf8')));
    await task('stiff-ode', async ({ page, step, click, submit }) => {
      await step('Start at home', () => go(page, '/'));
      await step('Submit the task phrase “stiff ODE”', () => submit('stiff ODE'));
      const packageLink = page.locator('a[href="/p/ordinarydiffeq"], a[href="/p/differentialequations"]').filter({ visible: true }).first();
      let fallback = false;
      if (!(await packageLink.count())) {
        fallback = true;
        await step('Recover with known package query “OrdinaryDiffEq”', () => submit('OrdinaryDiffEq'));
      }
      const opened = await step('Open a solver package from the results', async () => {
        await Promise.all([
          page.waitForURL(/\/p\/(ordinarydiffeq|differentialequations)/, {timeout:35000, waitUntil:'commit'}),
          click(packageLink),
        ]);
        await page.locator('main').first().waitFor({state:'attached', timeout:15000});
      }, 1);
      if (!opened) {
        fallback = true;
        if (!await step('Recover by opening the OrdinaryDiffEq package page', () => go(page, '/p/ordinarydiffeq'))) {
          return 'Blocked before the package page.';
        }
      }
      const install = page.locator('#install-command:visible');
      if (!await step('Find the Julia installation command', () => install.scrollIntoViewIfNeeded({timeout:4500}))) return 'Install command unavailable.';
      const copy = page.locator('button[data-copy-command="install-command"]:visible');
      if (!await step('Copy the installation command', () => click(copy), 1)) return 'Command found. Copy control unavailable.';
      const clipboard = await page.evaluate(() => navigator.clipboard.readText());
      if (clipboard.includes('Pkg.add(')) {
        log.installCommandVerified = true;
      }
      return clipboard.includes('Pkg.add(')
        ? (fallback ? 'Command copied after known-package recovery.' : 'Command copied.')
        : 'Copy clicked. Clipboard did not contain a Pkg.add command.';
    });
    await task('compare', async ({ page, step, click }) => {
      await step('Start at home', () => go(page, '/'));
      await step('Open Compare from the site navigation',
        () => click(page.locator('a[href="/compare"]:visible').first()), 1);
      const ready = await step('Wait for the comparison form', () =>
        page.locator('[name=left]:visible').waitFor({timeout:40000}));
      if (!ready) {
        await step('Recover by opening the Compare route directly', () => go(page, '/compare'));
      }
      await step('Enter ForwardDiff and Zygote', async () => {
        await page.locator('[name=left]').fill('ForwardDiff', {timeout:4500});
        await page.locator('[name=right]').fill('Zygote', {timeout:4500});
      });
      const compared = await step('Submit the comparison', () => Promise.all([
        page.waitForURL(url => url.searchParams.get('left') === 'ForwardDiff' &&
          url.searchParams.get('right') === 'Zygote', {timeout:35000, waitUntil:'commit'}),
        click(page.getByRole('button', {name:/compare/i}).first()),
      ]), 1);
      if (compared) await step('Read the package comparison', () =>
        page.locator('main').getByRole('link', {name:'Zygote', exact:true}).first().waitFor({timeout:40000}));
      const body = await page.locator('main').innerText({timeout:8000});
      return compared && /ForwardDiff[\s\S]*Zygote|Zygote[\s\S]*ForwardDiff/.test(body)
        ? 'Both package names appear in comparison content.' : 'Comparison did not reach both packages.';
    });
    await task('julia-1-13', async ({ page, step }) => {
      await step('Open ForwardDiff, the package under evaluation', () => go(page, '/p/forwarddiff'));
      const sections = page.locator('main section');
      const observed = sections.filter({hasText: /Julia 1\.13\.\d+/}).filter({hasText: /load|precompile/i});
      const result = await step('Find observed Julia 1.13 build and load evidence', () =>
        observed.first().scrollIntoViewIfNeeded({timeout:4500}));
      const evidence = result ? await observed.first().innerText() : '';
      return result ? 'Evidence context: ' + evidence.split('\n').filter(line => /1\.13|load|precompile/i.test(line)).slice(0,8).join(' | ')
        : 'No visible Julia 1.13 build verdict found on the package page.';
    });
    await task('physics', async ({ page, step, click }) => {
      await step('Start at home', () => go(page, '/'));
      const opened = await step('Choose Physics in the subject navigation', () => Promise.all([
        page.waitForURL('**/c/physics', {timeout:35000, waitUntil:'commit'}), click(exact(page,'link','Physics')),
      ]), 1);
      if (!opened) return 'Physics link was unavailable.';
      const loaded = await step('Inspect the Physics package list', () =>
        page.getByRole('heading', {name:/physics/i}).first().waitFor({timeout:35000}));
      return loaded ? 'Physics subject opened.' : 'Physics URL opened without a visible Physics heading.';
    });
    await task('uuid', async ({ page, step, click, submit }) => {
      await step('Start at home', () => go(page, '/'));
      await step('Submit DifferentialEquations UUID 0c46a032-eb83-5123-abaf-570d42b7fbaa', () => submit('0c46a032-eb83-5123-abaf-570d42b7fbaa'));
      if (new URL(page.url()).pathname !== '/p/differentialequations') {
        await step('Open DifferentialEquations from the UUID results', () =>
          click(page.locator('main a[href="/p/differentialequations"]:visible').first()), 1);
      }
      return new URL(page.url()).pathname === '/p/differentialequations' ? 'UUID resolved to DifferentialEquations.' : 'Global search did not reach a package.';
    });
    await writeFile(new URL(taskLedger, output), JSON.stringify(tasks, null, 2) + '\n');
  }
} finally {
  await browser.close();
}
