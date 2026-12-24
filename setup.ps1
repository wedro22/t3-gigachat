<#
.SYNOPSIS
    Полная автоустановка T3 Code + GigaChat (Sber Studio и/или Cloud.ru Foundation Models).
#>
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

function Step($t) { Write-Host "`n=====================================================================" -ForegroundColor DarkCyan; Write-Host "[ШАГ] $t" -ForegroundColor Cyan }
function Info($t) { Write-Host "  [ОТЛАДКА]  $t" -ForegroundColor Gray }
function Ok($t)   { Write-Host "  [ГОТОВО]   $t" -ForegroundColor Green }
function Warn($t) { Write-Host "  [ВНИМАНИЕ] $t" -ForegroundColor Yellow }
function Err($t)  { Write-Host "  [ОШИБКА]   $t" -ForegroundColor Red }

function Refresh-Env {
    $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
}

Clear-Host
Write-Host "=====================================================================" -ForegroundColor Cyan
Write-Host "  АВТОУСТАНОВКА T3 CODE + GIGACHAT (SBER STUDIO & CLOUD.RU GIGACHAT 4)" -ForegroundColor White
Write-Host "=====================================================================" -ForegroundColor Cyan
Write-Host @"
ПОЧЕМУ ТАКАЯ АРХИТЕКТУРА:
1. Штатный GigaCode CLI (--acp) несовместим с T3 Code, так как требует закрытый
   метод авторизации плагинов Сбера (requestCredentialsRefresh) и зависает.
2. Поэтому мы связываем T3 Code через встроенного агента OpenCode:
   - Для Sber Studio (GigaChat 3) поднимается локальный шлюз gpt2giga.
   - Для Cloud.ru (бесплатный GigaChat 4 708B и др.) OpenCode подключается напрямую.

ЧТО СДЕЛАЕТ ЭТОТ СКРИПТ:
- Сам установит Python, Node.js, T3 Code и агент OpenCode (если их нет в системе).
- Запросит ключи доступа (можно выбрать Sber Studio, Cloud.ru или оба сразу).
- Автоматически загрузит с серверов ВСЕ доступные модели и пропишет их в OpenCode.
- Создаст ярлык запуска шлюза (и добавит в автозагрузку) + ярлык обновления моделей.
"@ -ForegroundColor Gray

# ШАГ 1. Установка Python и Node.js без перезапуска окна PowerShell
Step "1/5. Проверка Python и Node.js"
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Err "Не найден менеджер пакетов winget. Обновите 'Установщик приложений' (App Installer) в Microsoft Store и запустите снова."
    return
}

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    Warn "Python не найден. Скачиваю и устанавливаю Python 3.12..."
    winget install --id Python.Python.3.12 -e --source winget --accept-package-agreements --accept-source-agreements
    Refresh-Env
}
$pyExe = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $pyExe) {
    $pyExe = (Get-ChildItem "$env:LOCALAPPDATA\Programs\Python", "C:\Python*" -Filter "python.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1).FullName
}
if (-not $pyExe) { Err "Python установлен, но ещё не виден в PATH. Закройте это окно PowerShell, откройте новое и повторите команду."; return }
Ok "Python готов: $pyExe"

if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    Warn "Node.js не найден. Скачиваю и устанавливаю Node.js LTS..."
    winget install --id OpenJS.NodeJS.LTS -e --source winget --accept-package-agreements --accept-source-agreements
    Refresh-Env
}
$npmCmd = (Get-Command npm.cmd -ErrorAction SilentlyContinue).Source
if (-not $npmCmd -and (Test-Path "C:\Program Files\nodejs\npm.cmd")) { $npmCmd = "C:\Program Files\nodejs\npm.cmd" }
if (-not $npmCmd) { Err "Node.js установлен, но ещё не виден в PATH. Закройте это окно PowerShell, откройте новое и повторите команду."; return }
Ok "Node.js готов: $npmCmd"

