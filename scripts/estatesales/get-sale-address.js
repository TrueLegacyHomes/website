#!/usr/bin/env node
/**
 * Read the street address from an EstateSales.net sale page.
 * Usage: node get-sale-address.js <saleId> <zip>
 * Output (stdout): JSON { address, source, snippet }
 *   source: "structured-data" | "page-text" | "not-found"
 * EstateSales.net hides the address until it is released, so not-found is normal early in the week.
 */
const { chromium } = require('playwright');

const SUFFIX = '(?:Street|St|Avenue|Ave|Road|Rd|Drive|Dr|Lane|Ln|Circle|Cir|Court|Ct|Way|Boulevard|Blvd|Place|Pl|Terrace|Ter|Trail|Trl|Parkway|Pkwy|Highway|Hwy|Row|Loop|Point|Pt|Glen|Cove|Square|Sq|Walk|Path|Crest|Ridge|Vista)';

async function main(saleId, zip) {
  const browser = await chromium.launch({ headless: true });
  const page = await browser.newPage();
  const out = { address: '', source: 'not-found', snippet: '' };
  try {
    await page.goto(`https://www.estatesales.net/CA/San-Diego/${zip || '92101'}/${saleId}`, { waitUntil: 'networkidle', timeout: 60000 });
    await page.waitForTimeout(2000);

    // 1. Structured data (schema.org) — most reliable when present
    const ld = await page.evaluate(() =>
      Array.from(document.querySelectorAll('script[type="application/ld+json"]')).map(s => s.textContent));
    const find = (o) => {
      if (!o || typeof o !== 'object') return '';
      if (typeof o.streetAddress === 'string' && /\d/.test(o.streetAddress)) return o.streetAddress;
      for (const v of Object.values(o)) { const r = find(v); if (r) return r; }
      return '';
    };
    for (const t of ld) {
      try { const a = find(JSON.parse(t)); if (a) { out.address = a.trim(); out.source = 'structured-data'; break; } } catch {}
    }

    // 2. Visible page text: a street address followed closely by this sale's zip
    const text = await page.evaluate(() => document.body.innerText);
    if (!out.address) {
      const re = new RegExp(`\\b(\\d{1,6}\\s+(?:[NSEW]\\.?\\s+)?[A-Za-z0-9.' ]{2,40}?\\s${SUFFIX}\\b\\.?)`, 'g');
      let m;
      while ((m = re.exec(text))) {
        const after = text.slice(m.index, m.index + m[0].length + 80);
        if (!zip || after.includes(zip)) { out.address = m[1].trim(); out.source = 'page-text'; break; }
      }
    }
    if (!out.address && zip) {
      const i = text.indexOf(zip);
      if (i >= 0) out.snippet = text.slice(Math.max(0, i - 120), i + 20).replace(/\s+/g, ' ');
    }
  } catch (e) {
    out.snippet = 'error: ' + e.message;
  }
  await browser.close();
  console.log(JSON.stringify(out));
}

const [saleId, zip] = process.argv.slice(2);
if (!saleId) { console.error('Usage: node get-sale-address.js <saleId> <zip>'); process.exit(1); }
main(saleId, zip);
