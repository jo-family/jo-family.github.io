# jojo audio auto switch installer v001 (2026-12-26)
# Run:  powershell -ep bypass -c "[Net.ServicePointManager]::SecurityProtocol=3072;irm https://jo-family.github.io/parents/pc/audio_install.ps1|iex"
# Remove: powershell -ep bypass -c "[Net.ServicePointManager]::SecurityProtocol=3072;irm https://jo-family.github.io/parents/pc/audio_install.ps1|iex; Remove-JojoAudio"
[Net.ServicePointManager]::SecurityProtocol = 3072
$base = 'C:\Users\Public\jojo_audio'
$startup = [Environment]::GetFolderPath('Startup')
$vbs = Join-Path $startup 'jojo_audio.vbs'

function Stop-JojoAudio {
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*audio_auto.ps1*' -and $_.CommandLine -notlike '*-Diag*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
function Remove-JojoAudio {
  Stop-JojoAudio
  Remove-Item $vbs -Force -ErrorAction SilentlyContinue
  Write-Host 'REMOVED: auto switch stopped (files kept in C:\Users\Public\jojo_audio)'
}

if (-not (Test-Path $base)) { New-Item -ItemType Directory -Path $base | Out-Null }
Invoke-WebRequest 'https://jo-family.github.io/parents/pc/audio_auto.ps1' -OutFile (Join-Path $base 'audio_auto.ps1') -UseBasicParsing
$cmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $base + '\audio_auto.ps1"'
Set-Content -Path $vbs -Value ('CreateObject("WScript.Shell").Run "' + $cmd.Replace('"','""') + '", 0, False') -Encoding ASCII
Stop-JojoAudio
Start-Process wscript.exe -ArgumentList ('"' + $vbs + '"')
Start-Sleep -Seconds 4
Write-Host 'INSTALLED. Sound devices / monitors now:'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $base 'audio_auto.ps1') -Diag
Write-Host '--- log ---'
Get-Content (Join-Path $base 'log.txt') -Tail 5 -Encoding UTF8
