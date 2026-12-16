#!/bin/bash
# Сборка bye-bye-dts-fixer: патченные APK и zip для пользователей.
# Автор: телеграм @Middlegear
# Соавтор: телеграм @TheManFromSaturn https://github.com/Anton111111
#
#   ./build.sh
#
# Нужно положить стоковые APK прошивки Adayo 07.00 в original/ (в git они не попадают):
#   original/AdayoSettingsService.apk   /system/app/AdayoSettingsService/AdayoSettingsService.apk
#   original/SourceMngService.apk       /system/app/SourceMngService/SourceMngService.apk
# и adb для Windows в adb/ (тоже не в git), он кладётся в zip для bye-bye-dts-fixer.bat:
#   adb/adb.exe, adb/AdbWinApi.dll, adb/AdbWinUsbApi.dll   (Android SDK Platform Tools)
#
# Что делает: apktool d -r стокового APK, накладывает <имя>.patch (smali, patch --fuzz=0),
# собирает classes.dex и подставляет его в копию стокового APK, затем zipalign и подпись
# платформенным ключом (common/security или KEY_DIR).
# Результат (в git тоже не попадает):
#   apps/AdayoSettingsService.apk, apps/SourceMngService.apk
#   dist/bye-bye-dts-fixer.zip    скрипты установки, dts_diag.sh, install.txt, apps/ и adb/
#
# java/ - исходник HavalColdBootAudio, из которого получен его smali в AdayoSettingsService.patch.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
KEY_DIR="${KEY_DIR:-$REPO_DIR/common/security}"
SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
TOOLS="${ANDROID_BUILD_TOOLS:-}"
EXPECTED_CERT="7fbae817b7db24642d8959c347b561c003c6cfde2cb10f909c932f21a4d6d804"

NAMES=(AdayoSettingsService SourceMngService)
ORIGINAL_SHA256=(
    e0c1b2b898de2706c51f7535c9f54f317b0ece256e8bcf9bdf9bd67541d35551
    31302ab42ed03e1c69cb36891612b139d0934477354dca181c26a4be73ac03f7
)
ADB_FILES=(adb.exe AdbWinApi.dll AdbWinUsbApi.dll)
ADB_SHA256=(
    b4a6b455702684652cccf7b46258b29e653538904359a58fd4931cf3ef286b3f
    c1d653030b4bde65d3e07e4d0b0979e17be56df1436cdd15528630f27808050d
    0710e894d9b40f71a670c13c694079d564c92c1279da382cfe4850983aaebe1b
)

fail() { printf 'ОШИБКА: %s\n' "$*" >&2; exit 1; }
sha() { shasum -a 256 "$1" | awk '{print $1}'; }

for tool in apktool java openssl shasum patch python3 zip; do
    command -v "$tool" >/dev/null || fail "Не найдена программа: $tool"
