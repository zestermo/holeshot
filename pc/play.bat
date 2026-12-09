@echo off
rem Starts the Holeshot launcher or one game on a Windows PC.
rem   play.bat                    the launcher, full screen
rem   play.bat launcher window    the launcher in a window
rem   play.bat <game id> [window] one game. Ids: merge conquest solitaire tiles blocks
rem                               lasthand heist showdown gridiron crown
setlocal EnableExtensions
set "PC=%~dp0"
for %%i in ("%PC%..") do set "ROOT=%%~fi"
set "WHAT=%~1"
if not defined WHAT set "WHAT=launcher"
set "MODE=fullscreen"
if /i "%~2"=="window" set "MODE=window"

call :findlove
if not defined LOVE call :getlove
if not defined LOVE exit /b 1

if /i "%WHAT%"=="launcher" goto launcher
"%LOVE%" "%ROOT%\holeshotgames\app" %WHAT% %MODE%
exit /b 0

rem The launcher writes the chosen game to a file and closes; this runs the game, then opens the launcher again.
rem No file means the player left the launcher.
:launcher
set "LF=%TEMP%\holeshot-launch-%RANDOM%.txt"
set "BOOT=boot"
:again
if exist "%LF%" del "%LF%"
"%LOVE%" "%ROOT%\holeshot\hq" "%LF%" %BOOT% pc %MODE%
set "BOOT=resume"
if not exist "%LF%" exit /b 0
set "KIND="
set "TARGET="
for /f "usebackq tokens=1,*" %%a in ("%LF%") do (
  set "KIND=%%a"
  set "TARGET=%%b"
)
del "%LF%"
rem The file names a console script such as "Gridiron Dynasty.sh"; its last line ends with the game's id.
set "ID="
if /i "%KIND%"=="port" if exist "%ROOT%\%TARGET%" for /f "usebackq tokens=4" %%i in (`findstr /c:"launch.sh" "%ROOT%\%TARGET%"`) do set "ID=%%i"
if defined ID "%LOVE%" "%ROOT%\holeshotgames\app" %ID% %MODE%
goto again

rem Looks for LOVE: a copy beside this script first, then the usual install folders, then the PATH.
:findlove
set "LOVE="
if exist "%PC%love\love.exe" set "LOVE=%PC%love\love.exe"
if not defined LOVE if exist "%ProgramFiles%\LOVE\love.exe" set "LOVE=%ProgramFiles%\LOVE\love.exe"
if not defined LOVE if exist "%ProgramFiles(x86)%\LOVE\love.exe" set "LOVE=%ProgramFiles(x86)%\LOVE\love.exe"
if not defined LOVE for %%i in (love.exe) do if not "%%~$PATH:i"=="" set "LOVE=%%~$PATH:i"
exit /b 0

:getlove
echo.
echo   Holeshot runs on LOVE 11.5, a free game engine, and it was not found on this PC.
echo.
echo   [1] Download it now (about 10 MB, from the LOVE project on GitHub) into the
echo       pc\love folder beside this script. Nothing else on the PC is changed.
echo   [2] Open love2d.org to install it yourself, then run this again.
echo   [3] Cancel.
echo.
choice /c 123 /n /m "  Press 1, 2 or 3: "
if errorlevel 3 exit /b 0
if errorlevel 2 goto openlove
set "ZIP=%TEMP%\love-11.5-win64.zip"
echo.
echo   Downloading...
curl.exe -L --fail -o "%ZIP%" "https://github.com/love2d/love/releases/download/11.5/love-11.5-win64.zip"
if errorlevel 1 goto getfail
tar.exe -xf "%ZIP%" -C "%PC%."
if errorlevel 1 goto getfail
del "%ZIP%"
for /d %%d in ("%PC%love-*") do if exist "%%d\love.exe" ren "%%d" love
call :findlove
if defined LOVE exit /b 0
:getfail
echo.
echo   That did not work. Install LOVE 11.5 from https://love2d.org/ and run this again.
pause
exit /b 0
:openlove
start "" "https://love2d.org/"
exit /b 0
