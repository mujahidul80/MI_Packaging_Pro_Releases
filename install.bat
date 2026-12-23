@echo off
setlocal
title MI Packaging Pro 5.0 - 1-Click Installer
color 0b

echo ==========================================================
echo       MI Packaging Pro 5.0 - Adobe Illustrator Installer
echo ==========================================================
echo.

if exist "%~dp0install.ps1" (
    echo [*] Launching local installer...
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
) else (
    echo [*] Downloading installer securely...
    set "TEMP_PS=%TEMP%\MI_Packaging_Pro_installer.ps1"
    powershell -NoProfile -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; (New-Object System.Net.WebClient).DownloadFile('https://raw.githubusercontent.com/mujahidul80/MI_Packaging_Pro_Releases/main/install.ps1', '%TEMP_PS%')"
    if exist "%TEMP_PS%" (
        echo [*] Launching installer...
        powershell -NoProfile -ExecutionPolicy Bypass -File "%TEMP_PS%"
        del /q "%TEMP_PS%" >nul 2>&1
    ) else (
        echo [X] Error: Could not download installer. Please check your internet connection.
    )
)
pause
