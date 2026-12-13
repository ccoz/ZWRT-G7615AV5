@echo off
chcp 65001 >nul
title ZTE ZXHN G7615AV5 ZWRT 一键免拆备份+刷机工具
echo ============================================================
echo   ZTE ZXHN G7615AV5  ZWRT 一键免拆备份 + 刷机工具
echo ============================================================
echo.
echo [刷前必做前提]
echo  1. 已拔掉光猫光纤，网线直连电脑与光猫千兆 LAN3 或 LAN4 口
echo     （注意：进入固件恢复模式 initramfs 时插 2.5G 口可能会闪断，建议插 LAN3/LAN4）
echo  2. 电脑直连网卡（如 以太网 2）物理 MAC 已改为 000729553557
echo  3. 必须先给直连网卡设置静态 IP：
echo     IP: 192.168.1.100 / 掩码: 255.255.255.0 / 网关: 192.168.1.1
echo     （若同局域网其他网卡下已有 192.168.1.1，可留空网关避免默认路由冲突）
echo  4. 刷写期间切勿断电或拔网线！
echo.
echo 请选择要刷入的固件版本：
echo   [1] 高大全版 (Full) - 含 iStore 应用商店、Argon 主题、IPTV、Prism、USB 存储等（推荐）
echo   [2] 精简版   (Lite) - 纯净 ZWRT + NPU / PON / SQM / MT76 原生驱动
echo.
set "CHOICE=1"
set /p "CHOICE=请输入数字 [1/2] (默认 1): "
if "%CHOICE%"=="2" (
    set "EDITION=lite"
) else (
    set "EDITION=full"
)
echo.
echo [*] 已选择版本: %EDITION%
echo.

python -u "%~dp0scripts\flash_g7615av5.py" --edition %EDITION% --bind-ip 192.168.1.100 %*
echo.
if %errorlevel% neq 0 (
    echo [错误] 流程未完成，请检查上方报错信息。
) else (
    echo [完成] 本台 G7615AV5 已成功刷入 ZWRT (%EDITION%)！管理地址: http://192.168.1.1
)
pause
