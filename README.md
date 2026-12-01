# mk_ssh (Free Pascal)

The Free Pascal / Lazarus version of the Python `mk_ssh`: pick a host from your OpenSSH config, see what ssh
will use for it, and connect in a terminal window.  The same window as the Python / Tk version (white background,
dark red buttons, grouped host list, thin overlay scrollbars), drawn with BGRABitmap on the LCL like `mkbible`.

![mk_ssh showing the settings of a host](docs/screenshot.png)

- Hosts come from `~/.ssh/config` (or any file with **Config…**), Includes followed, grouped by
  `#GroupStart NAME` / `#GroupEnd` comments.  One group is open at a time; the filter box searches all of them.
- Click a host to see its settings (Host and Match blocks evaluated, `Match exec` included); **Connect** or a double
  click starts `ssh` in gnome-terminal, konsole, xfce4-terminal, mate-terminal, alacritty, kitty, tilix, lxterminal
  or xterm (Windows: Windows Terminal, macOS: Terminal).
- **Reload** reads the file again, it also reloads by itself when the file changes.  **Edit** opens it in the default editor.
- The three-line menu (top right) has About and Quit; Ctrl+Q or Ctrl+W quits too.
- Text in the details can be selected with the mouse (double click: a word) and copied with Ctrl+C.

## Build

    git clone https://github.com/bgrabitmap/bgrabitmap ~/lazarus-packages/bgrabitmap
    git clone https://github.com/bgrabitmap/bgracontrols ~/lazarus-packages/bgracontrols
    lazbuild --add-package-link ~/lazarus-packages/bgrabitmap/bgrabitmap/bgrabitmappack.lpk
    lazbuild --add-package-link ~/lazarus-packages/bgracontrols/bgracontrols.lpk
    make              # build/mk_ssh   (WS=gtk3 or qt6 for another widget set)
    make install      # PREFIX=/usr/local

Packages: `make deb` builds `build/mk-ssh_<version>_<arch>.deb`; on Windows `installer\build-installer.bat` builds
`installer\Output\mk_ssh-<version>-setup.exe` (Inno Setup 6, see `installer/README.md`).  The version is in
`src/mkssh_version.pas`.  `.github/workflows/release.yml` builds both on a version tag.  The Windows build and the
workflow have not been tried yet.

## Layout

    src/uSshConfig.pas    the config parser / evaluator (port of ssh_config.py)
    src/mkssh_version.pas the version
    src/uSshConnect.pas   hosts, ssh arguments, starting a terminal (port of connect_core.py)
    gui/                  the Lazarus project: uMain.pas (window), uWidgets.pas (buttons, thin scrollbars)
    tests/compare.sh      runs the Pascal and the Python parsers over config files and compares hosts, groups
                          and the ssh arguments (`make test`; needs the Python project, MK_SSH_PY or ../mk_ssh)

Options for trying it out: `--config FILE`, `--open GROUP`, `--filter TEXT`, `--select HOST`, `--size W H`.

Differences from the Python version: the window never hides Connect behind a long config path, the scrollbar thumb
follows the mouse exactly, and the first Config… dialog opens in `~/.ssh`.  As in the Python version, `Match all`
and the other criteria besides host, user and exec are not evaluated here: the preview says so and Connect hands
the host to `ssh -F CONFIG HOST`.

## License

GNU General Public License version 3, see `LICENSE`.
