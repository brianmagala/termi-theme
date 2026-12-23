@echo off
rem termi-theme for Windows: works from cmd and PowerShell. Runs termi_theme.ps1
rem next to this file. Exit on the same line, so uninstall can delete this file.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0termi_theme.ps1" %* & exit /b
