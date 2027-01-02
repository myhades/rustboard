#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../../target/macos"
: "${MACOS_NOTARY_KEY:?}" "${MACOS_NOTARY_KEY_ID:?}" "${MACOS_NOTARY_ISSUER_ID:?}"
umask 077
work=$(mktemp -d "${RUNNER_TEMP:?}/notarize.XXXXXXXX")
trap 'rm -f "$work/key.p8"; rmdir "$work"' EXIT
printf '%s\n' "$MACOS_NOTARY_KEY" > "$work/key.p8"
unset MACOS_NOTARY_KEY
auth=(--key "$work/key.p8" --key-id "$MACOS_NOTARY_KEY_ID" --issuer "$MACOS_NOTARY_ISSUER_ID")
case "$1" in
  submit)
    zip -qry Rustboard.zip Rustboard.app bin/rustboard bin/rustboardd
    xcrun notarytool submit Rustboard.zip "${auth[@]}" --output-format json | jq -er .id > submission-id
    echo "Notarization submission $(cat submission-id)"
    ;;
  finish)
    id=$(cat submission-id)
    echo "Checking notarization submission $id"
    failures=0
    while true; do
      if status=$(xcrun notarytool info "$id" "${auth[@]}" --output-format json | jq -er .status); then
        failures=0
        case "$status" in
          Accepted) break ;;
          "In Progress") sleep 30 ;;
          *)
            echo "Notarization $status" >&2
            xcrun notarytool log "$id" "${auth[@]}" || true
            exit 1
            ;;
        esac
      else
        failures=$((failures + 1))
        if (( failures >= 5 )); then exit 1; fi
        echo "Status query failed, retrying in 15 seconds" >&2
        sleep 15
      fi
    done
    unzip -q Rustboard.zip
    xcrun stapler staple Rustboard.app
    spctl --assess --type execute --verbose Rustboard.app
    ;;
  *) exit 2 ;;
esac
