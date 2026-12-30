#!/usr/bin/env python3
"""Prove with Yosys that netlist.py changed no logic, one module at a time.

Usage: check_netlist.py GHDL.v NETLIST.v WORK_DIR [-j JOBS] [-t SECONDS] [-m REGEX]

Each module of the GHDL output is compared with the one netlist.py wrote: registers are matched by
name, instances are black boxes, undefined values count as 0 on both sides (as netlist.py makes
them), and async resets are treated as synchronous. Initial values are not compared.
Results: PROVEN, UNPROVEN (cells left over), TIMEOUT, ERROR.
"""
import argparse
import os
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor

ap = argparse.ArgumentParser()
ap.add_argument("ghdl"), ap.add_argument("netlist"), ap.add_argument("work")
ap.add_argument("-j", type=int, default=4), ap.add_argument("-t", type=int, default=60)
ap.add_argument("-m", default="")
a = ap.parse_args()
os.makedirs(a.work, exist_ok=True)


def modules(path):
    with open(path) as f:
        text = re.sub(r"\(\* src=\"[^\"]*\" \*\) ", "", f.read())
    text = re.sub(r"\\\S+ ", lambda m: m[0].replace(".", "|"), text)     # as netlist.py
    return {m.split(None, 2)[1]: m for m in re.split(r"(?m)^(?=module )", text) if m.startswith("module ")}


gold, gate = modules(a.ghdl), modules(a.netlist)
core = next(k for k in gold if k.startswith("noelvcore_B"))
gold["noelvcore"] = gold.pop(core)
with open(f"{a.work}/stubs.v", "w") as f:
    for name, m in gate.items():
        f.write("(* blackbox *)\n" + m[:m.index(");\n") + 3] + "endmodule\n")
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../rtl/tap_gen.v")) as t:
        f.write("(* blackbox *)\n" + re.sub(r"(?s)^.*?(?=module )|assign.*(?=endmodule)", "", t.read()))


def check(job):
    n, name = job
    p = f"{a.work}/{n}"
    g = re.sub(r"  always @\*\n    if \(!.*\)\n      \$fatal\(.*\);\n", "", gold[name])
    g = g.replace(core if name == "noelvcore" else name, "gold", 1)
    c = gate[name].replace(name, "gate", 1)
    # Name the parts of the registers netlist.py split on this side too, for the matching.
    parts = re.findall(r"^  (?:reg|wire) (?:\[(\d+):0\] )?((\\?\S+)__(\d+))( ?)(?: = .*)?;$", c, re.M)
    g = g.replace("\nendmodule", "".join(
        f"\n  wire [{w or 0}:0] {n}{e}= {b}{e}[{int(lo) + int(w or 0)}:{lo}];" for w, n, b, lo, e in parts)
        + "\nendmodule")
    for s, m in (("gold", g), ("gate", c)):
        with open(f"{p}_{s}.v", "w") as f:
            f.write(m)
    script = (f"read_verilog -sv {a.work}/stubs.v; read_verilog -sv {p}_gold.v; read_verilog -sv {p}_gate.v; "
              "proc; async2sync; memory_map; setundef -zero; setattr -unset init; opt_clean; "
              "equiv_make gold gate eq; hierarchy -top eq; opt_expr eq; opt_clean eq; "
              f"equiv_simple eq; equiv_induct eq; tee -o {p}.status equiv_status eq")
    if os.path.exists(f"{p}.status"):
        os.remove(f"{p}.status")
    with open(f"{p}.log", "w") as log:
        try:
            rc = subprocess.run(["yosys", "-q", "-p", script], stdout=log, stderr=log, timeout=a.t).returncode
        except subprocess.TimeoutExpired:
            return name, "TIMEOUT", ""
    if rc:
        with open(f"{p}.log") as f:
            return name, "ERROR", next((x.strip()[:150] for x in f if "ERROR" in x), "")
    with open(f"{p}.status") as f:
        s = f.read()
    m = re.search(r"are (\d+) proven and (\d+) are unproven|Of those cells (\d+) are proven and (\d+) are unproven", s)
    done, left = [x for x in m.groups() if x is not None]
    return name, "PROVEN" if left == "0" else "UNPROVEN", f"{done} proven, {left} unproven"


names = [k for k in gate if re.search(a.m, k)]
names.sort(key=lambda k: len(gate[k]))
count = {}
with ThreadPoolExecutor(a.j) as ex:
    for name, result, info in ex.map(check, enumerate(names)):
        count[result] = count.get(result, 0) + 1
        if result != "PROVEN" or a.m:
            print(result, name[:70], info, flush=True)
print(", ".join(f"{k}: {v}" for k, v in sorted(count.items())))
