#!/bin/bash
# Диагностика слёта DTS: журнал драйвера звукового процессора (AK7738) по сценариям.
# Автор: телеграм @Middlegear
# Соавтор: телеграм @TheManFromSaturn https://github.com/Anton111111
#
#   ./dts_diag.sh
#
# Скрипт по очереди предлагает сценарии (смена источника, кнопка MUTE, снятие mute
# громкостью, ответ голосового ассистента, свой сценарий). Перед каждым он очищает
# журналы на ГУ, говорит, что сделать, а после спрашивает, слетел ли DTS.
# Любой сценарий можно пропустить.
#
# Результат: папка diag/dts-<дата-время>/ рядом со скриптом:
#   info.txt                 - ГУ, прошивка, контрольные суммы установленных APK
#   summary.txt              - сценарии, ответы «слетел ли DTS» и сводка по журналу
#   NN-<сценарий>/dsp.txt    - строки драйвера DSP из журнала ядра
#   NN-<сценарий>/dmesg.txt  - журнал ядра целиком
#   NN-<сценарий>/logcat.txt - журнал Android целиком
# Что смотреть в dsp.txt: set_mute_mode (mute/снятие mute), set_audio_channel
# (смена канала), set_SRS_mode (режим DTS), set_digital_input_gain=22 и
# set_analog_input_gain=24 (патч вернул усиление после снятия mute).
# На ГУ ничего не устанавливается и не меняется, только очищаются журналы.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADB="${ADB:-adb}"
DRIVER_RE='###|srs_mode|ak7738|AK7738|audio_dsp'

fail() { printf '\nОШИБКА: %s\n' "$*" >&2; exit 1; }
adb_cmd() { "$ADB" -s "$DEVICE" "$@"; }
remote() { adb_cmd shell "$1" | tr -d '\r'; }
step() { printf '\n========== %s ==========\n' "$1"; }
read_key() {
    local key=""
    read -r -s -n 1 key </dev/tty || true
    printf '%s' "$key"
}
wait_key() {
    printf '\n>>> %s' "$1"
    read_key >/dev/null
    printf '\n'
}
count() { grep -c -E "$1" "$2" 2>/dev/null || true; }

command -v "$ADB" >/dev/null || fail "Не найден adb. Установите Android Platform Tools или укажите путь в переменной ADB"

printf 'Диагностика слёта DTS (bye-bye-dts-fixer)\nАвтор: телеграм @Middlegear\nСоавтор: телеграм @TheManFromSaturn https://github.com/Anton111111\n'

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
    for apk in "$SCRIPT_DIR/apps/AdayoSettingsService.apk" "$SCRIPT_DIR/apps/SourceMngService.apk"; do
        [[ -f "$apk" ]] && printf '%s  %s (патч рядом со скриптом)\n' "$(shasum -a 256 "$apk" | awk '{print $1}')" "apps/$(basename "$apk")"
    done
    printf 'Приложения DTS/ассистента:\n%s\n' "$(remote 'pm list packages' | grep -i -E 'dts|misha|voice' || true)"
} > "$OUT/info.txt"
printf 'Сценарий\tDTS слетел\tmute\tснятий mute\tсмен канала\tусиление 22/24\n' > "$OUT/summary.txt"

step "Подготовка"
cat <<'EOF'
1. Включите музыку с медиа (USB/флешка или плеер ГУ), обычная громкость.
2. Выберите сцену DTS, на которой бывает слёт (например «Театр»),
   и убедитесь, что DTS сейчас звучит нормально.
3. Дальше будет несколько сценариев. Перед каждым DTS должен звучать
   нормально: если он слетел на прошлом шаге, восстановите его сменой
   сцены на другую и обратно и только потом начинайте следующий.
EOF
printf '\nКакая сцена DTS выбрана? Напишите и нажмите Enter: '
read -r scene </dev/tty || scene=""
printf 'Сцена DTS: %s\n' "$scene" >> "$OUT/info.txt"

