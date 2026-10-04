#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORIGINAL="$SCRIPT_DIR/backups/apk/system/system/app/nFore_BT_UI_service/nFore_BT_UI_service.apk"
KEY_DIR="${KEY_DIR:-$SCRIPT_DIR/common/security}"
OUTPUT="$SCRIPT_DIR/apps/nFore_BT_UI_service-aa.apk"
EXPECTED_SHA256="39e5da1778d795a4079957c127738c8003511cb8e149a1169177448d80a285df"
EXPECTED_CERT="7fbae817b7db24642d8959c347b561c003c6cfde2cb10f909c932f21a4d6d804"
SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
TOOLS="${ANDROID_BUILD_TOOLS:-}"

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

for tool in apktool java openssl shasum patch python3; do
    command -v "$tool" >/dev/null || fail "Missing tool: $tool"
done
if [[ -z "$TOOLS" ]]; then
    for directory in "$SDK"/build-tools/*; do
        [[ ! -x "$directory/apksigner" || ! -x "$directory/zipalign" ]] || TOOLS="$directory"
    done
fi
[[ -x "$TOOLS/apksigner" && -x "$TOOLS/zipalign" ]] || fail "Set ANDROID_BUILD_TOOLS to an SDK build-tools directory"
[[ -f "$ORIGINAL" ]] || fail "Original APK not found: $ORIGINAL"
[[ -f "$KEY_DIR/platform.pk8" && -f "$KEY_DIR/platform.x509.pem" ]] || fail "Signing key/certificate not found in $KEY_DIR"
[[ "$(shasum -a 256 "$ORIGINAL" | awk '{print $1}')" == "$EXPECTED_SHA256" ]] || fail "Unsupported original APK"
certificate="$(openssl x509 -in "$KEY_DIR/platform.x509.pem" -noout -fingerprint -sha256 | sed 's/.*=//' | tr -d ':' | tr '[:upper:]' '[:lower:]')"
[[ "$certificate" == "$EXPECTED_CERT" ]] || fail "Certificate does not match the head unit platform signature"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/haval-bt-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
apktool d -r "$ORIGINAL" -o "$WORK/decoded"
patch --batch --fuzz=0 -p1 -d "$WORK/decoded" < "$SCRIPT_DIR/patches/bt-service/openheadunit-foreground.patch"
apktool b "$WORK/decoded" -o "$WORK/rebuilt.apk"
python3 - "$ORIGINAL" "$WORK/rebuilt.apk" "$WORK/unsigned.apk" <<'PY'
import sys
import zipfile

original_path, rebuilt_path, output_path = sys.argv[1:]
with zipfile.ZipFile(original_path) as original, zipfile.ZipFile(rebuilt_path) as rebuilt:
    replacement = rebuilt.read("classes5.dex")
    with zipfile.ZipFile(output_path, "w") as output:
        for entry in original.infolist():
            name = entry.filename.upper()
            if name.startswith("META-INF/") and (
                name == "META-INF/MANIFEST.MF" or name.endswith((".SF", ".RSA", ".DSA", ".EC"))
            ):
                continue
            data = replacement if entry.filename == "classes5.dex" else original.read(entry)
            output.writestr(entry, data)
PY
"$TOOLS/zipalign" -p -f 4 "$WORK/unsigned.apk" "$WORK/aligned.apk"
"$TOOLS/apksigner" sign --key "$KEY_DIR/platform.pk8" --cert "$KEY_DIR/platform.x509.pem" \
    --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled false \
    --out "$WORK/signed.apk" "$WORK/aligned.apk"
"$TOOLS/apksigner" verify --verbose --print-certs "$WORK/signed.apk"
"$TOOLS/zipalign" -c -p 4 "$WORK/signed.apk"
mkdir -p "$(dirname "$OUTPUT")"
cp "$WORK/signed.apk" "$OUTPUT"
printf '\nSigned APK: %s\n' "$OUTPUT"
shasum -a 256 "$OUTPUT"