@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"

set "GODOT_EXE=%GODOT%"
if "%GODOT_EXE%"=="" if exist "G:\反重力\ai软件\godot\Godot_v4.7.2-stable_win64.exe" set "GODOT_EXE=G:\反重力\ai软件\godot\Godot_v4.7.2-stable_win64.exe"
if "%GODOT_EXE%"=="" (
    where godot >nul 2>nul && set "GODOT_EXE=godot"
)
if "%GODOT_EXE%"=="" (
    where godot4 >nul 2>nul && set "GODOT_EXE=godot4"
)
if "%GODOT_EXE%"=="" (
    echo [提示] 未找到 Godot 4.7.2 可执行文件。
    echo 若已导出电脑成品包，请直接双击 build\pc\山河剑行.exe 运行。
    pause
    exit /b 1
)

echo 正在以 OpenGL3 兼容渲染模式启动《山河剑行（电脑版）》...
"%GODOT_EXE%" --rendering-driver opengl3 --path "%~dp0."
endlocal
