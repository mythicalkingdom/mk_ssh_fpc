#!/bin/sh
# Compare the Pascal config parser (hosts, groups, ssh arguments) with the Python one.
#   tests/compare.sh [CONFIG...]     default: ~/.ssh/config
# The Python project is looked for in $MK_SSH_PY, else ../mk_ssh next to this directory.
set -e
cd "$(dirname "$0")/.."
PY=${MK_SSH_PY:-../mk_ssh}
mkdir -p build
fpc -B -Fusrc -FUbuild -FEbuild -vew tests/sshdump.pas >/dev/null
[ $# -eq 0 ] && set -- "$HOME/.ssh/config"
rc=0
for c in "$@"; do
  build/sshdump "$c" > build/cmp.pas.txt 2>&1 || true
  MK_SSH_PY=$PY python3 tests/sshdump.py "$c" > build/cmp.py.txt 2>&1 || true
  if cmp -s build/cmp.pas.txt build/cmp.py.txt; then echo "same: $c ($(wc -l < build/cmp.py.txt) hosts)"
  else echo "DIFFERENT: $c"; diff build/cmp.pas.txt build/cmp.py.txt | head -10; rc=1; fi
done
exit $rc