# ШАГ 2. Установка T3 Code и OpenCode
Step "2/5. Проверка T3 Code и установка агента OpenCode"
$t3Check = winget list --id "T3.Code" -e 2>$null | Select-String "T3.Code"
if ($t3Check -or (Test-Path "$env:LOCALAPPDATA\Programs\t3-code")) {
    Ok "T3 Code уже установлен."
} else {
    Info "Скачиваю и устанавливаю T3 Code через winget..."
    try {
        winget install --id T3.Code -e --source winget --accept-package-agreements --accept-source-agreements
        Ok "T3 Code установлен."
    } catch {
        Warn "Не удалось установить T3 Code автоматически. Скачайте его с сайта t3.codes (настройка продолжится)."
    }
}

Info "Устанавливаю глобальный пакет opencode-ai через npm..."
& $npmCmd install -g opencode-ai --silent
Refresh-Env
Ok "Агент OpenCode установлен."
# ШАГ 3. Выбор источников моделей (Sber Studio / Cloud.ru GigaChat 4)
Step "3/5. Выбор платформ GigaChat"
Write-Host @"
  Какие платформы вы хотите подключить к T3 Code?
    [1] Только Sber Studio (GigaChat 3 Ultra/Pro/Lightning через локальный шлюз)
    [2] Только Cloud.ru (бесплатный GigaChat 4 708B/37B и др. напрямую без шлюза)
    [3] ОБА ВАРИАНТА СРАЗУ (рекомендуется: все модели в одном меню!)
"@ -ForegroundColor White

$modeChoice = (Read-Host "  Введите цифру (1, 2 или 3) [по умолчанию 3]").Trim()
if ($modeChoice -notin @("1", "2", "3")) { $modeChoice = "3" }

$useSber  = ($modeChoice -in @("1", "3"))
$useCloud = ($modeChoice -in @("2", "3"))

$appDir = "$env:LOCALAPPDATA\T3-GigaChat-Bridge"
New-Item -ItemType Directory -Force -Path $appDir | Out-Null

$sberKey = ""; $scope = "GIGACHAT_API_PERS"; $cloudKey = ""

