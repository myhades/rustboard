#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../../target/macos"
: "${MACOS_NOTARY_KEY:?}" "${MACOS_NOTARY_KEY_ID:?}" "${MACOS_NOTARY_ISSUER_ID:?}"
umask 077
work=$(mktemp -d "${RUNNER_TEMP:?}/notarize.XXXXXXXX")
trap 'rm -f "$work/key.p8" "$work/Rustboard.zip" "$work/status.json"; rmdir "$work"' EXIT
printf '%s\n' "$MACOS_NOTARY_KEY" > "$work/key.p8"
unset MACOS_NOTARY_KEY
auth=(--key "$work/key.p8" --key-id "$MACOS_NOTARY_KEY_ID" --issuer "$MACOS_NOTARY_ISSUER_ID")
zip -qry "$work/Rustboard.zip" Rustboard.app bin/rustboard bin/rustboardd
id=$(xcrun notarytool submit "$work/Rustboard.zip" "${auth[@]}" --output-format json | jq -er .id)
echo "Notarization submission $id"
if ! xcrun notarytool wait "$id" "${auth[@]}" --timeout 120m --output-format json > "$work/status.json" ||
   ! jq -e '.status == "Accepted"' "$work/status.json" >/dev/null; then
  xcrun notarytool log "$id" "${auth[@]}" || true
  exit 1
fi
xcrun stapler staple Rustboard.app
