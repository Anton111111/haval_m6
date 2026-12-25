#!/bin/bash
# bye-bye-dts-fixer: установка и откат патча звука DTS (AdayoSettingsService + SourceMngService)
# одним действием, без DTSFixer.
# Автор: телеграм @Middlegear
# Соавтор: телеграм @TheManFromSaturn https://github.com/Anton111111
#
#   ./bye-bye-dts-fixer.sh             меню: выбрать действие номером
#   ./bye-bye-dts-fixer.sh status      показать, что стоит на ГУ
#   ./bye-bye-dts-fixer.sh install     установить патч (оба APK) и перезагрузить ГУ
#   ./bye-bye-dts-fixer.sh rollback    вернуть сохранённые ранее APK и перезагрузить ГУ
#
# install перед заменой сохраняет текущий APK, если на ГУ стоит не патченная версия:
# на ГУ (/data/local/tmp/haval-m6-<компонент>-backup) и на компьютере (backups/<компонент>/<серийник>).
# Если на ГУ уже стоит патч (этот или более ранняя сборка), сохранённая ранее копия не трогается.
# rollback возвращает сохранённые копии обоих APK.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADB="${ADB:-adb}"

printf 'bye-bye-dts-fixer: патч звука DTS для Haval M6 (Adayo 07.00)\nАвтор: телеграм @Middlegear\nСоавтор: телеграм @TheManFromSaturn https://github.com/Anton111111\n\n'

COMPONENTS=(settings sourcemng)
PACKAGES=(com.adayo.midware.settings com.adayo.service.sourcemngservice)
APK_NAMES=(AdayoSettingsService.apk SourceMngService.apk)
APK_DIR="$SCRIPT_DIR/apps"
STAGE_DIR=/data/local/tmp/haval-m6-staging

# Более ранние сборки патча (автора и предыдущие наши). Их не сохраняем как оригинал.
OLD_PATCHED_0="df3dddfde576321a420edceba6395aa4c8fa83b412d6daa8636424e5402262f8 4c926ef15911d50fc78042c613270d0035aa76ab29cbaf47ee0b407552915a10 b7521bd9ef2e5a7de4fb239404fc74e8f6ffbfef8c2e15f618d553cddcaf1071 198093a5dd988ada65ca0fcc98b39286082d531ae90f87b47c64c383726dd13e 475387949daf4d29431841278f85e25bd46ebc36d4f683d333f8f776a26e9ca6 e8bda56b98f1766ef4b41587890eed7cc3ff34254ed51d78eb8de07e75955119 d314a3d9a5aef355bb5956ee777bde61c25beb4554aa7f6df70c34dcc1820d28 6cd9e96c2e3c1cceeedf23fca311789d019793aa2fa3686d7c9465cc28710a4e"
OLD_PATCHED_1="26da0145268d3bd4bb90cdeeafbef818573a7506e6d79a9d358a379ab0cd107f 520a873fe9e28d8b0a44b95e0814dcaf5392fca500b65895d5b2d58e67ab5ef8 1187ca0045ed5fed497741842a64848850956d2a527068fe86d90e8f6af76215 c35efc99a0094ecc600ad0d64a799f7d5c0f17d4aa332ac6568a8dbabbc2361e 7c0e177b1e29679e2773ff2f844d3708c3d78f6e49cb88c0398a823aaa88b0c2 a09cddce12b1c41999c4bb504fe3fe6611d0139df602b07925b1711bc4158c15 47519cfe9b9281a55dcdb0ec99fcee5963b469dbb4a8532ef3fec55334160e54 b2f06e0c4f385031a1572593cbae04d0452f440d4370f0a98d7b1c3a1d152b42"

usage() {
    printf 'Использование: %s [status | install | rollback]\nБез аргумента откроется меню.\n' "$0" >&2
    exit 1
}

