#!/bin/sh
# Build a Debian package from build/mk_ssh:  tools/mkdeb.sh  (or make deb)
#   build/mk-ssh_<version>_<arch>.deb  with the program, its menu entry and icons.  Run make (the GUI build) first.
#   DEBFULLNAME / DEBEMAIL set the maintainer line.
set -e
cd "$(dirname "$0")/.."
[ -x build/mk_ssh ] || { echo "build first: make"; exit 1; }
VERSION=$(sed -n "s/^ *MkVersion = '\(.*\)';/\1/p" src/mkssh_version.pas | head -1)
ARCH=$(dpkg --print-architecture)
STAGE=build/deb-stage
OUT=build/mk-ssh_${VERSION}_${ARCH}.deb
rm -rf "$STAGE"
make install DESTDIR="$STAGE" PREFIX=/usr > /dev/null
# no debug symbols
strip --strip-unneeded "$STAGE/usr/bin/mk_ssh"
DOC="$STAGE/usr/share/doc/mk-ssh"
install -d "$DOC"
install -m 644 README.md "$DOC/README.md"
MAINT="${DEBFULLNAME:-mythicalkingdom} <${DEBEMAIL:-noreply@users.noreply.github.com}>"
# Debian wants a copyright file; the license is the project's
cat tools/copyright.in > "$DOC/copyright"
cat > "$DOC/changelog" <<EOT
mk-ssh ($VERSION) unstable; urgency=low

  * Release $VERSION. History: github.com/mythicalkingdom/mk_ssh

 -- $MAINT  $(date -R)
EOT
gzip -9n "$DOC/changelog"
SIZE=$(du -sk "$STAGE" | cut -f1)
mkdir -p "$STAGE/DEBIAN"
cat > "$STAGE/DEBIAN/control" <<EOT
Package: mk-ssh
Version: $VERSION
Section: net
Priority: optional
Architecture: $ARCH
Depends: libc6, libgtk2.0-0t64 | libgtk2.0-0, openssh-client
Recommends: gnome-terminal | konsole | xfce4-terminal | mate-terminal | alacritty | kitty | tilix | lxterminal | xterm, fontconfig
Installed-Size: $SIZE
Maintainer: $MAINT
Homepage: https://github.com/mythicalkingdom/mk_ssh
Description: pick an SSH host from your OpenSSH config and connect in a terminal
 mk_ssh lists the hosts of ~/.ssh/config (Includes followed, grouped by
 #GroupStart / #GroupEnd comments), shows the settings ssh will use for the
 chosen host, and starts ssh in a terminal window.
EOT
find "$STAGE" -type d -exec chmod 755 {} +
find "$STAGE/usr/share" -type f -exec chmod 644 {} +
fakeroot dpkg-deb --build --root-owner-group "$STAGE" "$OUT" > /dev/null
rm -rf "$STAGE"
echo "$OUT"
dpkg-deb --info "$OUT" | grep -E "Package|Version|Architecture|Depends|Installed"
