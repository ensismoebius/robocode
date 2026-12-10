@echo off
chcp 65001 >nul
title Robocode - computador das batalhas
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0batalhas.ps1" %*
echo.
pause
