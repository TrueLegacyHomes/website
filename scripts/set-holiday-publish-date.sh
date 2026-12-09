#!/usr/bin/env bash
# Usage: scripts/set-holiday-publish-date.sh 2026-12-16
# Fills the publish date on the two Dec 2026 holiday articles, their blog-index cards and sitemap entries.
set -euo pipefail
iso="$1"; long=$(date -d "$iso" '+%B %-d, %Y')
for f in blog/inherited-house-during-the-holidays.html blog/parents-christmas-decorations-and-collectibles.html; do
  sed -i -e "s/\[PUBLISH DATE, e.g. 2026-12-14\]/$iso/g" -e "s/\[PUBLISH DATE\]/$iso/g" -e "s/\[PUBLISH DATE, e.g. December 14, 2026\]/$long/g" "$f"
done
sed -i "s/<span class=\"text-sm text-gray-500\">\[PUBLISH DATE\]<\/span>/<span class=\"text-sm text-gray-500\">$long<\/span>/g" blog/index.html
sed -i "s/<lastmod>PUBLISH-DATE<\/lastmod>/<lastmod>$iso<\/lastmod>/g" sitemap.xml
grep -rn "PUBLISH" blog/inherited-house-during-the-holidays.html blog/parents-christmas-decorations-and-collectibles.html blog/index.html sitemap.xml || echo "All publish dates filled."
