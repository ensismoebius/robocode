@echo off
chcp 65001 >nul
title Robocode - notebook de comentarista
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0comentarista.ps1" %*
echo.
pause
