@echo off
:: Usa sempre o PowerShell de 64 bits (o Setup.exe pode rodar como 32 bits)
set "PS=%windir%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%windir%\sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%windir%\sysnative\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Instalar.ps1"
