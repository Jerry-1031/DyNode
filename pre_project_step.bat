@echo off
setlocal
:: Exit if running in a CI environment (like GitHub Actions)
if defined CI (
    echo --- Skipping pre_project_step.bat in CI environment.
    exit /b 0
)

:: Build DyCore before running the project.

:: Load environment variables from .env file
if exist "%YYprojectDir%\.env" for /f "usebackq delims=" %%a in ("%YYprojectDir%\.env") do (
    set "%%a"
)

echo --- Entering DyCore directory...
cd /d "%YYprojectDir%\DyCore"
if not exist "lib\sentry\bin\sentry.dll" (
    goto build_sentry
)
if not exist "lib\sentry\bin\crashpad_handler.exe" (
    goto build_sentry
)
if not exist "lib\sentry\lib\sentry.lib" (
    goto build_sentry
)
if not exist "lib\sentry\include\sentry.h" (
    goto build_sentry
)

echo --- Sentry dependency already exists.
goto build_dycore

:build_sentry
    echo --- Sentry dependency not found or incomplete.
    echo --- Running build_sentry.bat...

    call "build_sentry.bat"
    if %errorlevel% neq 0 (
        echo [ERROR] Sentry build failed.
        exit /b 1
    )

    if not exist "lib\sentry\bin\sentry.dll" goto sentry_missing
    if not exist "lib\sentry\bin\crashpad_handler.exe" goto sentry_missing
    if not exist "lib\sentry\lib\sentry.lib" goto sentry_missing
    if not exist "lib\sentry\include\sentry.h" goto sentry_missing

    echo --- Sentry dependency is ready.
    goto build_dycore

:sentry_missing
    echo [ERROR] Sentry build finished, but required files are still missing.
    exit /b 1

:build_dycore
:: Build Debug when requested by .env; otherwise keep the Release default.
set "BUILD_MODE=release"
if /I "%DYCORE_DEBUG_BUILD%"=="1" set "BUILD_MODE=debug"
if /I "%DYCORE_DEBUG_BUILD%"=="true" set "BUILD_MODE=debug"
if /I "%DYCORE_DEBUG_BUILD%"=="on" set "BUILD_MODE=debug"
if /I "%DYCORE_DEBUG_BUILD%"=="yes" set "BUILD_MODE=debug"

:: Keep the value consumed by CMake/config.h aligned with the selected profile.
set "DYCORE_DEBUG_BUILD=0"
if /I "%BUILD_MODE%"=="debug" set "DYCORE_DEBUG_BUILD=1"

set "CMAKE_PRESET=x64-%BUILD_MODE%"
set "BUILD_DIR=out/build/x64-%BUILD_MODE%-msvc"

:: GameMaker can launch the hook outside the Visual Studio developer environment.
if /I "%VSCMD_ARG_TGT_ARCH%"=="x64" goto configure_dycore
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
set "VS_PATH="
if exist "%VSWHERE%" for /f "usebackq tokens=*" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do (
    set "VS_PATH=%%i"
)
if not defined VS_PATH (
    echo [ERROR] Visual Studio with x64 C++ tools was not found.
    exit /b 1
)
call "%VS_PATH%\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1

:configure_dycore
echo --- Building DyCore (%BUILD_MODE%)...

:: Navigate to the DyCore directory.
cd /d "%YYprojectDir%/DyCore"

:: Configure and build the project.
cmake --preset="%CMAKE_PRESET%" -B "%BUILD_DIR%" -DCMAKE_C_COMPILER=cl.exe -DCMAKE_CXX_COMPILER=cl.exe || exit /b 1
cmake --build "%BUILD_DIR%" || exit /b 1

echo --- DyCore build finished.
exit /b 0
