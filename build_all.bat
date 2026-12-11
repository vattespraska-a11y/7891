@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"

set "GODOT_EXE=%GODOT%"
if "%GODOT_EXE%"=="" if exist "G:\反重力\ai软件\godot\Godot_v4.7.2-stable_win64_console.exe" set "GODOT_EXE=G:\反重力\ai软件\godot\Godot_v4.7.2-stable_win64_console.exe"
if "%GODOT_EXE%"=="" (
    where godot >nul 2>nul && set "GODOT_EXE=godot"
)
if "%GODOT_EXE%"=="" (
    echo [错误] 未找到 Godot 4.7.2 命令行，请检查 G:\反重力\ai软件\godot 或设置环境变量 GODOT。
    pause
    exit /b 1
)

if "%ANDROID_HOME%"=="" if exist "G:\反重力\ai软件\android-sdk" set "ANDROID_HOME=G:\反重力\ai软件\android-sdk"
if "%ANDROID_SDK_ROOT%"=="" set "ANDROID_SDK_ROOT=%ANDROID_HOME%"

if not exist "build\pc" mkdir "build\pc"
if not exist "build\mobile" mkdir "build\mobile"

echo ==================================================
echo [1/2] 正在导出电脑版（Windows Desktop x86_64）...
echo ==================================================
"%GODOT_EXE%" --headless --path . --export-release "Windows Desktop" "build\pc\山河剑行.exe"
if errorlevel 1 (
    echo [警告] 电脑版导出失败，请检查导出模板是否就位。
) else (
    echo [成功] 电脑版已生成：build\pc\山河剑行.exe
)

echo.
echo ==================================================
echo [2/2] 正在导出手机版（Android arm64-v8a APK）...
echo ==================================================
"%GODOT_EXE%" --headless --path . --export-debug "Android" "build\mobile\山河剑行-android.apk"
if errorlevel 1 (
    echo [警告] 手机版导出失败，请检查 JAVA_HOME / ANDROID_HOME 与 debug.keystore。
) else (
    echo [成功] 手机版已生成：build\mobile\山河剑行-android.apk
)

echo.
echo 打包流程结束。
pause
endlocal