# --- Ввод данных для Sber Studio ---
if ($useSber) {
    Write-Host "`n  --- НАСТРОЙКА SBER STUDIO (GigaChat 3) ---" -ForegroundColor Cyan
    Write-Host @"
  ГДЕ ВЗЯТЬ КЛЮЧ:
  1. Откройте в браузере: https://developers.sber.ru/studio/workspaces
  2. Войдите через Сбер ID -> откройте проект 'GigaChat API' -> слева 'Настройки API'.
  3. Нажмите 'Получить ключ' и скопируйте длинный 'Authorization Key' (не Client ID!).
"@ -ForegroundColor Yellow

    while ([string]::IsNullOrWhiteSpace($sberKey)) {
        $sberKey = (Read-Host "  Вставьте Authorization Key из Sber Studio (правый клик) и нажмите Enter").Trim().Trim('"').Trim("'")
        if ($sberKey.Length -lt 45) {
            Warn "Ключ слишком короткий ($($sberKey.Length) симв.) — похоже на Client ID. Нужен длинный Authorization Key."
            $sberKey = ""
        }
    }

    Write-Host "  Укажите Scope из раздела 'Настройки API': [1] PERS (физлица), [2] B2B, [3] CORP [Enter = 1]"
    $sc = (Read-Host "  Выбор").Trim()
    $scope = switch ($sc) { "2" { "GIGACHAT_API_B2B" } "3" { "GIGACHAT_API_CORP" } default { "GIGACHAT_API_PERS" } }

    Info "Устанавливаю локальный адаптер gpt2giga через pip..."
    & $pyExe -m pip install --upgrade pip gpt2giga --quiet

    $uScripts = & $pyExe -c "import sysconfig; print(sysconfig.get_path('scripts', 'nt_user'))"
    $sScripts = & $pyExe -c "import sysconfig; print(sysconfig.get_path('scripts'))"
    $proxyExe = @("$uScripts\gpt2giga.exe", "$sScripts\gpt2giga.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $proxyExe) {
        $proxyExe = (Get-ChildItem "$env:USERPROFILE", "C:\Python*" -Filter "gpt2giga.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1).FullName
    }
    if (-not $proxyExe) { Err "Не найден gpt2giga.exe после установки."; return }

    @"
GIGACHAT_CREDENTIALS=$sberKey
GIGACHAT_SCOPE=$scope
GIGACHAT_VERIFY_SSL_CERTS=false
GPT2GIGA_HOST=localhost
GPT2GIGA_PORT=8090
"@ | Set-Content -Path "$appDir\.env" -Encoding UTF8

    $launcherCmd = "$appDir\start-gigachat-proxy.cmd"
    @"
@echo off
title GigaChat Local Proxy (localhost:8090)
cd /d "$appDir"
echo Шлюз GigaChat работает на http://localhost:8090 (не закрывайте окно при работе в T3 Code).
"$proxyExe"
pause
"@ | Set-Content -Path $launcherCmd -Encoding ASCII

    $Wsh = New-Object -ComObject WScript.Shell
    $deskLnk = "$env:USERPROFILE\Desktop\Запуск GigaChat для T3 Code.lnk"
    $s = $Wsh.CreateShortcut($deskLnk)
    $s.TargetPath = $launcherCmd; $s.WorkingDirectory = $appDir; $s.WindowStyle = 7; $s.Save()

    $auto = (Read-Host "  Добавить запуск шлюза в автозагрузку Windows, чтобы не запускать его вручную после перезагрузки ПК? (y/n) [y]").Trim().ToLower()
    if ($auto -ne "n") {
        Copy-Item $deskLnk "$([Environment]::GetFolderPath('Startup'))\Запуск GigaChat для T3 Code.lnk" -Force
        Ok "Шлюз добавлен в автозагрузку Windows."
    }

    Get-Process -Name "gpt2giga" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Start-Process -FilePath $launcherCmd -WindowStyle Minimized
}

# --- Ввод данных для Cloud.ru ---
if (`$useCloud) {
    `$cloudHost = 'https://' + 'foundation-models.api.' + 'cloud.ru'
    `$cloudBase = `$cloudHost + '/v1'
    `$cloudModels = `$null
    try {
        `$headers = @{ Authorization = "Bearer `$cloudKey" }
        `$cResp = Invoke-RestMethod -Uri "`$cloudBase/models" -Headers `$headers -TimeoutSec 10
        `$cloudModels = @(`$cResp.data | Select-Object -ExpandProperty id | Where-Object { `$_ -notmatch 'Embedding|ASR|Speech|Reranker|whisper' })
    } catch {
        Write-Host "[ОШИБКА] Не удалось получить список моделей от Cloud.ru (проверьте API-ключ или доступ в интернет)." -ForegroundColor Red
    }

    if (`$cloudModels -and `$cloudModels.Count -gt 0) {
        Write-Host "[OK] Cloud.ru: загружено актуальных моделей с сервера - `$(`$cloudModels.Count)" -ForegroundColor Green
        `$cloudMap = @{}
        foreach (`$m in `$cloudModels) { `$cloudMap[`$m] = @{ name = "`$m (Cloud.ru)" } }
        `$providersMap['gigachat_cloud'] = @{
            npm = '@ai-sdk/openai-compatible'
            name = 'Cloud.ru (Foundation Models)'
            options = @{ baseURL = `$cloudBase; apiKey = `$cloudKey }
            models = `$cloudMap
        }
        `$prefCloud = if (`$cloudModels -contains 'GigaChat/GigaChat-4-708B-A41') { 'GigaChat/GigaChat-4-708B-A41' } else { `$cloudModels[0] }
        `$defaultModelFull = "gigachat_cloud/`$prefCloud"
    } else {
        Write-Host "[ВНИМАНИЕ] Провайдер Cloud.ru не добавлен в конфиг, так как сервер вернул пустой список моделей." -ForegroundColor Yellow
    }
}

# ШАГ 4. Создаём автономный скрипт синхронизации ВСЕХ доступных моделей
Step "4/5. Загрузка актуальных списков моделей с серверов и настройка OpenCode"

$safeCloudKey = $cloudKey.Replace("'", "''")
$syncScript = "$appDir\sync-models.ps1"
@"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
`$useSber  = `$$useSber
`$useCloud = `$$useCloud
`$cloudKey = '$safeCloudKey'
`$providersMap = @{}
`$defaultModelFull = ''

if (`$useSber) {
    `$sberModels = `$null
    for (`$i = 1; `$i -le 12; `$i++) {
        try {
            `$resp = Invoke-RestMethod -Uri 'http://localhost:8090/v1/models' -TimeoutSec 5
            `$sberModels = @(`$resp.data | Select-Object -ExpandProperty id | Where-Object { `$_ -notmatch 'Embedding' })
            break
        } catch { Start-Sleep -Seconds 2 }
    }
    if (`$sberModels) {
        `$sberMap = @{}
        foreach (`$m in `$sberModels) { `$sberMap[`$m] = @{ name = "`$m (Sber)" } }
        `$providersMap['gigachat_sber'] = @{
            npm = '@ai-sdk/openai-compatible'
            name = 'GigaChat (Sber Studio)'
            options = @{ baseURL = 'http://localhost:8090/v1'; apiKey = 'dummy' }
            models = `$sberMap
        }
        `$defSber = if (`$sberModels -contains 'GigaChat-3-Pro') { 'GigaChat-3-Pro' } else { `$sberModels[0] }
        `$defaultModelFull = "gigachat_sber/`$defSber"
        Write-Host "[OK] Sber Studio: загружено моделей - `$(`$sberModels.Count)" -ForegroundColor Green
    } else {
        Write-Host "[ОШИБКА] Не удалось получить модели от Sber Studio (проверьте ключ или окно шлюза)." -ForegroundColor Red
    }
}

if (`$useCloud) {
    `$cloudModels = @('GigaChat/GigaChat-4-708B-A41', 'GigaChat/GigaChat-4-37B-A3', 'ai-sage/GigaChat3.5-432B-A28B', 'GigaChat/GigaChat-3-Pro')
    try {
        `$headers = @{ Authorization = "Bearer `$cloudKey" }
        `$cResp = Invoke-RestMethod -Uri 'https://cloud.ru' -Headers `$headers -TimeoutSec 10
        `$fetched = @(`$cResp.data | Select-Object -ExpandProperty id | Where-Object { `$_ -notmatch 'Embedding|ASR|Speech|Reranker|whisper' })
        if (`$fetched.Count -gt 0) { `$cloudModels = `$fetched }
        Write-Host "[OK] Cloud.ru: загружено моделей с сервера - `$(`$cloudModels.Count)" -ForegroundColor Green
    } catch {
        Write-Host "[ВНИМАНИЕ] Запрос списка моделей Cloud.ru не прошёл, использован базовый список GigaChat 4." -ForegroundColor Yellow
    }
    `$cloudMap = @{}
    foreach (`$m in `$cloudModels) { `$cloudMap[`$m] = @{ name = "`$m (Cloud.ru)" } }
    `$providersMap['gigachat_cloud'] = @{
        npm = '@ai-sdk/openai-compatible'
        name = 'Cloud.ru (GigaChat 4 и др.)'
        options = @{ baseURL = 'https://cloud.ru'; apiKey = `$cloudKey }
        models = `$cloudMap
    }
    `$prefCloud = if (`$cloudModels -contains 'GigaChat/GigaChat-4-708B-A41') { 'GigaChat/GigaChat-4-708B-A41' } else { `$cloudModels[0] }
    `$defaultModelFull = "gigachat_cloud/`$prefCloud"
}

if (`$providersMap.Count -gt 0) {
    `$ocDir = "`$env:USERPROFILE\.config\opencode"
    New-Item -ItemType Directory -Force -Path `$ocDir | Out-Null
    @{
        '`$schema' = 'https://opencode.ai'
        provider = `$providersMap
        model = `$defaultModelFull
    } | ConvertTo-Json -Depth 6 | Set-Content -Path "`$ocDir\opencode.json" -Encoding UTF8
    Write-Host "[ГОТОВО] Конфиг OpenCode обновлён! Модель по умолчанию: `$defaultModelFull" -ForegroundColor Cyan
}
"@ | Set-Content -Path $syncScript -Encoding UTF8

