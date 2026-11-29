@echo off
rem mk_ssh for Windows: build.bat   (needs Lazarus with BGRABitmap and BGRAControls, lazbuild on the PATH)
rem The result is build\mk_ssh.exe; installer\build-installer.bat makes the installer.
setlocal
cd /d "%~dp0"
if not exist build\gui-units mkdir build\gui-units
where lazbuild >nul 2>nul
if errorlevel 1 (
  echo lazbuild was not found on the PATH; add the Lazarus folder to the PATH.
  exit /b 1
)
lazbuild --ws=win32 gui\mk_ssh.lpi
if errorlevel 1 exit /b 1
echo built build\mk_ssh.exe
endlocal
