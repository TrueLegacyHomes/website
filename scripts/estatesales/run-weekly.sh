#!/bin/bash
# Estate Sales weekly run — cloud version (GitHub Actions).
# Replaces the Mac-only scripts/update-estate-sales-pages.sh + update-estate-sales-email.sh.
#
# 1. Reads current TLH sales (and their street addresses) from EstateSales.net
# 2. Pulls + validates photos
# 3. Builds sale pages and the /upcoming-sales/ listing (staging branch only)
# 4. Creates the Mailchimp DRAFT (never sends)
# 5. Writes a run report to .automation/reports/estate-sales-latest.md
#
# Env: WEBSITE_ROOT (repo root), MAILCHIMP_API_KEY (optional; skip email if unset),
#      TMP_DIR (optional), SKIP_EMAIL=1 to skip the Mailchimp draft.
set -euo pipefail

WEBSITE_ROOT="${WEBSITE_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
export WEBSITE_ROOT
HERE="$WEBSITE_ROOT/scripts/estatesales"
TMP_DIR="${TMP_DIR:-/tmp/estate-sales-$(date +%s)}"
REPORT_DIR="$WEBSITE_ROOT/.automation/reports"
REPORT="$REPORT_DIR/estate-sales-latest.md"
mkdir -p "$TMP_DIR" "$REPORT_DIR"

RUN_TIME="$(TZ=America/Los_Angeles date '+%a %b %-d, %Y %-I:%M %p %Z')"
{
  echo "# Estate sales run — $RUN_TIME"
  echo
  [ -n "${GITHUB_RUN_ID:-}" ] && echo "GitHub run: ${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID}" && echo
} > "$REPORT"

echo "📥 Fetching sales from EstateSales.net..."
node "$HERE/fetch-estatesales-company.js" 137708 > "$TMP_DIR/sales.json"
SALE_IDS=$(jq -r '.[].id' "$TMP_DIR/sales.json")
SALE_COUNT=$(jq 'length' "$TMP_DIR/sales.json")
echo "✅ Found $SALE_COUNT sales"

echo "📍 Resolving street addresses..."
FALLBACK="$WEBSITE_ROOT/scripts/addresses-input.txt"
: > "$TMP_DIR/addresses.txt"
echo "## Sales found: $SALE_COUNT" >> "$REPORT"
echo >> "$REPORT"
echo "| Sale ID | Address | City | Zip | Dates | Address source | Photos |" >> "$REPORT"
echo "|---|---|---|---|---|---|---|" >> "$REPORT"

# Pipe-delimited so empty fields don't shift columns
jq -r '.[] | [.id, .city, .zip, .dates] | map(. // "" | tostring | gsub("\\|"; " ")) | join("|")' "$TMP_DIR/sales.json" > "$TMP_DIR/sale-rows.txt"

TBD=0
NOTES=""
while IFS='|' read -r id city zip dates; do
  # Address comes from the sale's own EstateSales.net page (the company-page card text is unreliable)
  info=$(node "$HERE/get-sale-address.js" "$id" "$zip" 2>/dev/null || echo '{}')
  addr=$(echo "$info" | jq -r '.address // ""')
  source_note=$(echo "$info" | jq -r '.source // "not-found"')
  if [ -z "$addr" ] && [ -f "$FALLBACK" ]; then
    m=$(grep -v '^#' "$FALLBACK" | grep -i "$zip" | head -1 || true)
    if [ -n "$m" ]; then addr=$(echo "$m" | sed 's/,.*$//'); source_note="addresses-input.txt (backup)"; fi
  fi
  if [ -z "$addr" ]; then
    addr="Address TBD"; source_note="⚠️ not released yet"; TBD=$((TBD+1))
    snip=$(echo "$info" | jq -r '.snippet // ""')
    [ -n "$snip" ] && NOTES="$NOTES\n- Sale $id page text near zip: \`$snip\`"
  fi
  echo "$id|$addr|$city|$zip" >> "$TMP_DIR/addresses.txt"

  echo "🖼️  Sale $id ($addr): extracting photos..."
  node "$HERE/extract-estatesales-images.js" "$id" > "$TMP_DIR/sale-${id}-guids.txt" 2>/dev/null || true
  grep -o '[0-9a-f-]\{36\}' "$TMP_DIR/sale-${id}-guids.txt" | awk '!seen[$0]++' | xargs -r -P 20 -I {} sh -c '
    code=$(curl -s -o /dev/null -w "%{http_code}" "https://picturescdn.estatesales.net/'"$id"'/1-2/{}.jpg")
    [ "$code" = "200" ] && echo "{}"
  ' > "$TMP_DIR/sale-${id}-validated.txt" || true
  # Parallel checks finish in random order; put photos back in EstateSales.net's order (first = cover)
  grep -o '[0-9a-f-]\{36\}' "$TMP_DIR/sale-${id}-guids.txt" > "$TMP_DIR/sale-${id}-order.txt" || true
  awk 'NR==FNR{ok[$0]=1;next} ok[$0] && !seen[$0]++' "$TMP_DIR/sale-${id}-validated.txt" "$TMP_DIR/sale-${id}-order.txt" > "$TMP_DIR/sale-${id}-sorted.txt" || true
  mv "$TMP_DIR/sale-${id}-sorted.txt" "$TMP_DIR/sale-${id}-validated.txt"
  photos=$(wc -l < "$TMP_DIR/sale-${id}-validated.txt" | tr -d ' ')
  echo "| $id | $addr | $city | $zip | $dates | $source_note | $photos |" >> "$REPORT"