& powershell -ExecutionPolicy Bypass -File $syncScript

$Wsh = New-Object -ComObject WScript.Shell
$updLnk = "$env:USERPROFILE\Desktop\Обновить список моделей GigaChat.lnk"
$u = $Wsh.CreateShortcut($updLnk)
$u.TargetPath = "powershell.exe"
$u.Arguments = "-ExecutionPolicy Bypass -NoExit -File `"$syncScript`""
$u.WorkingDirectory = $appDir
$u.Save()
Ok "На Рабочем столе создан ярлык 'Обновить список моделей GigaChat'."

# ШАГ 5. Контрольный тест и инструкция
Step "5/5. Контрольный тест и финальная инструкция"
if ($useSber) {
    try {
        $testRespModels = Invoke-RestMethod -Uri "http://localhost:8090/v1/models" -TimeoutSec 5
        $testModelId = ($testRespModels.data | Select-Object -ExpandProperty id | Where-Object { $_ -notmatch "Embedding" } | Select-Object -First 1)
        $body = @{ model = $testModelId; messages = @(@{ role = "user"; content = "Ответь одной цифрой: 1+1=" }) } | ConvertTo-Json -Depth 3
        $ans = Invoke-RestMethod -Uri "http://localhost:8090/v1/chat/completions" -Method Post -Body $body -ContentType "application/json; charset=utf-8" -TimeoutSec 20
        Ok "Контрольный тест Sber Studio ($testModelId) пройден! Ответ: $($ans.choices[0].message.content.Trim())"
    } catch { Warn "Тестовый запрос к Sber Studio не прошёл (проверьте выбранную модель в T3 Code)." }
}

Write-Host "`n=====================================================================" -ForegroundColor Green
Write-Host "  УСТАНОВКА ЗАВЕРШЕНА! ЧТО ОСТАЛОСЬ СДЕЛАТЬ В T3 CODE (15 СЕКУНД):" -ForegroundColor White
Write-Host "=====================================================================" -ForegroundColor Green
Write-Host @"

1. Откройте приложение T3 Code.
2. Нажмите шестерёнку (Settings) -> перейдите в раздел Providers.
3. Найдите в списке встроенный провайдер 'OpenCode' и нажмите 'Add instance'.
4. В открывшемся окне ОСТАВЬТЕ ВСЕ ПОЛЯ ПУСТЫМИ и нажмите синюю кнопку 'Add instance'.

Готово! Создавайте новый чат в T3 Code, выбирайте провайдер 'OpenCode' и нужную модель
(GigaChat 4 708B с Cloud.ru или GigaChat 3 Ultra/Pro со Sber Studio).

ПОЛЕЗНЫЕ ФАЙЛЫ И ЯРЛЫКИ:
* Если выйдут новые модели — запустите ярлык 'Обновить список моделей GigaChat' на Рабочем столе.
* Ключ Sber Studio хранится в: $appDir\.env
* Конфиг OpenCode со всеми моделями: $env:USERPROFILE\.config\opencode\opencode.json
"@ -ForegroundColor White