fail() { printf 'ОШИБКА: %s\n' "$*" >&2; exit 1; }
# Каждая команда adb печатается строкой "> adb ...", её вывод - строками "  | ...", ошибки - "  ! ...".
# Вывод (stdout) возвращается вызывающему как обычно, чтобы его можно было разобрать.
ADB_ERR="$(mktemp "${TMPDIR:-/tmp}/bye-bye-dts-fixer-adb.XXXXXX")"
trap 'rm -f "$ADB_ERR"' EXIT
run_adb() {
    local out rc=0
    printf '> adb %s\n' "$*" >&2
    out="$("$ADB" "$@" 2>"$ADB_ERR")" || rc=$?
    out="${out//$'\r'/}"
    [[ -z "$out" ]] || printf '%s\n' "$out" | sed 's/^/  | /' >&2
    [[ ! -s "$ADB_ERR" ]] || tr -d '\r' < "$ADB_ERR" | sed 's/^/  ! /' >&2
    [[ $rc -eq 0 ]] || printf '  (код выхода %d)\n' "$rc" >&2
    [[ -z "$out" ]] || printf '%s\n' "$out"
    return $rc
}
adb_cmd() { run_adb -s "$DEVICE" "$@"; }
remote() { adb_cmd shell "$1" | tr -d '\r'; }
local_hash() { shasum -a 256 "$1" | awk '{print $1}'; }
remote_hash() {
    local digest
    digest="$(remote "sha256sum '$1'" | awk '{print $1}')"
    [[ "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "Не удалось посчитать контрольную сумму файла на ГУ: $1"
    printf '%s\n' "$digest"
}
remote_exists() { [[ "$(remote "if test -e '$1'; then echo yes; fi")" == yes ]]; }

# Выбор ГУ: из ANDROID_SERIAL, единственное подключённое или номер из списка.
choose_device() {
    local list=() line n i model
    if [[ -n "${ANDROID_SERIAL:-}" ]]; then
        DEVICE="$ANDROID_SERIAL"
        return 0
    fi
    while read -r line; do
        [[ -n "$line" ]] && list+=("$line")
    done < <(run_adb devices | awk 'NR > 1 && $2 == "device" {print $1}')
    [[ ${#list[@]} -gt 0 ]] || fail "ГУ не найдено. Проверьте кабель и что ADB включён на ГУ"
    if [[ ${#list[@]} -eq 1 ]]; then
        DEVICE="${list[0]}"
        return 0
    fi
    printf 'Подключено несколько устройств:\n'
    for i in "${!list[@]}"; do
        model="$(run_adb -s "${list[$i]}" shell getprop ro.product.model || true)"
        printf '  %d. %s %s\n' "$((i + 1))" "${list[$i]}" "$model"
    done
    printf 'Номер устройства: '
    read -r n || fail "Отменено"
    [[ "$n" =~ ^[0-9]+$ && "$n" -ge 1 && "$n" -le ${#list[@]} ]] || fail "Нет устройства с номером '$n'"
    DEVICE="${list[$((n - 1))]}"
}

# Одно действие: status, install или rollback. При ошибке fail завершает его через exit,
# поэтому в меню действие запускается в подоболочке.
run_action() {
    ACTION="$1"
    command -v "$ADB" >/dev/null || fail "Не найден adb. Установите Android Platform Tools или укажите путь в переменной ADB"
    command -v shasum >/dev/null || fail "Не найдена программа shasum"

    PATCH_HASHES=()
    for c in 0 1; do
        file="$APK_DIR/${APK_NAMES[$c]}"
        [[ -f "$file" ]] || fail "Не найден файл патча: $file"
        PATCH_HASHES[$c]="$(local_hash "$file")"
    done

    choose_device
    [[ "$DEVICE" =~ ^[A-Za-z0-9._:-]+$ ]] || fail "Неподдерживаемый серийный номер устройства: $DEVICE"
    [[ "$(adb_cmd get-state)" == device ]] || fail "Устройство не готово: $DEVICE"

    adb_cmd root >/dev/null
    adb_cmd wait-for-device
    [[ "$(remote 'id -u')" == 0 ]] || fail "Нужны права root (adb root не сработал)"
    printf 'Устройство: %s\n' "$DEVICE"

    # Состояние компонента по хешу: current (этот патч), old (ранняя сборка патча), stock (не патченный).
    state_of() {
        local c="$1" h="$2" old
        if [[ "$h" == "${PATCH_HASHES[$c]}" ]]; then printf 'current'; return; fi
        if [[ "$c" == 0 ]]; then old="$OLD_PATCHED_0"; else old="$OLD_PATCHED_1"; fi
        if [[ " $old " == *" $h "* ]]; then printf 'old'; else printf 'stock'; fi
    }
    state_text() {
        case "$1" in
            current) printf 'патч установлен' ;;
            old) printf 'стоит более ранняя сборка патча' ;;
            *) printf 'без патча' ;;
        esac
    }

    TARGETS=(); CURRENT=(); STATE=(); BACKUP_DIRS=(); LOCAL_DIRS=()
    for c in 0 1; do
        # Активный APK должен лежать в /system: обновление в /data/app не может загрузить системные .so.
        active="$(remote "pm path '${PACKAGES[$c]}'" | head -n 1)"
        active="${active#package:}"
        if [[ "$active" == /data/* ]]; then
            fail "${PACKAGES[$c]} установлен как обычное приложение ($active). Сначала удалите обновление: adb shell pm uninstall ${PACKAGES[$c]}"
        fi
        [[ "$active" == /system/* && "$active" == *.apk ]] || fail "Неожиданный путь APK для ${PACKAGES[$c]}: '$active'"
        TARGETS[$c]="$active"
        CURRENT[$c]="$(remote_hash "$active")"
        BACKUP_DIRS[$c]="/data/local/tmp/haval-m6-${COMPONENTS[$c]}-backup"
        LOCAL_DIRS[$c]="$SCRIPT_DIR/backups/${COMPONENTS[$c]}/${DEVICE//:/_}"
        STATE[$c]="$(state_of "$c" "${CURRENT[$c]}")"
        printf '%-10s %s: %s\n' "${COMPONENTS[$c]}" "$active" "$(state_text "${STATE[$c]}")"
    done

    # Резервная копия на ГУ цела: файл совпадает с записанным хешем и относится к этому пути.
    backup_valid() {
        local d="${BACKUP_DIRS[$1]}"
        remote_exists "$d/backup.apk" && remote_exists "$d/backup.sha256" && remote_exists "$d/backup.path" || return 1
        [[ "$(remote "cat '$d/backup.path'")" == "${TARGETS[$1]}" ]] || return 1
        [[ "$(remote_hash "$d/backup.apk")" == "$(remote "cat '$d/backup.sha256'")" ]]
    }
    laptop_latest() {
        local f="${LOCAL_DIRS[$1]}/latest.sha256"
        [[ -f "$f" ]] && cat "$f" || true
    }

    if [[ "$ACTION" == status ]]; then
        for c in 0 1; do
            if backup_valid "$c"; then
                printf '%-10s копия для отката на ГУ: есть\n' "${COMPONENTS[$c]}"
            else
                printf '%-10s копия для отката на ГУ: нет\n' "${COMPONENTS[$c]}"
            fi
            latest="$(laptop_latest "$c")"
            [[ -z "$latest" ]] || printf '%-10s копия для отката на компьютере: %s/%s.apk\n' "${COMPONENTS[$c]}" "${LOCAL_DIRS[$c]}" "$latest"
        done
        return 0
    fi

    # DESIRED: хеш файла, который должен оказаться в системе; SOURCE: откуда его взять.
    DESIRED=(); SOURCE=(); CHANGE=()
    for c in 0 1; do
        if [[ "$ACTION" == install ]]; then
            DESIRED[$c]="${PATCH_HASHES[$c]}"
            SOURCE[$c]="patch"
        elif backup_valid "$c"; then
            DESIRED[$c]="$(remote "cat '${BACKUP_DIRS[$c]}/backup.sha256'")"
            SOURCE[$c]="device-backup"
        else
            latest="$(laptop_latest "$c")"
            [[ -n "$latest" ]] || fail "Нет копии ${COMPONENTS[$c]} ни на ГУ, ни на компьютере. Ничего не изменено"
            [[ "$(local_hash "${LOCAL_DIRS[$c]}/$latest.apk")" == "$latest" ]] || fail "Копия ${COMPONENTS[$c]} на компьютере повреждена. Ничего не изменено"
            DESIRED[$c]="$latest"
            SOURCE[$c]="laptop-backup"
        fi
        if [[ "${CURRENT[$c]}" == "${DESIRED[$c]}" ]]; then CHANGE[$c]=no; else CHANGE[$c]=yes; fi
    done
    if [[ "${CHANGE[0]}" == no && "${CHANGE[1]}" == no ]]; then
        if [[ "$ACTION" == install ]]; then
            printf 'Патч уже установлен. Ничего не меняю.\n'
        else
            printf 'На ГУ уже стоят сохранённые APK. Ничего не меняю.\n'
        fi
        return 0
    fi
    if [[ "$ACTION" == install ]]; then
        for c in 0 1; do
            if [[ "${CHANGE[$c]}" == yes && "${STATE[$c]}" != stock ]] && ! backup_valid "$c" && [[ -z "$(laptop_latest "$c")" ]]; then
                printf 'ВНИМАНИЕ: на ГУ уже стоит патч %s, а копии оригинала нет ни на ГУ, ни на компьютере. Откатить потом будет нечем.\n' "${COMPONENTS[$c]}"
            fi
        done
    fi

    printf '\n'
    if [[ "$ACTION" == install ]]; then
        printf 'Будет установлен патч звука DTS (оба APK), затем ГУ перезагрузится.\n'
        printf 'Текущие не патченные APK будут сохранены для отката.\n'
    else
        printf 'Будут возвращены сохранённые APK, затем ГУ перезагрузится.\n'
    fi
    printf 'Выполняйте только на стоянке. Не отключайте кабель до сообщения о перезагрузке.\n'
    printf 'Для продолжения введите y и нажмите Enter: '
    read -r confirmation
    [[ "$confirmation" == y || "$confirmation" == Y ]] || fail "Отменено"

    # 1. Резервные копии не патченных APK (только при установке).
    if [[ "$ACTION" == install ]]; then
        for c in 0 1; do
            [[ "${CHANGE[$c]}" == yes && "${STATE[$c]}" == stock ]] || continue
            d="${BACKUP_DIRS[$c]}"; h="${CURRENT[$c]}"; l="${LOCAL_DIRS[$c]}"
            remote "mkdir -p -m 700 '$d'"
            remote "cp '${TARGETS[$c]}' '$d/backup.apk.tmp' && chmod 600 '$d/backup.apk.tmp'"
            [[ "$(remote_hash "$d/backup.apk.tmp")" == "$h" ]] || fail "Не удалось сохранить копию ${COMPONENTS[$c]} на ГУ. Ничего не заменено"
            remote "printf '%s\n' '$h' > '$d/backup.sha256' && printf '%s\n' '${TARGETS[$c]}' > '$d/backup.path' && mv '$d/backup.apk.tmp' '$d/backup.apk'"
            backup_valid "$c" || fail "Копия ${COMPONENTS[$c]} на ГУ не прошла проверку. Ничего не заменено"
            mkdir -p "$l"
            if [[ ! -f "$l/$h.apk" ]]; then
                adb_cmd pull "$d/backup.apk" "$l/$h.apk.tmp" >/dev/null
                [[ "$(local_hash "$l/$h.apk.tmp")" == "$h" ]] || fail "Не удалось сохранить копию ${COMPONENTS[$c]} на компьютер. Ничего не заменено"
                mv "$l/$h.apk.tmp" "$l/$h.apk"
            fi
            printf '%s\n' "$h" > "$l/latest.sha256"
            printf 'Копия %s сохранена: %s и %s/%s.apk\n' "${COMPONENTS[$c]}" "$d/backup.apk" "$l" "$h"
        done
    fi

    # 2. Подготовка файлов на ГУ во временной папке.
    for c in 0 1; do
        [[ "${CHANGE[$c]}" == yes ]] || continue
        s="$STAGE_DIR/${COMPONENTS[$c]}.apk"
        remote "mkdir -p -m 700 '$STAGE_DIR'"
        case "${SOURCE[$c]}" in
            patch) adb_cmd push "$APK_DIR/${APK_NAMES[$c]}" "$s" >/dev/null ;;
            device-backup) remote "cp '${BACKUP_DIRS[$c]}/backup.apk' '$s'" ;;
            laptop-backup) adb_cmd push "${LOCAL_DIRS[$c]}/${DESIRED[$c]}.apk" "$s" >/dev/null ;;
        esac
        [[ "$(remote_hash "$s")" == "${DESIRED[$c]}" ]] || fail "Файл ${COMPONENTS[$c]} скопировался на ГУ с ошибкой. Ничего не заменено"
    done

    # 3. Замена в /system.
    adb_cmd remount >/dev/null || fail "Не удалось открыть /system для записи (remount). Ничего не заменено"
    remote "command -v restorecon >/dev/null" || fail "На ГУ нет restorecon. Ничего не заменено"
    for c in 0 1; do
        [[ "${CHANGE[$c]}" == yes ]] || continue
        remote "test ! -e '${TARGETS[$c]}.new'" || fail "Остался временный файл ${TARGETS[$c]}.new от прерванной установки. Ничего не заменено"
    done
    for c in 0 1; do
        [[ "${CHANGE[$c]}" == yes ]] || continue
        t="${TARGETS[$c]}"; s="$STAGE_DIR/${COMPONENTS[$c]}.apk"
        remote "cp '$s' '$t.new' && chown 0:0 '$t.new' && chmod 644 '$t.new' && restorecon '$t.new'"
        [[ "$(remote_hash "$t.new")" == "${DESIRED[$c]}" ]] || fail "Ошибка записи ${COMPONENTS[$c]} в /system. НЕ перезагружайте ГУ, выполните откат"
        remote "mv '$t.new' '$t' && restorecon '$t'"
        [[ "$(remote_hash "$t")" == "${DESIRED[$c]}" ]] || fail "Проверка ${COMPONENTS[$c]} после замены не прошла. НЕ перезагружайте ГУ, выполните откат"
        remote "rm -f '$s'"
        printf '%s заменён и проверен.\n' "${COMPONENTS[$c]}"
    done
    printf 'Перезагружаю ГУ.\n'
    adb_cmd reboot
}

# Запуск одного действия из меню: ошибка не закрывает меню.
menu_run() {
    local rc
    set +e
    ( set -e; run_action "$1" )
    rc=$?
    set -e
    [[ $rc -eq 0 ]] || printf '\nДействие не выполнено.\n'
    printf '\nНажмите Enter, чтобы вернуться в меню... '
    read -r _ || exit 0
}

menu() {
    local choice
    while true; do
        printf '\n==============================================\n'
        printf ' Выберите действие\n'
        printf '==============================================\n'
        printf '  1. Проверить состояние (ничего не меняет)\n'
        printf '  2. Установить патч\n'
        printf '  3. Откатить патч (вернуть сохранённые APK)\n'
        printf '  0. Выход\n\n'
        printf 'Номер: '
        read -r choice || exit 0
        choice="${choice// /}"
        case "$choice" in
            1) menu_run status ;;
            2) menu_run install ;;
            3) menu_run rollback ;;
            0|q|Q|'') exit 0 ;;
            *) printf 'Нет пункта %s.\n' "$choice" ;;
        esac
    done
}

case $# in
    0) menu ;;
    1)
        case "$1" in
            status|install|rollback) run_action "$1" ;;
            *) usage ;;
        esac
        ;;
    *) usage ;;
esac