done
if [[ -z "$TOOLS" ]]; then
    for directory in "$SDK"/build-tools/*; do
        [[ ! -x "$directory/apksigner" || ! -x "$directory/zipalign" ]] || TOOLS="$directory"
    done
fi
[[ -x "$TOOLS/apksigner" && -x "$TOOLS/zipalign" ]] || fail "Укажите в ANDROID_BUILD_TOOLS папку build-tools из Android SDK"
[[ -f "$KEY_DIR/platform.pk8" && -f "$KEY_DIR/platform.x509.pem" ]] || fail "Не найден ключ подписи в $KEY_DIR"
certificate="$(openssl x509 -in "$KEY_DIR/platform.x509.pem" -noout -fingerprint -sha256 | sed 's/.*=//' | tr -d ':' | tr '[:upper:]' '[:lower:]')"
[[ "$certificate" == "$EXPECTED_CERT" ]] || fail "Сертификат не совпадает с платформенной подписью ГУ"

for i in 0 1; do
    original="$SCRIPT_DIR/original/${NAMES[$i]}.apk"
    [[ -f "$original" ]] || fail "Не найден стоковый APK: $original"
    [[ "$(sha "$original")" == "${ORIGINAL_SHA256[$i]}" ]] || fail "Неподдерживаемая версия стокового APK: $original"
done
for i in 0 1 2; do
    file="$SCRIPT_DIR/adb/${ADB_FILES[$i]}"
    [[ -f "$file" ]] || fail "Не найден файл adb для Windows: $file"
    [[ "$(sha "$file")" == "${ADB_SHA256[$i]}" ]] || fail "Неизвестная версия файла adb: $file"
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/bye-bye-dts-fixer.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$SCRIPT_DIR/apps"

for i in 0 1; do
    name="${NAMES[$i]}"
    original="$SCRIPT_DIR/original/$name.apk"
    printf '\n== %s\n' "$name"
    apktool d -r -f "$original" -o "$WORK/$name" >/dev/null
    patch --batch --fuzz=0 -p1 -d "$WORK/$name" < "$SCRIPT_DIR/$name.patch"
    apktool b "$WORK/$name" -o "$WORK/$name-rebuilt.apk" >/dev/null
    python3 -I - "$original" "$WORK/$name-rebuilt.apk" "$WORK/$name-unsigned.apk" <<'PY'
import sys
import zipfile

original_path, rebuilt_path, output_path = sys.argv[1:]
with zipfile.ZipFile(original_path) as original, zipfile.ZipFile(rebuilt_path) as rebuilt:
    dex = {n for n in rebuilt.namelist() if n.startswith("classes") and n.endswith(".dex")}
    if dex != {n for n in original.namelist() if n.startswith("classes") and n.endswith(".dex")}:
        sys.exit("dex files differ from the original APK")
    with zipfile.ZipFile(output_path, "w") as output:
        for entry in original.infolist():
            if entry.filename.upper().startswith("META-INF/"):
                continue
            data = rebuilt.read(entry.filename) if entry.filename in dex else original.read(entry)
            output.writestr(entry, data)
PY
    "$TOOLS/zipalign" -p -f 4 "$WORK/$name-unsigned.apk" "$WORK/$name-aligned.apk"
    "$TOOLS/apksigner" sign --key "$KEY_DIR/platform.pk8" --cert "$KEY_DIR/platform.x509.pem" \
        --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled false \
        --out "$WORK/$name.apk" "$WORK/$name-aligned.apk"
    "$TOOLS/zipalign" -c -p 4 "$WORK/$name.apk"
    "$TOOLS/apksigner" verify --print-certs "$WORK/$name.apk" | grep -q "SHA-256 digest: $EXPECTED_CERT" \
        || fail "Подпись $name.apk не проверилась"
    cp "$WORK/$name.apk" "$SCRIPT_DIR/apps/$name.apk"
    printf '%s  apps/%s.apk\n' "$(sha "$SCRIPT_DIR/apps/$name.apk")" "$name"
done

PACKAGE="$WORK/zip/bye-bye-dts-fixer"
mkdir -p "$PACKAGE/apps" "$PACKAGE/adb" "$SCRIPT_DIR/dist"
cp "$SCRIPT_DIR/bye-bye-dts-fixer.sh" "$SCRIPT_DIR/bye-bye-dts-fixer.bat" "$SCRIPT_DIR/install.txt" "$SCRIPT_DIR/dts_diag.sh" "$PACKAGE/"
chmod +x "$PACKAGE/bye-bye-dts-fixer.sh" "$PACKAGE/dts_diag.sh"
cp "$SCRIPT_DIR/apps/"*.apk "$PACKAGE/apps/"
for file in "${ADB_FILES[@]}"; do cp "$SCRIPT_DIR/adb/$file" "$PACKAGE/adb/"; done
rm -f "$SCRIPT_DIR/dist/bye-bye-dts-fixer.zip"
(cd "$WORK/zip" && zip -qr -X "$SCRIPT_DIR/dist/bye-bye-dts-fixer.zip" bye-bye-dts-fixer)
printf '\nГотово: %s\n' "$SCRIPT_DIR/dist/bye-bye-dts-fixer.zip"
