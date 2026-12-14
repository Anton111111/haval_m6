#!/bin/bash
# Сбор журнала ядра (драйвер DSP AK7738) при слёте DTS и при его восстановлении.
# Автор: телеграм @Middlegear
# Соавтор: телеграм @TheManFromSaturn https://github.com/Anton111111
#
#   ./dts_diag.sh
#
# Этап 1 (switch): переключение медиа -> FM -> медиа, после которого DTS слетает.
# Этап 2 (fix):    восстановление DTS (DTSFixer или смена сцены).
# Результат: папка diag/dts-<дата-время>/ рядом со скриптом:
#   switch.txt, fix.txt                  - строки драйвера DSP из журнала ядра
#   switch_dmesg.txt, fix_dmesg.txt      - журнал ядра целиком
#   switch_logcat.txt, fix_logcat.txt    - журнал Android целиком
#   info.txt                             - сведения о ГУ и установленных APK
# На ГУ ничего не устанавливается и не меняется, только очищаются журналы перед записью.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADB="${ADB:-adb}"
DRIVER_RE='###|srs_mode|ak7738|AK7738|audio_dsp'

fail() { printf '\nОШИБКА: %s\n' "$*" >&2; exit 1; }
adb_cmd() { "$ADB" -s "$DEVICE" "$@"; }
remote() { adb_cmd shell "$1" | tr -d '\r'; }
wait_key() {
    printf '\n>>> %s' "$1"
    read -r -s -n 1 </dev/tty || true
    printf '\n'
}
step() { printf '\n========== %s ==========\n' "$1"; }

command -v "$ADB" >/dev/null || fail "Не найден adb. Установите Android Platform Tools или укажите путь в переменной ADB"

if [[ -n "${ANDROID_SERIAL:-}" ]]; then
    DEVICE="$ANDROID_SERIAL"
else
    devices="$("$ADB" devices | awk 'NR > 1 && $2 == "device" {print $1}')"
    [[ -n "$devices" ]] || fail "ГУ не найдено. Проверьте кабель и что ADB включён на ГУ"
    [[ "$(printf '%s\n' "$devices" | wc -l | tr -d ' ')" == 1 ]] || fail "Подключено несколько устройств. Укажите нужное в переменной ANDROID_SERIAL"
    DEVICE="$devices"
fi
[[ "$DEVICE" =~ ^[A-Za-z0-9._:-]+$ ]] || fail "Неподдерживаемый серийный номер устройства: $DEVICE"
[[ "$(adb_cmd get-state)" == device ]] || fail "Устройство не готово: $DEVICE"

adb_cmd root >/dev/null 2>&1 || true
adb_cmd wait-for-device
[[ "$(remote 'id -u')" == 0 ]] || fail "Нужны права root (adb root не сработал), без них журнал ядра недоступен"
[[ -n "$(remote 'dmesg | tail -n 1')" ]] || fail "Журнал ядра (dmesg) пуст или недоступен"

OUT="$SCRIPT_DIR/diag/dts-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
printf 'Устройство: %s\nРезультаты: %s\n' "$DEVICE" "$OUT"

{
    printf 'Дата: %s\nУстройство: %s\n' "$(date)" "$DEVICE"
    printf 'Сборка: %s\n' "$(remote 'getprop ro.build.display.id')"
    for p in /system/app/AdayoSettingsService/AdayoSettingsService.apk \
             /system/app/SourceMngService/SourceMngService.apk; do
        printf '%s  %s\n' "$(remote "sha256sum '$p' 2>/dev/null" | awk '{print $1}')" "$p"
    done
    printf 'DTSFixer: %s\n' "$(remote 'pm list packages com.anton111111.dtsfixer')"
} > "$OUT/info.txt"

start_capture() {
    adb_cmd shell 'dmesg -c > /dev/null' || fail "Не удалось очистить журнал ядра"
    adb_cmd logcat -c || true
}

save_capture() {
    local name="$1"
    remote 'dmesg' > "$OUT/${name}_dmesg.txt"
    adb_cmd logcat -d -v threadtime > "$OUT/${name}_logcat.txt" 2>/dev/null || true
    grep -E "$DRIVER_RE" "$OUT/${name}_dmesg.txt" > "$OUT/$name.txt" || true
    printf 'Сохранено: %s (строк драйвера: %s)\n' "$OUT/$name.txt" "$(wc -l < "$OUT/$name.txt" | tr -d ' ')"
}

step "Подготовка"
cat <<'EOF'
1. Включите на ГУ музыку с медиа (USB/флешка), громкость обычная.
2. Выберите нужную сцену DTS (например «Театр») и убедитесь, что DTS сейчас
   звучит нормально. Если нет, восстановите его привычным способом.
3. Запомните, какая сцена выбрана: её нужно указать вместе с результатами.
EOF
wait_key "Когда медиа играет и DTS звучит нормально, нажмите любую клавишу, чтобы начать запись этапа 1"

step "Этап 1 из 2: слёт DTS (switch.txt)"
start_capture
cat <<'EOF'
Запись идёт. Сделайте на ГУ:
1. Переключитесь с медиа на FM-радио.
2. Подождите 5 секунд.
3. Вернитесь на медиа.
4. Подождите 5 секунд и убедитесь, что DTS слетел.
   Если DTS не слетел, повторите шаги 1-3 ещё раз.
Ничего больше не переключайте и DTS пока не восстанавливайте.
EOF
wait_key "Когда DTS слетел, нажмите любую клавишу, чтобы сохранить switch.txt и перейти к этапу 2"
save_capture switch

step "Этап 2 из 2: восстановление DTS (fix.txt)"
start_capture
cat <<'EOF'
Запись идёт. Сделайте на ГУ:
1. Не переключая источник (медиа продолжает играть), восстановите DTS
   тем способом, который обычно помогает: DTSFixer или смена сцены DTS
   на другую и обратно.
2. Подождите 5 секунд и убедитесь, что DTS снова звучит нормально.
Больше ничего не переключайте.
EOF
wait_key "Когда DTS восстановился, нажмите любую клавишу, чтобы сохранить fix.txt и закончить"
save_capture fix

step "Готово"
cat <<EOF
Все файлы в папке:
  $OUT
Пришлите эту папку целиком и напишите:
  - какая сцена DTS была выбрана;
  - каким способом восстанавливали DTS на этапе 2;
  - слетел ли DTS на этапе 1 с первого раза.
EOF
