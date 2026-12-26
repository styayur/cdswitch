@echo off
setlocal
set "PS7="
for %%P in (pwsh.exe) do set "PS7=%%~$PATH:P"
if not defined PS7 if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PS7=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined PS7 (
  echo cdswitch requires PowerShell 7.4 or later.
  if "%~1"=="" pause
  exit /b 2
)
"%PS7%" -NoLogo -NoProfile -File "%~dp0cdswitch.ps1" %*
set "rc=%errorlevel%"
if "%~1"=="" pause
exit /b %rc%
