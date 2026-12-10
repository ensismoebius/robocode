@echo off
chcp 65001 >nul
title Robocode - computador central
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0central.ps1" %*
echo.
pause
