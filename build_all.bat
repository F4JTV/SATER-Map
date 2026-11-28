@echo off
rem ===========================================================================
rem  SATER Map - complete Windows build
rem
rem  Configures, compiles, deploys the Qt runtime with the QML modules,
rem  bundles the Visual C++ runtime and builds the installer and the
rem  portable archive, in one go.
rem
rem  Run it from the project root, in a "x64 Native Tools Command Prompt
rem  for VS 2022" (or 2026). Needs, installed once:
rem    - Visual Studio with "Desktop development with C++" (cl.exe, and
rem      CMake and Ninja with the "C++ CMake tools for Windows" component)
rem    - Qt 6 for MSVC 64-bit, the base installation: Qt Quick, Qt Quick
rem      Controls and Qt Network are part of it; no add-on module is needed
rem    - Inno Setup 6 or 7, for the installer
rem
rem  Options:
rem    /clean        wipe the build directory first
rem    /nobuild      skip configure and compile, deploy and package only
rem    /noinstaller  stop after staging, do not run Inno Setup
rem    /noportable   do not make the portable archive
rem    /test         build and run the tests after compiling
rem    /help         show this help
rem ===========================================================================

setlocal enabledelayedexpansion
title SATER Map - complete build

rem ------------------------------------------------------- paths to adjust
rem Qt's folder, unless QT_DIR is set before calling this script (the
rem release workflow, .github\workflows\release.yml, does).
if not defined QT_DIR set "QT_DIR=C:\Qt\6.11.2\msvc2022_64"

set "BUILD_DIR=build"
set "DIST=installer\dist"

rem ------------------------------------------------------------- arguments
set DO_CLEAN=0
set DO_BUILD=1
set DO_INSTALLER=1
set DO_PORTABLE=1
set DO_TEST=0

:parse
if "%~1"=="" goto parsed
if /i "%~1"=="/clean"       set DO_CLEAN=1&      shift & goto parse
if /i "%~1"=="/nobuild"     set DO_BUILD=0&      shift & goto parse
if /i "%~1"=="/noinstaller" set DO_INSTALLER=0&  shift & goto parse
if /i "%~1"=="/noportable"  set DO_PORTABLE=0&   shift & goto parse
if /i "%~1"=="/test"        set DO_TEST=1&       shift & goto parse
if /i "%~1"=="/?"           goto usage
if /i "%~1"=="/help"        goto usage
echo Unknown option: %~1
goto usage
:parsed

if not exist "CMakeLists.txt" (
    echo [X] Run this script from the project root, next to CMakeLists.txt.
    goto fail
)

rem The application version, read from CMakeLists.txt and passed to Inno
rem Setup. This line stays at top level: the searched string holds a
rem parenthesis, which would break a parenthesised block.
set "APP_VERSION="
for /f "tokens=1-3" %%A in ('findstr /b /c:"project(SaterMap" CMakeLists.txt') do set "APP_VERSION=%%C"
if not defined APP_VERSION set "APP_VERSION=0.0.0"

rem ---------------------------------------------------------- prerequisites
echo.
echo === Checking prerequisites ===

where cmake >nul 2>&1
if errorlevel 1 (
    echo [X] cmake not found in PATH. Open a "x64 Native Tools Command Prompt".
    goto fail
)
where ninja >nul 2>&1
if errorlevel 1 (
    echo [X] ninja not found in PATH. It comes with the "C++ CMake tools for
    echo     Windows" component of Visual Studio; open a "x64 Native Tools
    echo     Command Prompt".
    goto fail
)
where cl >nul 2>&1
if errorlevel 1 (
    echo [X] cl.exe not found. This must run in a "x64 Native Tools Command Prompt".
    goto fail
)
echo [ok] cl, cmake, ninja

if not exist "%QT_DIR%\bin\windeployqt.exe" (
    echo [X] Qt not found at %QT_DIR%
    echo     Edit QT_DIR at the top of this script.
    goto fail
)
echo [ok] Qt          %QT_DIR%
echo [ok] Version     %APP_VERSION%

rem Inno Setup, looked up in the usual places then in PATH.
set "ISCC="
for %%P in (
    "%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
    "%ProgramFiles%\Inno Setup 6\ISCC.exe"
    "%ProgramFiles(x86)%\Inno Setup 7\ISCC.exe"
    "%ProgramFiles%\Inno Setup 7\ISCC.exe"
) do if not defined ISCC if exist %%P set "ISCC=%%~P"
if not defined ISCC for /f "delims=" %%P in ('where ISCC 2^>nul') do if not defined ISCC set "ISCC=%%P"

