// Renders Resources/dmg/background.svg to background.png and background@2x.png.
// Run after editing the SVG: node scripts/render-dmg-background.js (needs Playwright).
const path = require('path');
const { chromium } = require('playwright');

(async () => {
  const dir = path.join(__dirname, '..', 'Resources', 'dmg');
  const browser = await chromium.launch();
  for (const [scale, name] of [[1, 'background.png'], [2, 'background@2x.png']]) {
    const page = await browser.newPage({ viewport: { width: 660, height: 420 }, deviceScaleFactor: scale });
    await page.goto('file://' + path.join(dir, 'background.svg'));
    await page.screenshot({ path: path.join(dir, name), omitBackground: false });
    await page.close();
  }
  await browser.close();
})();
