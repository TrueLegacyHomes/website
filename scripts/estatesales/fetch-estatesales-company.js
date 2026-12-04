#!/usr/bin/env node

/**
 * Fetch upcoming sales from EstateSales.net company page
 * Uses Playwright to handle lazy-loaded content
 *
 * Usage: node fetch-estatesales-company.js [companyId]
 * Default companyId: 137708 (True Legacy Homes)
 *
 * Output: JSON array of sales with { id, address, city, zip, dates, description, url }
 */

const { chromium } = require('playwright');

const COMPANY_ID = process.argv[2] || '137708';
const COMPANY_URL = `https://www.estatesales.net/companies/CA/San-Diego/92130/${COMPANY_ID}`;

async function fetchCompanySales() {
  const browser = await chromium.launch({ headless: true });
  const page = await browser.newPage();

  try {
    console.error(`Fetching: ${COMPANY_URL}`);
    await page.goto(COMPANY_URL, { waitUntil: 'domcontentloaded' });
    await page.waitForTimeout(3000);
    await page.evaluate(() => { window.scrollTo(0, document.body.scrollHeight); });
    await page.waitForTimeout(2000);

    const sales = await page.evaluate(() => {
      const results = [];
      const links = Array.from(document.querySelectorAll('a[href*="/CA/"]'));

      links.forEach(link => {
        const href = link.getAttribute('href');
        const match = href.match(/\/CA\/([^\/]+)\/(\d{5})\/(\d+)$/);
        if (!match) return;

        const [, city, zip, id] = match;
        let address = '', dates = '', description = '';

        const parent = link.closest('div, li, article');
        if (parent) {
          const text = parent.textContent;
          const addressMatch = text.match(/\d+\s+[A-Za-z\s]+(?:Street|St|Avenue|Ave|Road|Rd|Drive|Dr|Lane|Ln|Circle|Cir|Court|Ct|Way|Boulevard|Blvd|Place|Pl)/i);
          if (addressMatch) address = addressMatch[0].trim();
          const datesMatch = text.match(/(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d+(?:\s*-\s*\d+)?/i);
          if (datesMatch) dates = datesMatch[0].trim();
        }

        results.push({ id, city: city.replace(/-/g, ' '), zip, address, dates, description,
          url: `https://www.estatesales.net${href}` });
      });

      const unique = [];
      const seen = new Set();
      results.forEach(sale => {
        if (!seen.has(sale.id)) { seen.add(sale.id); unique.push(sale); }
      });
      return unique;
    });

    await browser.close();
    if (sales.length === 0) { console.error('No sales found.'); process.exit(1); }
    console.error(`Found ${sales.length} sale(s)`);
    console.log(JSON.stringify(sales, null, 2));

  } catch (error) {
    console.error('Error fetching sales:', error.message);
    await browser.close();
    process.exit(1);
  }
}

fetchCompanySales();
