@echo off
setlocal
powershell.exe -NoLogo -NoProfile -STA -File "%~dp0WatchBridge-LocalPreflight.ps1"
if errorlevel 1 (
  echo No se pudo abrir el diagnostico. No cambies la politica de ejecucion de Windows.
  pause
)
