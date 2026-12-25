Запустить один из скриптов в PowerShell:

Set-ExecutionPolicy Bypass -Scope Process -Force; $f="$env:TEMP\setup.ps1"; $wc=New-Object Net.WebClient; $wc.Encoding=[Text.Encoding]::UTF8; $wc.DownloadString("https://raw.githubusercontent.com/wedro22/t3-gigachat/refs/heads/main/setup.ps1") | Set-Content -Path $f -Encoding UTF8; & $f

В Песочнице:

Set-ExecutionPolicy Bypass -Scope Process -Force; Get-NetAdapter | Set-DnsClientServerAddress -ServerAddresses ("77.88.8.8","8.8.8.8"); $f="$env:TEMP\setup.ps1"; $wc=New-Object Net.WebClient; $wc.Encoding=[Text.Encoding]::UTF8; $u='https://raw.githubusercontent.com/wedro22/t3-gigachat/refs/heads/main/setup.ps1'; $wc.DownloadString($u) | Set-Content -Path $f -Encoding UTF8; & $f
