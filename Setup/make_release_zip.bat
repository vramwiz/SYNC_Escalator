@echo off
setlocal

rem Package the AUF2 matching the catalog version and update its hash.
rem Copyright (c) 2026 VRAMWIZ. SPDX-License-Identifier: GPL-3.0-only
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0make_release_zip.ps1" %*
exit /b %errorlevel%
