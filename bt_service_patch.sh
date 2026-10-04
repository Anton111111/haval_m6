#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADB="${ADB:-adb}"
PACKAGE="com.nforetek.bt.customer.service"
TARGET="/system/app/nFore_BT_UI_service/nFore_BT_UI_service.apk"
BACKUP_DIR="/data/local/tmp/haval-m6-bt-service-backup"
BACKUP="$BACKUP_DIR/original.apk"
BACKUP_HASH="$BACKUP_DIR/original.sha256"
STAGE="$BACKUP_DIR/staged.apk"
EXPECTED_SHA256="39e5da1778d795a4079957c127738c8003511cb8e149a1169177448d80a285df"
PREVIOUS_PATCH_SHA256="c405b7141b5d3fff9f3dd1aec3bfd80403819a85a0e25a3adff7fc65234fd7a8"
PREVIOUS_AUDIO_PATCH_SHA256="03ab615a813ec502b34666d7793d1b129733672e3c84d3e38b28516f53acc950"
EXPECTED_CERT="7fbae817b7db24642d8959c347b561c003c6cfde2cb10f909c932f21a4d6d804"
ACTION="${1:-status}"
APK="${2:-$SCRIPT_DIR/apps/nFore_BT_UI_service-aa.apk}"
WORK=""
DEVICE=""

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
adb_cmd() { "$ADB" -s "$DEVICE" "$@"; }
remote() { adb_cmd shell "$1" | tr -d '\r'; }
local_hash() { shasum -a 256 "$1" | awk '{print $1}'; }
remote_hash() {
    local digest
    digest="$(remote "sha256sum '$1'" | awk '{print $1}')"
    [[ "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "Cannot hash device file: $1"
    printf '%s\n' "$digest"
}
cleanup() {
    [[ -z "$WORK" ]] || rm -rf "$WORK"
}
trap cleanup EXIT

[[ "$ACTION" == install || "$ACTION" == rollback || "$ACTION" == status ]] || fail "Usage: $0 {install [APK]|rollback|status}"
[[ $# -le 2 && ( $# -lt 2 || "$ACTION" == install ) ]] || fail "Unexpected arguments"
command -v "$ADB" >/dev/null || fail "ADB not found"
command -v shasum >/dev/null || fail "shasum not found"
if [[ -n "${ANDROID_SERIAL:-}" ]]; then
    DEVICE="$ANDROID_SERIAL"
else
    devices="$("$ADB" devices | awk 'NR > 1 && $2 == "device" {print $1}')"
    [[ -n "$devices" ]] || fail "No authorized ADB device connected"
    [[ "$(printf '%s\n' "$devices" | wc -l | tr -d ' ')" == 1 ]] || fail "Multiple devices: set ANDROID_SERIAL"
    DEVICE="$devices"
fi
[[ "$(adb_cmd get-state)" == device ]] || fail "Device is not ready: $DEVICE"
printf 'Device: %s\nTarget: %s\nBackup: %s\n' "$DEVICE" "$TARGET" "$BACKUP"

validate_backup() {
    [[ "$(remote "test -f '$BACKUP' && test -f '$BACKUP_HASH' && echo yes")" == yes ]] || fail "Complete backup not found; nothing will be replaced"
    [[ "$(remote "cat '$BACKUP_HASH'")" == "$EXPECTED_SHA256" ]] || fail "Backup metadata belongs to a different APK"
    [[ "$(remote_hash "$BACKUP")" == "$EXPECTED_SHA256" ]] || fail "Backup is damaged or from a different firmware"
}

if [[ "$ACTION" == status ]]; then
    remote "pm path '$PACKAGE'"
    printf 'Installed APK SHA-256: %s\n' "$(remote_hash "$TARGET")"
    if [[ "$(remote "test -f '$BACKUP' && echo yes")" == yes ]]; then
        validate_backup
        printf 'Backup is valid. Rollback is available.\n'
    else
        printf 'No backup found (or it is not readable without adb root).\n'
    fi
    exit 0
fi

if [[ "$ACTION" == install ]]; then
    [[ -f "$APK" ]] || fail "Patched APK not found: $APK; run build_bt_service_patch.sh"
    SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
    TOOLS="${ANDROID_BUILD_TOOLS:-}"
    if [[ -z "$TOOLS" ]]; then
        for directory in "$SDK"/build-tools/*; do
            [[ ! -x "$directory/apksigner" || ! -x "$directory/zipalign" ]] || TOOLS="$directory"
        done
    fi
    [[ -x "$TOOLS/apksigner" && -x "$TOOLS/zipalign" && -x "$TOOLS/aapt" ]] || fail "Set ANDROID_BUILD_TOOLS to an SDK build-tools directory"
    signer="$("$TOOLS/apksigner" verify --print-certs "$APK")"
    certificate="$(printf '%s\n' "$signer" | awk '/Signer #1 certificate SHA-256 digest:/ {print $NF}')"
    [[ "$certificate" == "$EXPECTED_CERT" ]] || fail "APK signature does not match the platform certificate"
    badging="$("$TOOLS/aapt" dump badging "$APK")"
    [[ "$badging" == "package: name='$PACKAGE' versionCode='1' versionName='02.29.231007'"* ]] || fail "Wrong APK package/version"
    "$TOOLS/zipalign" -c -p 4 "$APK"
    DESIRED_SHA256="$(local_hash "$APK")"
else
    DESIRED_SHA256="$EXPECTED_SHA256"
fi

printf '\nThis replaces the Bluetooth service and reboots the head unit.\n'
printf 'Use only while parked. Keep ADB connected until checks complete.\n'
printf 'Type %s to continue: ' "$ACTION"
read -r confirmation
[[ "$confirmation" == "$ACTION" ]] || fail "Cancelled"

adb_cmd root
adb_cmd wait-for-device
[[ "$(remote 'id -u')" == 0 ]] || fail "adb root is required"
installed_path="$(remote "pm path '$PACKAGE'" || true)"
if [[ "$ACTION" == install || -n "$installed_path" ]]; then
    [[ "$installed_path" == "package:$TARGET" ]] || fail "Unexpected active APK path (possibly a /data/app update): $installed_path"
fi
current_hash="$(remote_hash "$TARGET")"

if [[ "$ACTION" == install ]]; then
    if [[ "$(remote "test -e '$BACKUP_DIR' && echo yes")" == yes ]]; then
        validate_backup
    else
        [[ "$current_hash" == "$EXPECTED_SHA256" ]] || fail "Unsupported installed APK; refusing to create a misleading backup"
        remote "mkdir -m 700 '$BACKUP_DIR'"
        remote "cp '$TARGET' '$BACKUP.tmp' && chmod 600 '$BACKUP.tmp'"
        [[ "$(remote_hash "$BACKUP.tmp")" == "$EXPECTED_SHA256" ]] || fail "Backup copy failed"
        remote "printf '%s\n' '$EXPECTED_SHA256' > '$BACKUP_HASH.tmp' && chmod 600 '$BACKUP_HASH.tmp' && mv '$BACKUP.tmp' '$BACKUP' && mv '$BACKUP_HASH.tmp' '$BACKUP_HASH'"
        validate_backup
    fi
    [[ "$current_hash" == "$EXPECTED_SHA256" || "$current_hash" == "$PREVIOUS_PATCH_SHA256" || "$current_hash" == "$PREVIOUS_AUDIO_PATCH_SHA256" || "$current_hash" == "$DESIRED_SHA256" ]] || fail "Installed APK has unexpected modifications; backup was preserved"
else
    validate_backup
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/haval-bt-install.XXXXXX")"
adb_cmd pull "$BACKUP" "$WORK/original.apk"
[[ "$(local_hash "$WORK/original.apk")" == "$EXPECTED_SHA256" ]] || fail "Laptop backup verification failed"
LOCAL_BACKUP="$SCRIPT_DIR/backups/bt-service/$DEVICE"
[[ "$DEVICE" =~ ^[A-Za-z0-9._:-]+$ ]] || fail "Unsupported device serial for local backup directory"
mkdir -p "$LOCAL_BACKUP"
if [[ -f "$LOCAL_BACKUP/original.apk" ]]; then
    [[ "$(local_hash "$LOCAL_BACKUP/original.apk")" == "$EXPECTED_SHA256" ]] || fail "Existing laptop backup differs; it was not overwritten"
else
    cp "$WORK/original.apk" "$LOCAL_BACKUP/original.apk"
fi
printf 'Verified original saved on device and laptop: %s\n' "$LOCAL_BACKUP/original.apk"

if [[ "$current_hash" == "$DESIRED_SHA256" ]]; then
    printf 'Requested APK is already installed. No replacement or reboot needed.\n'
    exit 0
fi

if [[ "$ACTION" == install ]]; then
    adb_cmd push "$APK" "$STAGE"
else
    remote "cp '$BACKUP' '$STAGE'"
fi
[[ "$(remote_hash "$STAGE")" == "$DESIRED_SHA256" ]] || fail "Staged APK checksum mismatch"
adb_cmd remount || fail "Remount failed; check verity and reboot requirements manually. Original was not replaced"
remote "command -v restorecon >/dev/null" || fail "restorecon is required; original was not replaced"
remote "test ! -e '$TARGET.aa-new'" || fail "Stale temporary APK exists: $TARGET.aa-new; inspect it before retrying"
remote "cp '$STAGE' '$TARGET.aa-new' && chown 0:0 '$TARGET.aa-new' && chmod 644 '$TARGET.aa-new' && restorecon '$TARGET.aa-new'"
[[ "$(remote_hash "$TARGET.aa-new")" == "$DESIRED_SHA256" ]] || fail "System staging checksum mismatch; original is intact"
remote "mv '$TARGET.aa-new' '$TARGET' && restorecon '$TARGET'"
[[ "$(remote_hash "$TARGET")" == "$DESIRED_SHA256" ]] || fail "Replacement verification failed; run rollback before rebooting"
remote "rm -f '$STAGE'"
printf 'Replacement verified. Rebooting; backup retained at %s\n' "$BACKUP"
adb_cmd reboot