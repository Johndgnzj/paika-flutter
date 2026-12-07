#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
channel="${1:-preview-$(date -u +%Y%m%dT%H%M%SZ)}"
if [[ ! "$channel" =~ ^preview-[A-Za-z0-9-]+$ ]]; then
  echo 'Only preview-* channels are allowed. Use hosting_release.py for reviewed production changes.' >&2
  exit 1
fi
python3 scripts/release_checkpoint.py --label before-preview
flutter pub get
flutter build web --release
firebase hosting:channel:deploy "$channel" --project paika-13250 --expires 7d
