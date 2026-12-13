@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0server_rust"

set "EXE=target\release\shanhe_mmo_server.exe"
if not exist "%EXE%" (
    echo [首次启动] 正在编译 Rust 权威 MMO 服务器...
    set "CARGO_HOME=G:\反重力\ai软件\rust\cargo"
    set "RUSTUP_HOME=G:\反重力\ai软件\rust\rustup"
    set "PATH=G:\反重力\ai软件\rust\cargo\bin;G:\反重力\ai软件\rust\mingw\mingw64\bin;%PATH%"
    cargo build --release
    if errorlevel 1 (
        echo [错误] 编译失败，请检查 Rust/Cargo 环境。
        pause
        exit /b 1
    )
)

"%EXE%" --bind 0.0.0.0:7891 --save-dir save_data\players
pause
endlocal