if "%DO_INSTALLER%"=="1" (
    if defined ISCC (
        echo [ok] Inno Setup  !ISCC!
    ) else (
        echo [--] Inno Setup not found, the installer step will be skipped.
        set DO_INSTALLER=0
    )
)

rem ------------------------------------------------------------- timestamps
rem Files dated later than this computer's clock make Ninja re-run CMake
rem without end: build.ninja is never newer than its inputs. The dates in
rem the archive are right, the clock is not - typically Windows two hours
rem behind on a PC that also runs Linux. scripts\fix_timestamps.ps1 sets
rem such files to now and says so.
powershell -NoProfile -ExecutionPolicy Bypass -File "scripts\fix_timestamps.ps1"

rem ------------------------------------------------------------------ clean
if "%DO_CLEAN%"=="1" (
    echo.
    echo === Cleaning ===
    if exist "%BUILD_DIR%" rmdir /s /q "%BUILD_DIR%"
    if exist "%DIST%"      rmdir /s /q "%DIST%"
    if exist "installer\output" rmdir /s /q "installer\output"
    if exist "%BUILD_DIR%\portable" rmdir /s /q "%BUILD_DIR%\portable"
)

set "TESTS=OFF"
if "%DO_TEST%"=="1" set "TESTS=ON"

rem -------------------------------------------------------------- configure
if "%DO_BUILD%"=="1" (
    echo.
    echo === Configuring ===
    cmake -B "%BUILD_DIR%" -G Ninja ^
        -DCMAKE_BUILD_TYPE=Release ^
        -DCMAKE_PREFIX_PATH="%QT_DIR%" ^
        -DSATER_BUILD_TESTS=!TESTS!
    if errorlevel 1 (
        echo [X] Configuration failed.
        goto fail
    )

    rem A build.ninja already out of date right after CMake wrote it would
    rem make the build loop on Re-running CMake: ask Ninja why, and stop.
    ninja -C "%BUILD_DIR%" -n -d explain build.ninja > "%BUILD_DIR%\ninja-explain.txt" 2>&1
    findstr /c:"ninja explain" "%BUILD_DIR%\ninja-explain.txt" >nul 2>&1
    if not errorlevel 1 (
        echo [X] Ninja finds build.ninja out of date right after CMake wrote it,
        echo     so the build would re-run CMake without end. Its reasons:
        type "%BUILD_DIR%\ninja-explain.txt"
        goto fail
    )

    echo.
    echo === Compiling ===
    cmake --build "%BUILD_DIR%"
    if errorlevel 1 (
        echo [X] Compilation failed.
        goto fail
    )
)

if "%DO_TEST%"=="1" (
    echo.
    echo === Tests ===
    rem The Qt DLLs for the test programs, and no window on screen.
    set "PATH=%QT_DIR%\bin;!PATH!"
    set "QT_QPA_PLATFORM=offscreen"
    ctest --test-dir "%BUILD_DIR%" --output-on-failure
    if errorlevel 1 (
        echo [X] A test failed.
        goto fail
    )
    set "QT_QPA_PLATFORM="
)

set "OUT=%BUILD_DIR%"
if not exist "%OUT%\SATER_Map.exe" (
    echo [X] %OUT%\SATER_Map.exe missing. Compile without /nobuild first.
    goto fail
)

rem ------------------------------------------------------------------ stage
echo.
echo === Gathering into %DIST% ===
if exist "%DIST%" rmdir /s /q "%DIST%"
mkdir "%DIST%" 2>nul

copy /y "%OUT%\SATER_Map.exe" "%DIST%\" >nul

rem --qmldir: the QML of the program is compiled into it, so windeployqt
rem cannot see its imports in the executable; it reads them from the
rem sources. Without it the Material style, the layouts and the dialogs
rem are missing and the window never opens.
echo   Qt runtime and QML modules...
"%QT_DIR%\bin\windeployqt.exe" --release --qmldir qml --no-system-d3d-compiler --no-opengl-sw ^
    "%DIST%\SATER_Map.exe" >nul
if errorlevel 1 (
    echo [X] windeployqt failed.
    goto fail
)

