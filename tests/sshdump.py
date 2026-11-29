import sys
import os
sys.path.insert(0, os.environ.get("MK_SSH_PY", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mk_ssh")))
from connect_core import load_config, list_hosts, build_ssh_args
cfg, res = load_config(sys.argv[1] if len(sys.argv) > 1 else None)
for h in list_hosts(cfg):
    args, _ = build_ssh_args(cfg, h["name"], res)
    print(h["name"] + " | " + (h["group"] or "") + " |" + "".join(" [%s]" % a for a in args))
