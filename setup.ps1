<#
.SYNOPSIS
    Полная автоустановка T3 Code + GigaChat (Sber Studio и/или Cloud.ru Foundation Models).
#>
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Force -ErrorAction SilentlyContinue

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
- Сам установит winget (если возможно), Python, Node.js, T3 Code и агент OpenCode.
- Запросит ключи доступа (можно выбрать Sber Studio, Cloud.ru или оба сразу).
- Автоматически загрузит с серверов ВСЕ доступные модели и пропишет их в OpenCode.
- Создаст ярлык запуска шлюза (и добавит в автозагрузку) + ярлык обновления моделей.
"@ -ForegroundColor Gray

# ШАГ 1. Проверка и автоустановка winget, Python и Node.js
Step "1/5. Проверка менеджера пакетов winget, Python и Node.js"

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Warn "Менеджер пакетов winget не найден. Пробую установить winget автоматически..."
    try {
        $ProgressPreference = 'SilentlyContinue'
        $msixPath = "$env:TEMP\Microsoft.DesktopAppInstaller.msixbundle"
        $wingetUrl = 'https://' + 'aka.ms' + '/getwinget'
        Invoke-WebRequest -Uri $wingetUrl -OutFile $msixPath -UseBasicParsing
        Add-AppxPackage -Path $msixPath -ErrorAction Stop
        Refresh-Env
    } catch {
        Warn "Не удалось установить winget (в Песочнице Windows службы Store часто отключены). Переключаюсь на прямую установку программ..."
    }
}

$hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
if ($hasWinget) { Ok "Менеджер пакетов winget готов к работе." }

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    Warn "Python не найден. Устанавливаю Python 3.12..."
    if ($hasWinget) {
        winget install --id Python.Python.3.12 -e --source winget --accept-package-agreements --accept-source-agreements
    } else {
        $pyInstaller = "$env:TEMP\python-installer.exe"
        $pyUrl = 'https://' + 'www.python.org' + '/ftp/python/3.12.8/python-3.12.8-amd64.exe'
        (New-Object Net.WebClient).DownloadFile($pyUrl, $pyInstaller)
        Start-Process -FilePath $pyInstaller -ArgumentList "/quiet InstallAllUsers=0 PrependPath=1 Include_test=0" -Wait
    }
    Refresh-Env
}
$pyExe = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $pyExe) {
    $pyExe = (Get-ChildItem "$env:LOCALAPPDATA\Programs\Python", "C:\Python*" -Filter "python.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1).FullName
}
if (-not $pyExe) { Err "Не удалось установить Python. Установите его вручную с python.org и повторите."; return }
Ok "Python готов: $pyExe"

if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    Warn "Node.js не найден. Устанавливаю Node.js LTS..."
    if ($hasWinget) {
        winget install --id OpenJS.NodeJS.LTS -e --source winget --accept-package-agreements --accept-source-agreements
    } else {
        $nodeMsi = "$env:TEMP\node-installer.msi"
        $nodeUrl = 'https://' + 'nodejs.org' + '/dist/v22.13.1/node-v22.13.1-x64.msi'
        (New-Object Net.WebClient).DownloadFile($nodeUrl, $nodeMsi)
        Start-Process -FilePath "msiexec.exe" -ArgumentList "/i `"$nodeMsi`" /qn" -Wait
    }
    Refresh-Env
}
$npmCmd = (Get-Command npm.cmd -ErrorAction SilentlyContinue).Source
if (-not $npmCmd -and (Test-Path "C:\Program Files\nodejs\npm.cmd")) { $npmCmd = "C:\Program Files\nodejs\npm.cmd" }
if (-not $npmCmd) { Err "Не удалось установить Node.js. Установите его вручную с nodejs.org и повторите."; return }
Ok "Node.js готов: $npmCmd"

# ШАГ 2. Установка T3 Code и OpenCode
Step "2/5. Проверка T3 Code и установка агента OpenCode"
$t3LocalPath = "$env:LOCALAPPDATA\Programs\t3code"
$t3Installed = $false
if ($hasWinget) {
    $t3Installed = [bool](winget list --id "T3.Code" -e 2>$null | Select-String "T3.Code")
}

if ($t3Installed -or (Test-Path "$t3LocalPath\T3 Code*.exe")) {
    Ok "T3 Code уже установлен."
} else {
    Info "Скачиваю и устанавливаю T3 Code..."
    Add-MpPreference -ExclusionPath $t3LocalPath, "$env:TEMP" -ErrorAction SilentlyContinue
    try {
        if ($hasWinget) {
            winget install --id T3.Code -e --source winget --accept-package-agreements --accept-source-agreements
        } else {
            $ghApi = 'https://api.github.com/repos/pingdotgg/t3code/releases/latest'
            $rel = Invoke-RestMethod -Uri $ghApi -Headers @{ "User-Agent" = "PowerShell" }
            $asset = $rel.assets | Where-Object { $_.name -match "\.exe$" -and $_.name -notmatch "blockmap" } | Select-Object -First 1
            if ($asset) {
                $t3Exe = "$env:TEMP\t3code-setup.exe"
                (New-Object Net.WebClient).DownloadFile($asset.browser_download_url, $t3Exe)
                Start-Process -FilePath $t3Exe -ArgumentList "/S" -Wait
            } else {
                throw "Не найден установочный .exe файл в релизе GitHub"
            }
        }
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
  1. Откройте в браузере: https://sber.ru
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
cd /d "$appDir"
"$proxyExe"
"@ | Set-Content -Path $launcherCmd -Encoding ASCII

    $hiddenVbs = "$appDir\start-hidden.vbs"
    "CreateObject(`"WScript.Shell`").Run `"`"`"$launcherCmd`"`"`", 0, False" | Set-Content -Path $hiddenVbs -Encoding ASCII

    $Wsh = New-Object -ComObject WScript.Shell
    $deskLnk = "$env:USERPROFILE\Desktop\Запуск GigaChat для T3 Code.lnk"
    $s = $Wsh.CreateShortcut($deskLnk)
    $s.TargetPath = $hiddenVbs; $s.WorkingDirectory = $appDir; $s.Save()

    $auto = (Read-Host "  Добавить запуск шлюза в автозагрузку Windows, чтобы не запускать его вручную после перезагрузки ПК? (y/n) [y]").Trim().ToLower()
    if ($auto -ne "n") {
        Copy-Item $deskLnk "$([Environment]::GetFolderPath('Startup'))\Запуск GigaChat для T3 Code.lnk" -Force
        Ok "Шлюз добавлен в автозагрузку Windows (в скрытом фоновом режиме)."
    }

    Get-Process -Name "gpt2giga" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Start-Process -FilePath "wscript.exe" -ArgumentList "`"$hiddenVbs`""


}

# --- Ввод данных для Cloud.ru ---
if ($useCloud) {
    Write-Host "`n  --- НАСТРОЙКА CLOUD.RU (GigaChat 4 708B / 37B и другие модели) ---" -ForegroundColor Cyan
    Write-Host @"
  ГДЕ ВЗЯТЬ API-КЛЮЧ CLOUD.RU:
  1. Откройте консоль Cloud.ru: https://cloud.ru
  2. Перейдите в раздел 'AI Factory' -> 'Foundation Models' -> 'API-ключи'.
  3. Выпустите API-ключ для доступа к Foundation Models и скопируйте его.
"@ -ForegroundColor Yellow

    while ([string]::IsNullOrWhiteSpace($cloudKey)) {
        $cloudKey = (Read-Host "  Вставьте API-ключ Cloud.ru (правый клик) и нажмите Enter").Trim().Trim('"').Trim("'")
    }
}
# ШАГ 4. Создаём автономный менеджер ключей, шлюза и синхронизации моделей
Step "4/5. Настройка менеджера ключей и загрузка актуальных списков моделей"

$ocDir = "$env:USERPROFILE\.config\opencode"
New-Item -ItemType Directory -Force -Path $ocDir | Out-Null
$ocFile = "$ocDir\opencode.json"

# Предварительно сохраняем ключ Cloud.ru в конфиг, если выбран Cloud.ru
if ($useCloud -and -not [string]::IsNullOrWhiteSpace($cloudKey)) {
    @{
        '$schema' = 'https://' + 'opencode.ai' + '/config.json'
        provider = @{
            gigachat_cloud = @{
                options = @{ apiKey = $cloudKey }
            }
        }
    } | ConvertTo-Json -Depth 5 | Set-Content -Path $ocFile -Encoding UTF8
}

