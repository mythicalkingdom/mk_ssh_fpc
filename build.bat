@echo off
rem mk_ssh for Windows: build.bat   (needs Lazarus with BGRABitmap and BGRAControls, lazbuild on the PATH)
if not exist build\gui-units mkdir build\gui-units
lazbuild --ws=win32 gui\mk_ssh.lpi
