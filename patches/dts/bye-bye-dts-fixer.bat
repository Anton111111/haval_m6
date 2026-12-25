@echo off
rem bye-bye-dts-fixer: DTS audio patch (AdayoSettingsService + SourceMngService),
rem install and roll back both APKs at once, no DTSFixer needed.
rem Author: Telegram @Middlegear
rem Co-author: Telegram @TheManFromSaturn https://github.com/Anton111111
rem
rem   bye-bye-dts-fixer.bat           menu: pick an action by number (also on double-click)
rem   bye-bye-dts-fixer.bat status
rem   bye-bye-dts-fixer.bat install
rem   bye-bye-dts-fixer.bat rollback
rem
rem install saves the current APK first if it is unpatched: on the head unit and in backups\
rem next to this script. If a patch (this or an earlier build) is installed, the earlier backup
rem is kept. rollback restores the saved copies. File is UTF-8: messages are Russian,
rem the console is switched to code page 65001 and restored on exit.
setlocal EnableExtensions
set "SCRIPT_DIR=%~dp0"
set "SELF=%~nx0"
set "OLDCP="
for /f "tokens=2 delims=:" %%a in ('chcp') do set "OLDCP=%%a"
set "OLDCP=%OLDCP: =%"
set "OLDCP=%OLDCP:.=%"
chcp 65001 >nul
set "ADB_OUT=%TEMP%\bye-bye-dts-fixer-adb-out.txt"
set "ADB_ERR=%TEMP%\bye-bye-dts-fixer-adb-err.txt"
call :main %*
set "RC=%ERRORLEVEL%"
del "%ADB_OUT%" "%ADB_ERR%" >nul 2>&1
if defined OLDCP chcp %OLDCP% >nul
exit /b %RC%

:main
setlocal EnableDelayedExpansion
echo bye-bye-dts-fixer: патч звука DTS для Haval M6 (Adayo 07.00)
echo Автор: телеграм @Middlegear
echo Соавтор: телеграм @TheManFromSaturn https://github.com/Anton111111
echo.
if "%~1"=="" goto menu
if not "%~2"=="" goto usage
if /i not "%~1"=="status" if /i not "%~1"=="install" if /i not "%~1"=="rollback" goto usage
call :run %~1
exit /b

rem ======================= Menu =======================

:menu
echo.
echo ==============================================
echo  Выберите действие
echo ==============================================
echo   1. Проверить состояние (ничего не меняет)
echo   2. Установить патч
echo   3. Откатить патч (вернуть сохранённые APK)
echo   0. Выход
echo.
set "CHOICE="
set /p "CHOICE=Номер: "
if not defined CHOICE exit /b 0
set "CHOICE=!CHOICE: =!"
if "!CHOICE!"=="0" exit /b 0
if "!CHOICE!"=="1" call :menu_run status & goto menu
if "!CHOICE!"=="2" call :menu_run install & goto menu
if "!CHOICE!"=="3" call :menu_run rollback & goto menu
echo Нет пункта !CHOICE!.
goto menu

rem One action from the menu: an error does not close the window
:menu_run
call :run %1
if errorlevel 1 (
    echo.
    echo Действие не выполнено.
)
echo.
set "DUMMY="
set /p "DUMMY=Нажмите Enter, чтобы вернуться в меню... "
exit /b 0

rem ======================= One action: status, install or rollback =======================

:run
setlocal EnableDelayedExpansion
rem adb: from the ADB variable (path to adb.exe), else adb\adb.exe next to this script, else from PATH
set "ADB_EXE="
set "ADB_PATH="
if defined ADB set "ADB_PATH=!ADB:"=!"
if defined ADB_PATH if exist "!ADB_PATH!" if not exist "!ADB_PATH!\*" for %%F in ("!ADB_PATH!") do set "ADB_EXE=%%~fF"
if not defined ADB if exist "!SCRIPT_DIR!adb\adb.exe" set "ADB_EXE=!SCRIPT_DIR!adb\adb.exe"
if defined ADB_EXE for %%F in ("!ADB_EXE!") do set "PATH=%%~dpF;!PATH!"
if defined ADB_EXE set "ADB=adb"
if not defined ADB set "ADB=adb"
set "ACTION=%~1"

