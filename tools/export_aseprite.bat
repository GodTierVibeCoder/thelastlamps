@echo off
setlocal enabledelayedexpansion
REM Batch-export all .aseprite / .ase source files from assets\aseprite\
REM into PNG spritesheets + JSON metadata under assets\sprites\.
REM
REM Usage:
REM   tools\export_aseprite.bat
REM   set ASEPRITE_BIN=C:\Path\To\Aseprite.exe && tools\export_aseprite.bat

set "REPO_ROOT=%~dp0.."
set "SRC_DIR=%REPO_ROOT%\assets\aseprite"
set "OUT_DIR=%REPO_ROOT%\assets\sprites"

if defined ASEPRITE_BIN if exist "%ASEPRITE_BIN%" set "ASEPRITE=%ASEPRITE_BIN%"
if not defined ASEPRITE (
    where aseprite.exe >nul 2>nul && set "ASEPRITE=aseprite.exe"
)
if not defined ASEPRITE if exist "C:\Program Files\Aseprite\Aseprite.exe" set "ASEPRITE=C:\Program Files\Aseprite\Aseprite.exe"
if not defined ASEPRITE if exist "C:\Program Files (x86)\Steam\steamapps\common\Aseprite\Aseprite.exe" set "ASEPRITE=C:\Program Files (x86)\Steam\steamapps\common\Aseprite\Aseprite.exe"

if not defined ASEPRITE (
    echo ERROR: Could not locate Aseprite.exe.
    echo Install Aseprite or set ASEPRITE_BIN=C:\Path\To\Aseprite.exe and re-run.
    exit /b 1
)

if not exist "%OUT_DIR%" mkdir "%OUT_DIR%"

set /a COUNT=0
for /r "%SRC_DIR%" %%F in (*.aseprite *.ase) do (
    set "FULL=%%~fF"
    set "NAME=%%~nF"
    set "PNG_OUT=%OUT_DIR%\!NAME!.png"
    set "JSON_OUT=%OUT_DIR%\!NAME!.json"
    echo [Aseprite] %%~nxF -^> assets\sprites\!NAME!.{png,json}
    "%ASEPRITE%" -b "!FULL!" ^
        --sheet "!PNG_OUT!" ^
        --data "!JSON_OUT!" ^
        --format json-array ^
        --sheet-type horizontal ^
        --list-tags ^
        --list-layers ^
        --list-slices ^
        --filename-format "{title}_{tag}_{frame}"
    if errorlevel 1 exit /b 1
    set /a COUNT+=1
)

if %COUNT%==0 (
    echo No .aseprite or .ase files found in %SRC_DIR%.
) else (
    echo Exported %COUNT% Aseprite file(s) to %OUT_DIR%.
)
endlocal