rem The Visual C++ runtime. A fresh Windows does not have it, and the
rem program then stops at start-up on a missing MSVCP140.dll. windeployqt
rem usually drops the redistributable next to the program; if not, it comes
rem from the Visual Studio this prompt belongs to. The installer runs it.
echo   Visual C++ runtime...
if not exist "%DIST%\vc_redist.x64.exe" (
    if defined VCToolsRedistDir if exist "%VCToolsRedistDir%vc_redist.x64.exe" copy /y "%VCToolsRedistDir%vc_redist.x64.exe" "%DIST%\" >nul
)
if exist "%DIST%\vc_redist.x64.exe" (
    echo [ok] vc_redist.x64.exe bundled
) else (
    echo [--] vc_redist.x64.exe not found: the installer will rely on the runtime
    echo      already being present on the target machine.
)

copy /y "README.md" "%DIST%\README.md" >nul
copy /y "LICENSE.txt" "%DIST%\LICENSE.txt" >nul

rem -------------------------------------------------------------- installer
if "%DO_INSTALLER%"=="1" (
    echo.
    echo === Building the installer, version %APP_VERSION% ===
    "!ISCC!" /Qp /DAppVersion=%APP_VERSION% "installer\SATER_Map.iss"
    if errorlevel 1 (
        echo [X] Inno Setup failed.
        goto fail
    )
    echo.
    echo [ok] Installer: installer\output\SATER_Map-%APP_VERSION%-setup.exe
) else (
    echo.
    echo [ok] Staged in %DIST%; run SATER_Map.exe from there, or build the
    echo      installer with: ISCC.exe /DAppVersion=%APP_VERSION% installer\SATER_Map.iss
)

rem --------------------------------------------------------------- portable
rem The same program in a zip that runs from any folder, a USB stick
rem included: the Visual C++ runtime DLLs beside the program instead of
rem its installer, and portable.txt, with which SATER Map keeps its
rem settings, presets, mission and map tiles in that folder rather than
rem in the user's folders and the registry (src\platform\Portable.h).
if "%DO_PORTABLE%"=="1" (
    echo.
    echo === Portable archive, version %APP_VERSION% ===
    set "PORTABLE_ROOT=%BUILD_DIR%\portable"
    set "PORTABLE=!PORTABLE_ROOT!\SATER_Map-%APP_VERSION%"
    if exist "!PORTABLE_ROOT!" rmdir /s /q "!PORTABLE_ROOT!"
    mkdir "!PORTABLE!"
    xcopy /e /i /q /y "%DIST%" "!PORTABLE!" >nul
    if exist "!PORTABLE!\vc_redist.x64.exe" del /q "!PORTABLE!\vc_redist.x64.exe"
    set "CRT_FOUND=0"
    if defined VCToolsRedistDir (
        for /d %%D in ("!VCToolsRedistDir!x64\Microsoft.VC*.CRT") do (
            copy /y "%%~D\*.dll" "!PORTABLE!\" >nul && set "CRT_FOUND=1"
        )
    )
    if "!CRT_FOUND!"=="1" (
        echo [ok] Visual C++ runtime DLLs beside the program
    ) else (
        echo [--] Visual C++ runtime DLLs not found: the portable copy will need
        echo      the runtime already installed on the computer.
    )
    copy /y "installer\portable.txt" "!PORTABLE!\portable.txt" >nul
    if not exist "installer\output" mkdir "installer\output"
    set "ZIP=installer\output\SATER_Map-%APP_VERSION%-portable-win64.zip"
    if exist "!ZIP!" del /q "!ZIP!"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Compress-Archive -Path '!PORTABLE!' -DestinationPath '!ZIP!'"
    if errorlevel 1 (
        echo [X] Could not make the portable archive.
        goto fail
    )
    echo [ok] Portable: !ZIP!
)

echo.
echo Done.
endlocal
exit /b 0

:usage
echo.
echo Usage: build_all.bat [/clean] [/nobuild] [/noinstaller] [/noportable] [/test]
echo.
echo   /clean        wipe the build directory first
echo   /nobuild      skip configure and compile; deploy and package only
echo   /noinstaller  do not build the installer
echo   /noportable   do not make the portable archive
echo   /test         build and run the tests after compiling
echo.
echo Adjust QT_DIR at the top of the file, or set it before calling.
endlocal
exit /b 2

:fail
echo.
echo Build aborted.
endlocal
exit /b 1
