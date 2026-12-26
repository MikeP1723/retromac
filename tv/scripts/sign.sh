#!/bin/bash
# Signs a release APK that Gradle built unsigned: sign.sh <unsigned.apk> <signed.apk>
# The key is a keystore file named by RETROTV_KEYSTORE, with RETROTV_KEY_ALIAS and the two passwords in
# RETROTV_KEYSTORE_PASSWORD and RETROTV_KEY_PASSWORD. Nothing but Android's own two tools runs here.
set -euo pipefail
tools=$(ls -d "$ANDROID_HOME"/build-tools/* | tail -1)
aligned=$(mktemp)
"$tools/zipalign" -f 4 "$1" "$aligned"
"$tools/apksigner" sign --ks "$RETROTV_KEYSTORE" --ks-key-alias "$RETROTV_KEY_ALIAS" \
  --ks-pass env:RETROTV_KEYSTORE_PASSWORD --key-pass env:RETROTV_KEY_PASSWORD --out "$2" "$aligned"
rm -f "$aligned"
"$tools/apksigner" verify --print-certs "$2"
