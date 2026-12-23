#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

ADDON="UpgradeFinder"
MAIN_TOC="$ADDON/UpgradeFinder.toc"
FOREVER_TOC="$ADDON/UpgradeFinder_Forever.toc"

if ! cmp -s "$MAIN_TOC" "$FOREVER_TOC"; then
  echo "Error: $MAIN_TOC and $FOREVER_TOC differ; keep both TOC files identical." >&2
  exit 1
fi

RAW_VERSION="${1:-}"
if [[ -z "$RAW_VERSION" ]]; then
  RAW_VERSION="$(sed -n 's/^## Version:[[:space:]]*//p' "$MAIN_TOC" | head -n1)"
fi
VERSION="${RAW_VERSION#v}"
VERSION="${VERSION//[[:space:]]/}"

if [[ -z "$VERSION" ]]; then
  echo "Error: could not determine addon version." >&2
  exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE/$ADDON" "$ROOT/dist"

cp "$ADDON"/*.toc "$ADDON"/*.lua "$ADDON"/*.tga "$ADDON"/*.ogg "$STAGE/$ADDON/"
cp "$ROOT/LICENSE" "$STAGE/$ADDON/LICENSE"

for toc in "$STAGE/$ADDON"/*.toc; do
  sed -i "s/^## Version:.*/## Version: $VERSION/" "$toc"
done

# Verify every Lua file listed in the TOC exists in the staged addon directory.
while IFS= read -r line; do
  line="${line%$'\r'}"
  [[ -z "$line" || "$line" == \#* ]] && continue
  if [[ ! -f "$STAGE/$ADDON/$line" ]]; then
    echo "Error: TOC references missing file '$line'." >&2
    exit 1
  fi
done < "$STAGE/$ADDON/UpgradeFinder.toc"

OUT="$ROOT/dist/${ADDON}-${VERSION}.zip"
rm -f "$OUT"
(
  cd "$STAGE"
  zip -qr -X "$OUT" "$ADDON"
)

# Verify WowUp Hub zip structure: top-level UpgradeFinder/ folder at zip root.
ENTRIES="$(unzip -Z1 "$OUT")"
if echo "$ENTRIES" | grep -qv "^${ADDON}/"; then
  echo "Error: archive contains entries outside ${ADDON}/ root folder." >&2
  exit 1
fi
for required in "${ADDON}/UpgradeFinder.toc" "${ADDON}/UpgradeFinder_Forever.toc"; do
  if ! echo "$ENTRIES" | grep -qx "$required"; then
    echo "Error: archive is missing $required." >&2
    exit 1
  fi
done

echo "Packaged $OUT"
