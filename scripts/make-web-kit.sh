#!/usr/bin/env bash
# Makes the files for claude.ai and ChatGPT:  make-web-kit.sh owner/repository
set -eu
case "${1:-}" in */*) R="$1" ;; *) echo "Use: make-web-kit.sh owner/repository"; exit 1 ;; esac
printf '%s' "$R" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' || { echo "That is not owner/repository"; exit 1; }
cd "$(dirname "$0")/.."; rm -rf dist/second-brain dist/second-brain-skill.zip; mkdir -p dist/second-brain
sed "s#{{REPO}}#$R#; s# (if this still shows curly brackets[^)]*)##" skills/second-brain/SKILL.md > dist/second-brain/SKILL.md
sed "s#{{REPO}}#$R#" web/instructions.txt > dist/instructions.txt
(cd dist && if command -v zip >/dev/null; then zip -qr second-brain-skill.zip second-brain; else python3 -m zipfile -c second-brain-skill.zip second-brain; fi)
echo "Made dist/second-brain-skill.zip and dist/instructions.txt for $R"
