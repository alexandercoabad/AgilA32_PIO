#!/usr/bin/env python3
"""Functional Verilog models for the standard cells used by a netlist, from the IHP liberty file (via Yosys).

    make_cells.py <stdcell.lib> <netlist.v> <out_cells.v> <out_netlist_nofill.v>

Also writes the netlist without fill / decap / tap instances (they have no logic).
"""
import re
import subprocess
import sys
import tempfile
import os

lib, net, out_cells, out_net = sys.argv[1:5]
t = open(net).read()
fill = re.compile(r"^ *sg13cmos5l_(?:fill|decap|tap)\w* [^ ]+ \(\);\n", re.M)
open(out_net, "w").write(fill.sub("", t))
used = set(re.findall(r"^ *(sg13cmos5l_\w+) ", fill.sub("", t), re.M))
with tempfile.TemporaryDirectory() as d:
    allv = os.path.join(d, "all.v")
    subprocess.run(["yosys", "-q", "-p", "read_liberty -overwrite -ignore_miss_func -ignore_miss_dir %s; proc; opt_clean; write_verilog -noattr %s" % (lib, allv)], check=True)
    mods = dict((n, m) for m, n in re.findall(r"(module (\S+)\s*\(.*?endmodule)", open(allv).read(), re.S))
missing = used - set(mods)
if missing:
    sys.exit("no model for cells: %s" % sorted(missing))
with open(out_cells, "w") as f:
    f.write("// functional models of the cells used by the netlist, generated from %s with Yosys\n" % os.path.basename(lib))
    f.write("\n".join(mods[u] for u in sorted(used)) + "\n")
print("%d cell types modelled" % len(used))