$syncScript = "$appDir\sync-models.ps1"
$managerCode = @'
param([switch]$AutoRun)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$appDir = "$env:LOCALAPPDATA\T3-GigaChat-Bridge"
$envFile = "$appDir\.env"
$hiddenVbs = "$appDir\start-hidden.vbs"
$ocFile = "$env:USERPROFILE\.config\opencode\opencode.json"

if (-not $AutoRun) {
    Write-Host "=====================================================================" -ForegroundColor Cyan
    Write-Host "  УПРАВЛЕНИЕ КЛЮЧАМИ, ШЛЮЗОМ И МОДЕЛЯМИ GIGACHAT" -ForegroundColor White
    Write-Host "=====================================================================" -ForegroundColor Cyan
    Write-Host "  [Enter] Просто обновить список моделей (и запустить шлюз, если он выключен)"
    Write-Host "  [1]     Заменить Authorization Key для Sber Studio и перезапустить шлюз"
    Write-Host "  [2]     Заменить API-ключ для Cloud.ru (GigaChat 4)"
    $act = (Read-Host "`n  Выберите действие").Trim()

    if ($act -eq "1") {
        $newKey = (Read-Host "  Вставьте новый Authorization Key из Sber Studio").Trim().Trim('"').Trim("'")
        if ($newKey.Length -ge 45 -and (Test-Path $envFile)) {
            (Get-Content $envFile) -replace '^GIGACHAT_CREDENTIALS=.*', "GIGACHAT_CREDENTIALS=$newKey" | Set-Content $envFile -Encoding UTF8
            Write-Host "  [ГОТОВО] Новый ключ Sber Studio сохранён в .env." -ForegroundColor Green
            Get-Process -Name "gpt2giga" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
        } else {
            Write-Host "  [ОШИБКА] Ключ слишком короткий или файл .env не найден." -ForegroundColor Red
        }
    }
    elseif ($act -eq "2") {
        $newCloud = (Read-Host "  Вставьте новый API-ключ Cloud.ru").Trim().Trim('"').Trim("'")
        if (-not [string]::IsNullOrWhiteSpace($newCloud) -and (Test-Path $ocFile)) {
            $cfg = Get-Content $ocFile -Raw | ConvertFrom-Json
            if ($cfg.provider.gigachat_cloud) {
                $cfg.provider.gigachat_cloud.options.apiKey = $newCloud
                $cfg | ConvertTo-Json -Depth 6 | Set-Content $ocFile -Encoding UTF8
                Write-Host "  [ГОТОВО] Новый API-ключ Cloud.ru обновлён в opencode.json." -ForegroundColor Green
            }
        }
    }
}

