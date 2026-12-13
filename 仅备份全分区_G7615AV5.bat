@echo off
chcp 65001 >nul
title ZTE ZXHN G7615AV5 全分区备份工具
echo ============================================================
echo   ZTE ZXHN G7615AV5  全分区备份工具 (含 SHA-256 校验)
echo ============================================================
echo.
python "%~dp0scripts\backup_all_mtd.py" %*
echo.
pause
