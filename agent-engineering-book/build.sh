#!/usr/bin/env bash
# Builds the book as an EPUB 3 file from the Markdown sources in src/.
set -euo pipefail
cd "$(dirname "$0")"
pandoc src/0*.md \
  --from markdown --to epub3 \
  --output advanced-agent-engineering.epub \
  --toc --toc-depth=2 --number-sections \
  --split-level=1 \
  --css epub.css \
  --metadata lang=en-GB \
  --metadata author="Written with Claude" \
  --highlight-style=tango
echo "built advanced-agent-engineering.epub"
