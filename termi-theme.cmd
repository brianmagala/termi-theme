@echo off
rem termi-theme for Windows: works from cmd and PowerShell. Runs termi_theme.ps1
rem next to this file with PowerShell 7 when it is installed (it starts faster),
rem otherwise with Windows PowerShell 5.1, which every Windows 10 and 11 has.
rem Uninstall deletes this folder, and cmd fails when the file it is running goes
rem away, so a copy in TEMP does that. Starting the copy without "call" means
rem cmd never comes back to this file.
if "%~1"=="--uninstall-from" goto remove
if /i "%~1"=="uninstall" goto handover
where pwsh.exe >nul 2>nul || goto classic
pwsh.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0termi_theme.ps1" %* & exit /b
:classic
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0termi_theme.ps1" %* & exit /b
:handover
copy /y "%~f0" "%TEMP%\termi-theme-uninstall.cmd" >nul || exit /b 1
"%TEMP%\termi-theme-uninstall.cmd" --uninstall-from "%~dp0"
:remove
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~2termi_theme.ps1" uninstall & exit /b
