#!/usr/bin/env node
/**
 * Extract all images from an EstateSales.net sale page
 * Usage: node extract-estatesales-images.js <saleId>
 * Output: JSON array of full-size image URLs
 */

const { chromium } = require('playwright');

async function extractImages(saleId) {
  const url = `https://www.estatesales.net/CA/San-Diego/92101/${saleId}`;

  const browser = await chromium.launch({ headless: true });
  const page = await browser.newPage();

  console.error(`Loading sale ${saleId}...`);
  await page.goto(url, { waitUntil: 'networkidle' });

  console.error('Scrolling to load all images...');
  let previousHeight = 0, scrollAttempts = 0;
  while (scrollAttempts < 50) {
    await page.evaluate(() => window.scrollBy(0, window.innerHeight));
    await page.waitForTimeout(300);
    const currentHeight = await page.evaluate(() => document.body.scrollHeight);
    if (currentHeight === previousHeight) {
      scrollAttempts++;
      if (scrollAttempts > 3) break;
    } else { scrollAttempts = 0; }
    previousHeight = currentHeight;
  }

  const images = await page.evaluate(() => {
    const imgs = document.querySelectorAll('img[src*="picturescdn.estatesales.net"]');
    const urls = new Set();
    imgs.forEach(img => {
      const url = img.src.replace('/1-2/', '/1-1/');
      if (url.includes('/1-1/')) urls.add(url);
    });
    return Array.from(urls);
  });

  await browser.close();
  console.error(`Found ${images.length} images`);
  return images;
}

const saleId = process.argv[2];
if (!saleId) { console.error('Usage: node extract-estatesales-images.js <saleId>'); process.exit(1); }

extractImages(saleId)
  .then(images => console.log(JSON.stringify(images, null, 2)))
  .catch(err => { console.error('Error:', err.message); process.exit(1); });
