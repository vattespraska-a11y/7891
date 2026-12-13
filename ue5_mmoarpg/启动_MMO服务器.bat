@echo off
chcp 65001 >nul
setlocal
set "SERVER_EXE=%~dp0..\unity_mmoarpg\server_rust\target\release\shanhe_mmo_server.exe"

if not exist "%SERVER_EXE%" (
    echo [ERROR] 未找到已编译的 Rust 20Hz MMO 服务器: %SERVER_EXE%
    echo 请先在 unity_mmoarpg\server_rust 目录执行 cargo build --release
    pause
    exit /b 1
)

echo ==================================================
echo  《山河剑行》 Rust 20Hz 权威 MMO 服务器启动中...
echo  监听地址: 0.0.0.0:7891
echo  二进制协议: 0x0001..0x0108 (UE 5.9 / Unity 共用)
echo ==================================================
"%SERVER_EXE%" --bind 0.0.0.0:7891
pause
endlocal