done < "$TMP_DIR/sale-rows.txt"
[ -n "$NOTES" ] && printf "\n### Address debug%b\n" "$NOTES" >> "$REPORT"

echo "📄 Generating pages..."
python3 "$WEBSITE_ROOT/scripts/generate-pages.py" "$TMP_DIR"
python3 "$WEBSITE_ROOT/scripts/update-listing-page.py" "$TMP_DIR"

{
  echo
  [ -f "$TMP_DIR/weekend-dates.txt" ] && echo "Weekend dates: $(head -1 "$TMP_DIR/weekend-dates.txt")" && echo
  echo "Staging: https://staging.website-252.pages.dev/upcoming-sales/"
  echo
} >> "$REPORT"

if [ "${SKIP_EMAIL:-0}" != "1" ] && [ -n "${MAILCHIMP_API_KEY:-}" ]; then
  echo "📧 Creating Mailchimp draft..."
  if python3 "$WEBSITE_ROOT/scripts/generate-mailchimp-email.py" "$TMP_DIR" > "$TMP_DIR/mailchimp.log" 2>&1; then
    echo "## Mailchimp: draft created (not sent)" >> "$REPORT"
    CID=$(grep -o 'Campaign ID: [0-9a-f]*' "$TMP_DIR/mailchimp.log" | head -1 | awk '{print $3}')
    if [ -n "$CID" ]; then
      mkdir -p "$WEBSITE_ROOT/.automation/state"
      jq -n --arg cid "$CID" --arg created "$(date -u +%FT%TZ)" \
        '{campaign_id:$cid, created_at:$created, sent_at:null, resend_id:null, resent_at:null}' \
        > "$WEBSITE_ROOT/.automation/state/mailchimp.json"
      echo "Campaign ID: \`$CID\`" >> "$REPORT"
      TEST_TO="${TEST_EMAILS:-brett@barabbas.com}"
      if python3 "$HERE/mailchimp.py" test "$CID" "$TEST_TO" > "$TMP_DIR/mailchimp-test.log" 2>&1; then
        echo "Test email sent to: $TEST_TO" >> "$REPORT"
      else
        echo "⚠️ Test email to $TEST_TO FAILED: $(head -1 "$TMP_DIR/mailchimp-test.log")" >> "$REPORT"
      fi
    fi
  else
    echo "## Mailchimp: ❌ draft FAILED — see run log" >> "$REPORT"
  fi
  grep -iE "campaign|preview|web_id|http" "$TMP_DIR/mailchimp.log" | grep -v -i "api_key" | sed 's/^/    /' >> "$REPORT" || true
else
  echo "## Mailchimp: skipped" >> "$REPORT"
fi

[ "$TBD" -gt 0 ] && printf '\n**⚠️ %s sale(s) had no street address — check EstateSales.net before going live.**\n' "$TBD" >> "$REPORT"
echo "TMP_DIR=$TMP_DIR"
echo "✅ Done. Report: $REPORT"
