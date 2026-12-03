#!/usr/bin/env bash
# Replace template placeholders across the repo.
#   ./scripts/customize.sh --org acme --quay quay.acme.com --aap https://aap.acme.com
set -euo pipefail
ORG=""; QUAY=""; AAP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --org)  ORG="$2"; shift 2;;
    --quay) QUAY="$2"; shift 2;;
    --aap)  AAP="$2"; shift 2;;
    *) echo "unknown arg $1"; exit 1;;
  esac
done
[ -n "$ORG" ] || { echo "--org is required"; exit 1; }
cd "$(dirname "$0")/.."
files=$(grep -rlE "YOUR_ORG|quay\.example\.com|https://aap\.example\.com" --exclude-dir=.git --exclude=customize.sh . || true)
for f in $files; do
  sed -i.bak -e "s|YOUR_ORG|${ORG}|g" "$f"
  [ -n "$QUAY" ] && sed -i.bak -e "s|quay\.example\.com|${QUAY}|g" "$f"
  [ -n "$AAP" ]  && sed -i.bak -e "s|https://aap\.example\.com|${AAP}|g" "$f"
  rm -f "$f.bak"
done
echo "Updated $(echo "$files" | wc -w) files. Still to fill in by hand:"
grep -rnE "REPLACE_ME|mirror\.example\.com|jobTemplateId|aap-job-template-id" --exclude-dir=.git --exclude=customize.sh . | head -20
