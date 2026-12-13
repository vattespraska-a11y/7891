@echo off
chcp 65001 >nul
setlocal EnableExtensions

rem ==========================================================================
rem 《山河剑行》 UE 5.9 Android (arm64 ASTC) 一键出包脚本
rem 用法:
rem   双击运行                     -> Development 测试包（保留完整日志，便于冒烟排错）
rem   打包_Android.bat Shipping    -> Shipping 正式发布包
rem ==========================================================================

set "CONFIG=%~1"
if "%CONFIG%"=="" set "CONFIG=Development"

if not defined UE_ROOT set "UE_ROOT=G:\反重力\游戏\游戏引擎\Epic Games Launcher\UE_5.9"
if not defined JAVA_HOME set "JAVA_HOME=G:\反重力\ai软件\jdk17\jdk-17.0.21.1+2"
if not defined ANDROID_HOME set "ANDROID_HOME=G:\反重力\ai软件\android-sdk"
if not defined ANDROID_SDK_ROOT set "ANDROID_SDK_ROOT=%ANDROID_HOME%"
if not defined NDKROOT set "NDKROOT=%ANDROID_HOME%\ndk\27.3.13750724"
if not defined ANDROID_NDK_ROOT set "ANDROID_NDK_ROOT=%NDKROOT%"

set "PATH=%JAVA_HOME%\bin;%ANDROID_HOME%\platform-tools;%PATH%"

set "UE_CMD=%UE_ROOT%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe"
set "RUNUAT=%UE_ROOT%\Engine\Build\BatchFiles\RunUAT.bat"
set "UPROJECT=%~dp0ShanheMMO.uproject"
set "OUT_DIR=%~dp0Builds"

if not exist "%RUNUAT%" (
    echo [ERROR] 未找到 UE 5.9 RunUAT: "%RUNUAT%"
    echo         可先设置环境变量 UE_ROOT 指向 UE_5.9 安装目录。
    pause
    exit /b 1
)
if not exist "%JAVA_HOME%\bin\java.exe" (
    echo [ERROR] 未找到 JDK 17: "%JAVA_HOME%"
    pause
    exit /b 1
)
if not exist "%ANDROID_HOME%\platforms" (
    echo [ERROR] 未找到 Android SDK: "%ANDROID_HOME%"
    pause
    exit /b 1
)
if not exist "%NDKROOT%" (
    echo [ERROR] 未找到 Android NDK: "%NDKROOT%"
    pause
    exit /b 1
)

echo ==================================================
echo  《山河剑行》 UE 5.9 Android ASTC 出包 (%CONFIG%)
echo  工程   : %UPROJECT%
echo  输出   : %OUT_DIR%\Android_ASTC
echo  JDK    : %JAVA_HOME%
echo  SDK    : %ANDROID_HOME%
echo  NDK    : %NDKROOT%
echo ==================================================

echo.
echo [1/2] 资产完整性校验 (DataValidation)...
"%UE_CMD%" "%UPROJECT%" -run=DataValidation -unattended -nop4 -nosplash -NullRHI
if errorlevel 1 (
    echo [WARN] DataValidation 返回非零退出码，请检查上方 Error 日志；按 Ctrl+C 取消或按任意键继续打包。
    pause
)

set "BUILD_FLAG="
if exist "%~dp0Source" (
    set "BUILD_FLAG=-build"
    echo [INFO] 检测到 C++ Source 目录，将启用 -build 编译 Android arm64。
) else (
    echo [INFO] 当前为纯蓝图工程（无 Source 目录），跳过 C++ 编译直接 Cook + 打包 APK。
)

echo.
echo [2/2] 执行 RunUAT BuildCookRun (Android ASTC %CONFIG%)...
call "%RUNUAT%" BuildCookRun ^
  -project="%UPROJECT%" ^
  -noP4 ^
  -platform=Android ^
  -cookflavor=ASTC ^
  -clientconfig=%CONFIG% ^
  %BUILD_FLAG% ^
  -cook -stage -pak -package -archive ^
  -archivedirectory="%OUT_DIR%" ^
  -map=/Game/Shanhe/Maps/L_QingxiVillage+/Game/Shanhe/Maps/L_CangwuSwordArena ^
  -utf8output

if errorlevel 1 (
    echo.
    echo [ERROR] Android 出包失败！请查看 UAT 日志：
    echo         %%APPDATA%%\Unreal Engine\AutomationTool\Logs\
    pause
    exit /b 1
)

echo.
echo ==================================================
echo  BUILD SUCCESSFUL! 已生成 Android APK：
dir /b /s "%OUT_DIR%\Android_ASTC\*.apk" 2>nul
echo.
echo  手机真机安装命令示例:
echo    adb install -r "%OUT_DIR%\Android_ASTC\ShanheMMO-arm64.apk"
echo ==================================================
pause
endlocal