set "APK_DIR=!SCRIPT_DIR!apps"
set "STAGE_DIR=/data/local/tmp/haval-m6-staging"
set "COMP_0=settings"
set "PKG_0=com.adayo.midware.settings"
set "APKNAME_0=AdayoSettingsService.apk"
set "COMP_1=sourcemng"
set "PKG_1=com.adayo.service.sourcemngservice"
set "APKNAME_1=SourceMngService.apk"
rem Earlier patch builds (author's and ours): never saved as the original
set "OLD_0= df3dddfde576321a420edceba6395aa4c8fa83b412d6daa8636424e5402262f8 4c926ef15911d50fc78042c613270d0035aa76ab29cbaf47ee0b407552915a10 b7521bd9ef2e5a7de4fb239404fc74e8f6ffbfef8c2e15f618d553cddcaf1071 198093a5dd988ada65ca0fcc98b39286082d531ae90f87b47c64c383726dd13e 475387949daf4d29431841278f85e25bd46ebc36d4f683d333f8f776a26e9ca6 e8bda56b98f1766ef4b41587890eed7cc3ff34254ed51d78eb8de07e75955119 d314a3d9a5aef355bb5956ee777bde61c25beb4554aa7f6df70c34dcc1820d28 6cd9e96c2e3c1cceeedf23fca311789d019793aa2fa3686d7c9465cc28710a4e "
set "OLD_1= 26da0145268d3bd4bb90cdeeafbef818573a7506e6d79a9d358a379ab0cd107f 520a873fe9e28d8b0a44b95e0814dcaf5392fca500b65895d5b2d58e67ab5ef8 1187ca0045ed5fed497741842a64848850956d2a527068fe86d90e8f6af76215 c35efc99a0094ecc600ad0d64a799f7d5c0f17d4aa332ac6568a8dbabbc2361e 7c0e177b1e29679e2773ff2f844d3708c3d78f6e49cb88c0398a823aaa88b0c2 a09cddce12b1c41999c4bb504fe3fe6611d0139df602b07925b1711bc4158c15 47519cfe9b9281a55dcdb0ec99fcee5963b469dbb4a8532ef3fec55334160e54 b2f06e0c4f385031a1572593cbae04d0452f440d4370f0a98d7b1c3a1d152b42 "

where %ADB% >nul 2>&1 || (call :fail "Не найден adb. Должна быть папка adb рядом со скриптом, или установите Android Platform Tools, или укажите путь к adb.exe в переменной ADB" & exit /b 1)
where certutil >nul 2>&1 || (call :fail "Не найдена программа certutil" & exit /b 1)

for %%c in (0 1) do (
    set "PFILE=!APK_DIR!\!APKNAME_%%c!"
    if not exist "!PFILE!" call :fail "Не найден файл патча: !PFILE!" & exit /b 1
    call :local_hash PHASH_%%c "!PFILE!"
)

rem --- Device ---
if defined ANDROID_SERIAL (
    set "DEVICE=%ANDROID_SERIAL%"
) else (
    set "DEVICE="
    set /a DEVICE_COUNT=0
    call :adb devices
    for /f "usebackq skip=1 tokens=1,2" %%a in ("!ADB_OUT!") do (
        if "%%b"=="device" (
            set /a DEVICE_COUNT+=1
            set "DEVICE=%%a"
            set "DEV_!DEVICE_COUNT!=%%a"
        )
    )
    if !DEVICE_COUNT! EQU 0 call :fail "ГУ не найдено. Проверьте кабель и что ADB включён на ГУ" & exit /b 1
    if !DEVICE_COUNT! GTR 1 call :choose_device || exit /b 1
)
call :adb -s %DEVICE% root
call :adb -s %DEVICE% wait-for-device
call :remote_line UID "id -u"
if not "!UID!"=="0" call :fail "Нужны права root, adb root не сработал" & exit /b 1
echo Устройство: %DEVICE%

for %%c in (0 1) do (
    call :inspect %%c || exit /b 1
)

if /i "%ACTION%"=="status" (
    for %%c in (0 1) do (
        call :backup_valid %%c
        if "!BACKUP_OK!"=="yes" (echo !COMP_%%c! копия для отката на ГУ: есть) else (echo !COMP_%%c! копия для отката на ГУ: нет)
        call :read_latest LATEST %%c
        if defined LATEST echo !COMP_%%c! копия для отката на компьютере: !LDIR_%%c!\!LATEST!.apk
    )
    exit /b 0
)

rem --- What to put on each component: DESIRED_n (hash) and SOURCE_n ---
for %%c in (0 1) do (
    call :plan %%c || exit /b 1
)
if "!CHANGE_0!!CHANGE_1!"=="nono" (
    if /i "%ACTION%"=="install" (echo Патч уже установлен. Ничего не меняю.) else (echo На ГУ уже стоят сохранённые APK. Ничего не меняю.)
    exit /b 0
)
if /i "%ACTION%"=="install" for %%c in (0 1) do (
    if "!CHANGE_%%c!"=="yes" if not "!STATE_%%c!"=="stock" (
        call :backup_valid %%c
        call :read_latest LATEST %%c
        if not "!BACKUP_OK!"=="yes" if not defined LATEST echo ВНИМАНИЕ: на ГУ уже стоит патч !COMP_%%c!, а копии оригинала нет ни на ГУ, ни на компьютере. Откатить потом будет нечем.
    )
)

echo.
if /i "%ACTION%"=="install" (
    echo Будет установлен патч звука DTS, оба APK, затем ГУ перезагрузится.
    echo Текущие не патченные APK будут сохранены для отката.
) else (
    echo Будут возвращены сохранённые APK, затем ГУ перезагрузится.
)
echo Выполняйте только на стоянке. Не отключайте кабель до сообщения о перезагрузке.
set "CONFIRMATION="
set /p "CONFIRMATION=Для продолжения введите y и нажмите Enter: "
if /i not "!CONFIRMATION!"=="y" call :fail "Отменено" & exit /b 1

rem 1. Backups of unpatched APKs (install only)
if /i "%ACTION%"=="install" for %%c in (0 1) do (
    if "!CHANGE_%%c!"=="yes" if "!STATE_%%c!"=="stock" (
        call :make_backup %%c || exit /b 1
    )
)

rem 2. Stage files in a temporary folder on the device
for %%c in (0 1) do (
    if "!CHANGE_%%c!"=="yes" (
        call :stage %%c || exit /b 1
    )
)

rem 3. Replace in /system
call :adb -s %DEVICE% remount || (call :fail "Не удалось открыть /system для записи, remount. Ничего не заменено" & exit /b 1)
call :remote_exists HAS_RESTORECON "/system/bin/restorecon"
if not "!HAS_RESTORECON!"=="yes" call :fail "На ГУ нет restorecon. Ничего не заменено" & exit /b 1
for %%c in (0 1) do (
    if "!CHANGE_%%c!"=="yes" (
        call :remote_exists STALE "!TARGET_%%c!.new"
        if "!STALE!"=="yes" call :fail "Остался временный файл !TARGET_%%c!.new от прерванной установки. Ничего не заменено" & exit /b 1
    )
)
for %%c in (0 1) do (
    if "!CHANGE_%%c!"=="yes" (
        call :replace %%c || exit /b 1
    )
)
echo Перезагружаю ГУ.
call :adb -s %DEVICE% reboot
exit /b 0

rem ======================= Subroutines =======================

:usage
echo Использование: %SELF% [status ^| install ^| rollback]
echo Без аргумента откроется меню.
exit /b 1

rem Several devices connected: list them and let the user pick one -> DEVICE
:choose_device
echo Подключено несколько устройств:
for /l %%i in (1,1,!DEVICE_COUNT!) do call :print_device %%i
set "DEV_N="
set /p "DEV_N=Номер устройства: "
if not defined DEV_N call :fail "Отменено" & exit /b 1
set "DEVICE="
for /l %%i in (1,1,!DEVICE_COUNT!) do if "!DEV_N!"=="%%i" set "DEVICE=!DEV_%%i!"
if not defined DEVICE call :fail "Нет устройства с номером !DEV_N!" & exit /b 1
exit /b 0

:print_device
set "PD_SERIAL=!DEV_%~1!"
set "PD_MODEL="
call :adb -s %PD_SERIAL% shell getprop ro.product.model
for /f "usebackq delims=" %%M in ("!ADB_OUT!") do set "PD_MODEL=%%M"
echo   %~1. !PD_SERIAL! !PD_MODEL!
exit /b 0

:fail
echo ОШИБКА: %~1 1>&2
exit /b 1

rem Run adb with the given arguments. Shows the command ("> adb ..."), its output ("  | ...")
rem and errors ("  ! ..."). The output stays in ADB_OUT for parsing; errorlevel is adb's exit code.
:adb
echo ^> adb %*
%ADB% %* >"%ADB_OUT%" 2>"%ADB_ERR%"
set "ADB_RC=%ERRORLEVEL%"
for /f "usebackq delims=" %%O in ("%ADB_OUT%") do echo   ^| %%O
for /f "usebackq delims=" %%O in ("%ADB_ERR%") do echo   ^^! %%O
if not "%ADB_RC%"=="0" echo   (код выхода %ADB_RC%)
exit /b %ADB_RC%

rem Last output line of a device command -> %1
:remote_line
set "%~1="
call :adb -s %DEVICE% shell "%~2"
for /f "usebackq delims=" %%L in ("!ADB_OUT!") do set "%~1=%%L"
exit /b 0

rem SHA-256 of a device file -> %1
:remote_hash
set "%~1="
call :adb -s %DEVICE% shell "sha256sum %~2 2>/dev/null"
for /f "usebackq tokens=1" %%H in ("!ADB_OUT!") do set "%~1=%%H"
set "RH_VALUE=!%~1!"
if not defined RH_VALUE call :fail "Не удалось посчитать контрольную сумму файла на ГУ: %~2" & exit /b 1
if not "!RH_VALUE:~64!"=="" call :fail "Не удалось посчитать контрольную сумму файла на ГУ: %~2" & exit /b 1
if "!RH_VALUE:~63!"=="" call :fail "Не удалось посчитать контрольную сумму файла на ГУ: %~2" & exit /b 1
exit /b 0

rem yes if the path exists on the device -> %1
:remote_exists
set "%~1="
call :adb -s %DEVICE% shell "if [ -e %~2 ]; then echo yes; fi"
for /f "usebackq tokens=1" %%R in ("!ADB_OUT!") do set "%~1=%%R"
exit /b 0

rem SHA-256 of a local file, without spaces -> %1
:local_hash
set "%~1="
for /f "skip=1 delims=" %%H in ('certutil -hashfile "%~2" SHA256') do if not defined %~1 set "%~1=%%H"
set "LH_VALUE=!%~1: =!"
set "%~1=!LH_VALUE!"
exit /b 0

rem Hash of the newest laptop backup of component %2 -> %1 (empty if none)
:read_latest
set "%~1="
if exist "!LDIR_%~2!\latest.sha256" set /p "%~1="<"!LDIR_%~2!\latest.sha256"
exit /b 0

rem Component %1: active APK path, current hash, state
:inspect
set "C=%~1"
set "PKG=!PKG_%C%!"
call :remote_line ACTIVE "pm path !PKG!"
set "ACTIVE=!ACTIVE:package:=!"
if "!ACTIVE:~0,6!"=="/data/" (
    call :fail "!PKG! установлен как обычное приложение: !ACTIVE!. Сначала удалите обновление: adb shell pm uninstall !PKG!"
    exit /b 1
)
if not "!ACTIVE:~0,8!"=="/system/" call :fail "Неожиданный путь APK для !PKG!: '!ACTIVE!'" & exit /b 1
if /i not "!ACTIVE:~-4!"==".apk" call :fail "Неожиданный путь APK для !PKG!: '!ACTIVE!'" & exit /b 1
set "TARGET_%C%=!ACTIVE!"
call :remote_hash CURRENT_%C% "!ACTIVE!" || exit /b 1
set "STATE_%C%=stock"
set "STATE=без патча"
set "OLDLIST=!OLD_%C%!"
for %%H in (!CURRENT_%C%!) do if not "!OLDLIST: %%H =!"=="!OLDLIST!" (
    set "STATE_%C%=old"
    set "STATE=стоит более ранняя сборка патча"
)
if /i "!CURRENT_%C%!"=="!PHASH_%C%!" (
    set "STATE_%C%=current"
    set "STATE=патч установлен"
)
set "BDIR_%C%=/data/local/tmp/haval-m6-!COMP_%C%!-backup"
set "LDIR_%C%=!SCRIPT_DIR!backups\!COMP_%C%!\!DEVICE::=_!"
echo !COMP_%C%! !ACTIVE!: !STATE!
exit /b 0

rem BACKUP_OK=yes and BV_SAVED=hash if the device backup of component %1 is intact
:backup_valid
set "BACKUP_OK="
set "BV_SAVED="
set "BD=!BDIR_%~1!"
call :remote_exists BV_APK "!BD!/backup.apk"
call :remote_exists BV_HASH "!BD!/backup.sha256"
call :remote_exists BV_PATH "!BD!/backup.path"
if not "!BV_APK!!BV_HASH!!BV_PATH!"=="yesyesyes" exit /b 0
call :remote_line BV_SAVED_PATH "cat !BD!/backup.path"
if not "!BV_SAVED_PATH!"=="!TARGET_%~1!" exit /b 0
call :remote_line BV_SAVED "cat !BD!/backup.sha256"
call :remote_hash BV_REAL "!BD!/backup.apk" || exit /b 0
if /i not "!BV_REAL!"=="!BV_SAVED!" exit /b 0
set "BACKUP_OK=yes"
exit /b 0

rem Component %1: DESIRED, SOURCE, CHANGE
:plan
set "C=%~1"
if /i "%ACTION%"=="install" (
    set "DESIRED_%C%=!PHASH_%C%!"
    set "SOURCE_%C%=patch"
) else (
    call :backup_valid %C%
    call :read_latest LATEST %C%
    if "!BACKUP_OK!"=="yes" (
        set "DESIRED_%C%=!BV_SAVED!"
        set "SOURCE_%C%=device"
    ) else if defined LATEST (
        call :local_hash LATEST_REAL "!LDIR_%C%!\!LATEST!.apk"
        if /i not "!LATEST_REAL!"=="!LATEST!" call :fail "Копия !COMP_%C%! на компьютере повреждена. Ничего не изменено" & exit /b 1
        set "DESIRED_%C%=!LATEST!"
        set "SOURCE_%C%=laptop"
    ) else (
        call :fail "Нет копии !COMP_%C%! ни на ГУ, ни на компьютере. Ничего не изменено"
        exit /b 1
    )
)
set "CHANGE_%C%=yes"
if /i "!CURRENT_%C%!"=="!DESIRED_%C%!" set "CHANGE_%C%=no"
exit /b 0

rem Save the unpatched APK of component %1 on the device (replaces the previous copy)
rem and on the computer (kept by hash, never overwritten)
:make_backup
set "C=%~1"
set "BD=!BDIR_%C%!"
set "H=!CURRENT_%C%!"
set "LD=!LDIR_%C%!"
call :adb -s %DEVICE% shell "mkdir -p -m 700 !BD!; cp !TARGET_%C%! !BD!/backup.apk.tmp; chmod 600 !BD!/backup.apk.tmp"
call :remote_hash MB_TMP "!BD!/backup.apk.tmp" || exit /b 1
if /i not "!MB_TMP!"=="!H!" call :fail "Не удалось сохранить копию !COMP_%C%! на ГУ. Ничего не заменено" & exit /b 1
call :adb -s %DEVICE% shell "echo !H! > !BD!/backup.sha256; echo !TARGET_%C%! > !BD!/backup.path; mv !BD!/backup.apk.tmp !BD!/backup.apk"
call :backup_valid %C%
if not "!BACKUP_OK!"=="yes" call :fail "Копия !COMP_%C%! на ГУ не прошла проверку. Ничего не заменено" & exit /b 1
if not exist "!LD!" mkdir "!LD!"
if not exist "!LD!\!H!.apk" (
    call :adb -s %DEVICE% pull !BD!/backup.apk "!LD!\!H!.apk.tmp" || (call :fail "Не удалось сохранить копию на компьютер. Ничего не заменено" & exit /b 1)
    call :local_hash MB_PULLED "!LD!\!H!.apk.tmp"
    if /i not "!MB_PULLED!"=="!H!" call :fail "Не удалось сохранить копию !COMP_%C%! на компьютер. Ничего не заменено" & exit /b 1
    move /y "!LD!\!H!.apk.tmp" "!LD!\!H!.apk" >nul
)
>"!LD!\latest.sha256" echo !H!
echo Копия !COMP_%C%! сохранена: !BD!/backup.apk и !LD!\!H!.apk
exit /b 0

rem Copy the file for component %1 to <stage dir>/<component>.apk and verify it
:stage
set "C=%~1"
set "SF=!STAGE_DIR!/!COMP_%C%!.apk"
call :adb -s %DEVICE% shell "mkdir -p -m 700 !STAGE_DIR!"
if "!SOURCE_%C%!"=="patch" (
    call :adb -s %DEVICE% push "!APK_DIR!\!APKNAME_%C%!" !SF! || (call :fail "Не удалось скопировать файл на ГУ. Ничего не заменено" & exit /b 1)
) else if "!SOURCE_%C%!"=="device" (
    call :adb -s %DEVICE% shell "cp !BDIR_%C%!/backup.apk !SF!"
) else (
    call :adb -s %DEVICE% push "!LDIR_%C%!\!DESIRED_%C%!.apk" !SF! || (call :fail "Не удалось скопировать файл на ГУ. Ничего не заменено" & exit /b 1)
)
call :remote_hash ST_HASH "!SF!" || exit /b 1
if /i not "!ST_HASH!"=="!DESIRED_%C%!" call :fail "Файл !COMP_%C%! скопировался на ГУ с ошибкой. Ничего не заменено" & exit /b 1
exit /b 0

rem Replace the system APK of component %1 with the staged file
:replace
set "C=%~1"
set "T=!TARGET_%C%!"
set "S=!STAGE_DIR!/!COMP_%C%!.apk"
call :adb -s %DEVICE% shell "cp !S! !T!.new; chown 0:0 !T!.new; chmod 644 !T!.new; restorecon !T!.new"
call :remote_hash RP_NEW "!T!.new" || exit /b 1
if /i not "!RP_NEW!"=="!DESIRED_%C%!" call :fail "Ошибка записи !COMP_%C%! в /system. НЕ перезагружайте ГУ, выполните откат" & exit /b 1
call :adb -s %DEVICE% shell "mv !T!.new !T!; restorecon !T!"
call :remote_hash RP_FINAL "!T!" || exit /b 1
if /i not "!RP_FINAL!"=="!DESIRED_%C%!" call :fail "Проверка !COMP_%C%! после замены не прошла. НЕ перезагружайте ГУ, выполните откат" & exit /b 1
call :adb -s %DEVICE% shell "rm -f !S!"
echo !COMP_%C%! заменён и проверен.
exit /b 0
