# Windows installer

`installer\build-installer.bat` builds `build\mk_ssh.exe` (64 bit Lazarus, BGRABitmap and BGRAControls) and then
`installer\Output\mk_ssh-<version>-setup.exe` with Inno Setup 6 (`winget install JRSoftware.InnoSetup`).  The version is
`MkVersion` in `src\mkssh_version.pas`.

The installer has the same AppId as the Python version's, so it upgrades that install in place (for all users, into
Program Files, like before), adds a Start menu entry and optionally a desktop icon.  It needs `ssh` and Windows Terminal
(`wt.exe`) on the machine, as the Python version did.  It is not code signed, so SmartScreen will warn.
The Windows build has not been tried yet.
