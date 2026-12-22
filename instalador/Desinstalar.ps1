# Desinstalador do PC Otimizador.
param([switch]$Silencioso, [string]$Pasta)
Add-Type -AssemblyName PresentationFramework
if (-not $Pasta) { $Pasta = $PSScriptRoot }

# Roda a partir de uma copia na pasta temporaria, para conseguir apagar a pasta do app
if ($PSScriptRoot -ieq $Pasta) {
    $tmp = Join-Path $env:TEMP 'pcotim-desinstalar.ps1'
    Copy-Item $PSCommandPath $tmp -Force
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$tmp`"", '-Pasta', "`"$Pasta`"")
    if ($Silencioso) { $a += '-Silencioso' }
    Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $a
    exit
}

if (-not $Silencioso) {
    $r = [Windows.MessageBox]::Show("Desinstalar o PC Otimizador?`n`nAs configurações que você mudou com ele continuam como estão. Se quiser voltar alguma, use 'Backup e desfazer' ANTES de desinstalar, porque o histórico de mudanças é apagado junto.", 'PC Otimizador', 'YesNo', 'Question', 'No')
    if ($r -ne 'Yes') { exit }
}
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*PC-Otimizador*Otimizador.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep 1
Remove-Item (Join-Path ([Environment]::GetFolderPath('Desktop')) 'PC Otimizador.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'PC Otimizador') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PCOtimizador' -Recurse -Force -ErrorAction SilentlyContinue
if ($Pasta -and (Test-Path (Join-Path $Pasta 'app\Otimizador.ps1'))) { Remove-Item $Pasta -Recurse -Force -ErrorAction SilentlyContinue }
if (-not $Silencioso) { [void][Windows.MessageBox]::Show('PC Otimizador removido.', 'PC Otimizador', 'OK', 'Information') }
