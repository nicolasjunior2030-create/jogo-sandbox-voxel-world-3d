// Browser test of the Web build: opens the page, starts the game, creates a
// world, walks, saves and quits to the menu, reloads the page and continues
// the same world. Takes a screenshot at each step (F3 shows the position, so
// "before" and "after reload" can be compared).
//
//   node tests/web_test.js <page url> <folder for screenshots>
//   node tests/web_test.js file://$PWD/build/VoxelWorld3D.html /tmp/web_shots
//   node tests/web_test.js http://127.0.0.1:8765/index.html /tmp/web_shots
//
// Needs Node with Playwright and its Chromium. WebGL runs in software
// (SwiftShader), so the game shows only a few frames per second here. The
// clicks are positions on a 1280x720 page in Portuguese (the default
// language), from the menu and pause screens of this version.
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const [url, outDir] = process.argv.slice(2);
if (!url || !outDir) {
  console.error('usage: node tests/web_test.js <page url> <folder for screenshots>');
  process.exit(2);
}
fs.mkdirSync(outDir, { recursive: true });

(async () => {
  const browser = await chromium.launch({ args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  const page = await (await browser.newContext({ viewport: { width: 1280, height: 720 } })).newPage();
  const problems = [];
  page.on('console', (m) => { if (m.type() === 'error' && !/GL Driver Message|ReadPixels/.test(m.text())) problems.push(m.text()); });
  page.on('pageerror', (e) => problems.push('uncaught: ' + e.message));
  const shot = async (name) => { await page.screenshot({ path: path.join(outDir, name + '.png') }); console.log('screenshot', name); };
  const start = async () => {
    await page.waitForFunction(() => !document.getElementById('play').disabled || document.getElementById('status').className === 'err', null, { timeout: 180000 });
    const status = await page.textContent('#status');
    if (await page.isDisabled('#play')) throw new Error('the page could not start the game: ' + status);
    await page.click('#play');
    await page.waitForTimeout(12000);
  };

  await page.goto(url);
  await start();
  await shot('1_menu');
  await page.mouse.click(640, 274); await page.waitForTimeout(1500);   // "Jogar": opens "Criar novo mundo"
  await page.mouse.click(924, 612); await page.waitForTimeout(25000);  // "Criar e jogar"
  await page.keyboard.down('w'); await page.waitForTimeout(3000); await page.keyboard.up('w');
  await page.keyboard.press('F3'); await page.waitForTimeout(800);
  await shot('2_world_before');
  await page.keyboard.press('Escape'); await page.waitForTimeout(1000);
  await shot('3_pause');
  await page.mouse.click(640, 424); await page.waitForTimeout(6000);   // "Salvar e sair para o menu"
  const saved = await page.evaluate(() => new Promise((done) => {
    const req = indexedDB.open('/userfs');
    req.onerror = () => done([]);
    req.onsuccess = () => {
      const db = req.result;
      const keys = db.transaction(db.objectStoreNames[0], 'readonly').objectStore(db.objectStoreNames[0]).getAllKeys();
      keys.onsuccess = () => done(keys.result.map(String).filter((k) => k.includes('/saves/')));
      keys.onerror = () => done([]);
    };
  }));
  console.log('files saved in the browser:', saved.length, saved.some((k) => k.endsWith('/world.json')) ? '(world.json present)' : '(no world.json!)');
  await page.reload();
  await start();
  await shot('4_menu_after_reload');                                   // the first button reads "Continuar: <world>"
  await page.mouse.click(640, 274); await page.waitForTimeout(25000);
  await page.keyboard.press('F3'); await page.waitForTimeout(800);
  await shot('5_world_after_reload');
  console.log(problems.length ? 'page errors:\n' + problems.join('\n') : 'no page errors');
  await browser.close();
  process.exit(saved.length > 0 && problems.length === 0 ? 0 : 1);
})().catch((e) => { console.error('TEST ERROR', e.message); process.exit(1); });
