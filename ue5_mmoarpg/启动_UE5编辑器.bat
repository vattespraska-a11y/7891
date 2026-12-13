@echo off
chcp 65001 >nul
setlocal
set "UE_EDITOR=G:\反重力\游戏\游戏引擎\Epic Games Launcher\UE_5.9\Engine\Binaries\Win64\UnrealEditor.exe"
set "UPROJECT=%~dp0ShanheMMO.uproject"

if not exist "%UE_EDITOR%" (
    echo [ERROR] 未找到 Unreal Engine 5.9 编辑器: %UE_EDITOR%
    pause
    exit /b 1
)

echo ==================================================
echo  《山河剑行》 Unreal Engine 5.9 编辑器启动中...
echo  工程: %UPROJECT%
echo  UE MCP Remote Execution: 239.0.0.1:6766 (已启用)
echo ==================================================
start "" "%UE_EDITOR%" "%UPROJECT%"
endlocal