# Запускаем скрытый шлюз Sber Studio, если .env существует, а процесс не запущен
if ((Test-Path $envFile) -and (Test-Path $hiddenVbs)) {
    if (-not (Get-Process -Name "gpt2giga" -ErrorAction SilentlyContinue)) {
        Write-Host "  [ИНФО] Запускаю скрытый шлюз Sber Studio..." -ForegroundColor Gray
        Start-Process -FilePath "wscript.exe" -ArgumentList "`"$hiddenVbs`""
        Start-Sleep -Seconds 2
    }
}

$providersMap = @{}
$defaultModelFull = ""

if (Test-Path $envFile) {
    $sberModels = $null
    for ($i = 1; $i -le 12; $i++) {
        try {
            $resp = Invoke-RestMethod -Uri 'http://localhost:8090/v1/models' -TimeoutSec 5
            $sberModels = @($resp.data | Select-Object -ExpandProperty id | Where-Object { $_ -notmatch 'Embedding' })
            break
        } catch { Start-Sleep -Seconds 2 }
    }
    if ($sberModels -and $sberModels.Count -gt 0) {
        $sberMap = @{}
        foreach ($m in $sberModels) { $sberMap[$m] = @{ name = "$m (Sber)" } }
        $providersMap['gigachat_sber'] = @{
            npm = '@ai-sdk/openai-compatible'
            name = 'GigaChat (Sber Studio)'
            options = @{ baseURL = 'http://localhost:8090/v1'; apiKey = 'dummy' }
            models = $sberMap
        }
        $defSber = if ($sberModels -contains 'GigaChat-3-Pro') { 'GigaChat-3-Pro' } else { $sberModels[0] }
        $defaultModelFull = "gigachat_sber/$defSber"
        Write-Host "  [OK] Sber Studio: загружено моделей с сервера - $($sberModels.Count)" -ForegroundColor Green
    } else {
        Write-Host "  [ОШИБКА] Sber Studio не отвечает (проверьте ключ или Scope)." -ForegroundColor Red
    }
}

$cloudKey = ""
if (Test-Path $ocFile) {
    try {
        $oldCfg = Get-Content $ocFile -Raw | ConvertFrom-Json
        if ($oldCfg.provider.gigachat_cloud) { $cloudKey = $oldCfg.provider.gigachat_cloud.options.apiKey }
    } catch {}
}

if (-not [string]::IsNullOrWhiteSpace($cloudKey)) {
    $cloudBase = 'https://' + 'foundation-models.api.' + 'cloud.ru/v1'
    try {
        $cResp = Invoke-RestMethod -Uri "$cloudBase/models" -Headers @{ Authorization = "Bearer $cloudKey" } -TimeoutSec 10
        $cloudModels = @($cResp.data | Select-Object -ExpandProperty id | Where-Object { $_ -notmatch 'Embedding|ASR|Speech|Reranker|whisper' })
        if ($cloudModels.Count -gt 0) {
            $cloudMap = @{}
            foreach ($m in $cloudModels) { $cloudMap[$m] = @{ name = "$m (Cloud.ru)" } }
            $providersMap['gigachat_cloud'] = @{
                npm = '@ai-sdk/openai-compatible'
                name = 'Cloud.ru (Foundation Models)'
                options = @{ baseURL = $cloudBase; apiKey = $cloudKey }
                models = $cloudMap
            }
            $prefCloud = if ($cloudModels -contains 'GigaChat/GigaChat-4-708B-A41') { 'GigaChat/GigaChat-4-708B-A41' } else { $cloudModels[0] }
            $defaultModelFull = "gigachat_cloud/$prefCloud"
            Write-Host "  [OK] Cloud.ru: загружено моделей с сервера - $($cloudModels.Count)" -ForegroundColor Green
        }
    } catch {
        Write-Host "  [ОШИБКА] Cloud.ru не отвечает (проверьте API-ключ)." -ForegroundColor Red
    }
}

if ($providersMap.Count -gt 0) {
    @{
        '$schema' = 'https://' + 'opencode.ai' + '/config.json'
        provider = $providersMap
        model = $defaultModelFull
    } | ConvertTo-Json -Depth 6 | Set-Content -Path $ocFile -Encoding UTF8
    Write-Host "  [ГОТОВО] Конфиг OpenCode обновлён! Модель по умолчанию: $defaultModelFull" -ForegroundColor Cyan
}
'@

Set-Content -Path $syncScript -Value $managerCode -Encoding UTF8

# Первый запуск синхронизации без интерактивного меню
& powershell -ExecutionPolicy Bypass -File $syncScript -AutoRun

# Создаём ярлык на Рабочем столе для управления ключами, перезапуска шлюза и обновления моделей
$Wsh = New-Object -ComObject WScript.Shell
$updLnk = "$env:USERPROFILE\Desktop\Управление ключами и моделями GigaChat.lnk"
$u = $Wsh.CreateShortcut($updLnk)
$u.TargetPath = "powershell.exe"
$u.Arguments = "-ExecutionPolicy Bypass -NoExit -File `"$syncScript`""
$u.WorkingDirectory = $appDir
$u.Save()
Ok "На Рабочем столе создан ярлык 'Управление ключами и моделями GigaChat'."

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

# Автоматический запуск T3 Code после завершения настройки
$t3ExeFound = Get-ChildItem "$env:LOCALAPPDATA\Programs\t3code", "$env:LOCALAPPDATA\Programs", "$env:ProgramFiles" -Filter "T3 Code*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if ($t3ExeFound) {
    Ok "Запускаю $($t3ExeFound.Name)..."
    Start-Process -FilePath $t3ExeFound.FullName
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