N=0
run_scenario() {
    local name="$1" title="$2" text="$3" key dir answer
    N=$((N + 1))
    dir="$OUT/$(printf '%02d' "$N")-$name"
    step "Сценарий $N: $title"
    printf '%s\n' "$text"
    printf '\n>>> Enter - начать запись, s - пропустить сценарий: '
    key="$(read_key)"
    printf '\n'
    if [[ "$key" == s || "$key" == S || "$key" == ы || "$key" == Ы ]]; then
        printf '%s\tпропущен\n' "$title" >> "$OUT/summary.txt"
        return
    fi
    adb_cmd shell 'dmesg -c > /dev/null' || fail "Не удалось очистить журнал ядра"
    adb_cmd logcat -c || true
    printf 'Запись идёт. Выполните действия выше.\n'
    wait_key "Когда закончили и звук снова играет (или подождали 10 секунд), нажмите любую клавишу"
    mkdir -p "$dir"
    remote 'dmesg' > "$dir/dmesg.txt"
    adb_cmd logcat -d -v threadtime > "$dir/logcat.txt" 2>/dev/null || true
    grep -E "$DRIVER_RE" "$dir/dmesg.txt" > "$dir/dsp.txt" || true
    answer=""
    while [[ -z "$answer" ]]; do
        printf '>>> DTS слетел? y - да, n - нет, ? - не понятно: '
        key="$(read_key)"
        printf '%s\n' "$key"
        case "$key" in
            y|Y|н|Н) answer="да" ;;
            n|N|т|Т) answer="нет" ;;
            '?'|',') answer="не понятно" ;;
        esac
    done
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$title" "$answer" \
        "$(count 'set_mute_mode\(\): 12mute_mode=[12] ' "$dir/dsp.txt")" \
        "$(count 'set_mute_mode\(\): 12mute_mode=0 ' "$dir/dsp.txt")" \
        "$(count 'set_audio_channel\(\): channel=' "$dir/dsp.txt")" \
        "$(count 'set_digital_input_gain\(\): digital_input_gain=22|set_analog_input_gain\(\): analog_input_gain=24' "$dir/dsp.txt")" >> "$OUT/summary.txt"
    printf 'Сохранено: %s (строк драйвера: %s)\n' "$dir" "$(wc -l < "$dir/dsp.txt" | tr -d ' ')"
    if [[ "$answer" == "да" ]]; then
        printf 'Перед следующим сценарием восстановите DTS сменой сцены на другую и обратно.\n'
    fi
}

run_scenario source "Смена источника" \
"Музыка с медиа играет, DTS звучит нормально.
1. Переключитесь на FM-радио, подождите 5 секунд.
2. Вернитесь на медиа, подождите 5 секунд и послушайте DTS."

run_scenario mute-key "Кнопка MUTE" \
"Музыка с медиа играет, DTS звучит нормально.
1. Нажмите физическую кнопку MUTE, подождите 5 секунд.
2. Нажмите MUTE ещё раз, подождите 5 секунд и послушайте DTS."

run_scenario mute-volume "MUTE и снятие громкостью" \
"Музыка с медиа играет, DTS звучит нормально.
1. Нажмите физическую кнопку MUTE, подождите 5 секунд.
2. Снимите mute поворотом громкости на одно деление вверх,
   подождите 5 секунд и послушайте DTS."

run_scenario assistant "Голосовой ассистент" \
"Музыка с медиа играет, DTS звучит нормально.
1. Вызовите голосового ассистента (Миша) и дайте команду, на которую он
   отвечает голосом, например «который час».
2. Дождитесь конца ответа и возврата музыки, подождите 5 секунд
   и послушайте DTS."

run_scenario assistant-fm "Голосовой ассистент на FM" \
"Включите FM-радио, DTS звучит нормально.
1. Вызовите голосового ассистента и дайте команду с голосовым ответом.
2. Дождитесь конца ответа и возврата радио, подождите 5 секунд
   и послушайте DTS."

run_scenario other "Свой сценарий" \
"Если DTS слетает в какой-то другой ситуации, повторите её сейчас.
Потом в сообщении опишите, что именно делали."

step "Готово"
column -t -s $'\t' "$OUT/summary.txt" 2>/dev/null || cat "$OUT/summary.txt"
cat <<EOF

Все файлы в папке:
  $OUT
Пришлите эту папку целиком (можно заархивировать) и напишите, что делали
в «своём сценарии», если он был.
EOF
