# mk_ssh - the Free Pascal / Lazarus version of the Python mk_ssh
#   make              build the GUI, build/mk_ssh   (needs Lazarus, BGRABitmap and BGRAControls, see README.md)
#   make test         compare the config parser with the Python one (needs ../mk_ssh, see tests/compare.sh)
#   make deb          build a Debian package, build/mk-ssh_<version>_<arch>.deb
#   make install      install the program, desktop entry and icons   (PREFIX=/usr/local, DESTDIR for packaging)
#   make uninstall
#   make clean
PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
WS     ?= gtk2

deb: build/mk_ssh
	tools/mkdeb.sh

.PHONY: deb all test install uninstall clean

all:
	mkdir -p build/gui-units
	lazbuild --ws=$(WS) gui/mk_ssh.lpi

test:
	tests/compare.sh

install: build/mk_ssh
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(PREFIX)/share/applications
	install -m 755 build/mk_ssh $(DESTDIR)$(BINDIR)/mk_ssh
	install -m 644 tools/mk_ssh.desktop $(DESTDIR)$(PREFIX)/share/applications/mk_ssh.desktop
	for n in 16 32 48 64 128 256; do install -d $(DESTDIR)$(PREFIX)/share/icons/hicolor/$${n}x$${n}/apps; \
	  install -m 644 icons/mk_ssh-$$n.png $(DESTDIR)$(PREFIX)/share/icons/hicolor/$${n}x$${n}/apps/mk_ssh.png; done

build/mk_ssh:
	$(MAKE) all

uninstall:
	rm -f $(DESTDIR)$(BINDIR)/mk_ssh $(DESTDIR)$(PREFIX)/share/applications/mk_ssh.desktop
	for n in 16 32 48 64 128 256; do rm -f $(DESTDIR)$(PREFIX)/share/icons/hicolor/$${n}x$${n}/apps/mk_ssh.png; done

clean:
	rm -rf build
