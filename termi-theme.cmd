@echo off
rem termi-theme for Windows: works from cmd and PowerShell. Runs termi_theme.ps1
rem next to this file with PowerShell 7 when it is installed (it starts faster),
rem otherwise with Windows PowerShell 5.1, which every Windows 10 and 11 has.
rem Each run line exits on the same line, so uninstall can delete this file.
where pwsh.exe >nul 2>nul || goto classic
pwsh.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0termi_theme.ps1" %* & exit /b
:classic
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0termi_theme.ps1" %* & exit /b
