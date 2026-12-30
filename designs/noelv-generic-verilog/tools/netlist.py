#!/usr/bin/env python3
"""Make the Verilog that `ghdl --synth` writes usable for a simulator.

Usage: netlist.py IN.v OUT.v

GHDL copies whole records around: each assignment to one field of a 43000-bit record becomes a
slice, a concatenation and a new 43000-bit net. In NOEL-V's iunv that is 52 million net bits, on
which Icarus and Yosys do not finish. This removes the copies and changes no logic:

- slices, concatenations, aliases and constants are followed to the nets they come from;
- registers and two-way multiplexers wider than SPLIT bits become one per range in use;
- always @* with a case becomes an assign with ===: Icarus is slow on thousands of @*;
- registers and memories without an initial value start at 0, and undriven fields (X, Z) are 0.
  In VHDL a comparison with 'U' is false and simulation goes on; in a netlist X would spread
  until the processor stops;
- the net \\u.q becomes \\u|q: xezim takes it for the net q in instance u (see README.md);
- nets that nothing reads are dropped, and so are GHDL's range assertions ($fatal);
- constants over 4096 bits are written in parts (Icarus stops on tokens over 16 KB);
- noelvcore gets its plain name, without the generics GHDL appends. The pads and memories of the
  VHDL noelvmp are left out: rtl/ has them;
- the modules in REPLACE become an instance of the hand-written module in rtl/.
"""
import io
import multiprocessing
import re
import sys
from bisect import bisect_right

SPLIT = 128
SKIP = re.compile(r"(noelvmp|clkpad|inpad|inpadv|outpad|outpadv|odpad|iopad|clkgen|ahbram|ahbrom128)(_B|$)")
# Modules of rtl/ that replace a GHDL module, with the generics in the order of its name.
REPLACE = {"plic_encoder": ("plic_encoder", ("nsources", "ntargets", "srcbits", "prbits"))}
ID = r"(?:\\\S+ |[A-Za-z_][\w$]*)"
KEYWORDS = set("always initial begin end if else case endcase default posedge negedge or".split())
TOKEN = re.compile(r"\d+'b[01xXzZ]+|\$\w+|" + ID)
ELEMENT = re.compile(rf"\s*(?:(\d+)'b([01xXzZ]+)|\{{(\d+)\{{({ID})(?:\[(\d+)\])?\}}\}}|"
                     rf"({ID})(?:\[(\d+)(?::(\d+))?\])?)\s*$")
DECL = re.compile(rf"  (?:\(\* .*? \*\) )?(wire|reg|localparam) (?:\[(\d+):0\] )?({ID})\s*(\[.*?\])?\s*(?:= (.*))?;$")
PORT = re.compile(rf"\s*\(?(?:\(\* .*? \*\) )?(input|output|inout)\s+(?:\[(\d+):0\] )?({ID})\s*(?:,|\);)$")
TARGET = re.compile(rf"^\s+(?:\S+: )?({ID})\s*(?:\[[^\]]*\])? (?:<=|=) ")


def const(bits):
    parts = [bits[max(0, i - 4096):i] for i in range(len(bits), 0, -4096)][::-1]
    return ", ".join(f"{len(p)}'b{p}" for p in parts)


class Module:
    def __init__(self, header, body):
        self.header = header
        self.width, self.decl = {}, {}      # net -> width, declaration line
        self.wiring, self.local = {}, {}    # net -> elements; net -> constant expression
        self.defs, self.stmts = {}, []      # net -> statement numbers
        self.memo, self.active = {}, set()
        self.split = {}                     # net -> ("mux", cond, a, b) or ("ff", clock, d)
        self.outputs, self.initial, self.driven = set(), set(), set()
        for line in header[1:]:
            if m := PORT.match(line):
                self.width[m[3].strip()] = int(m[2] or 0) + 1
                self.outputs.add(m[3].strip()) if m[1] != "input" else None
            elif line.strip():
                assert line.strip() == ");", line
        for s in body:
            self.add(s)

    def add(self, s):
        first = s[0]
        if m := DECL.match(first):
            name = m[3].strip()
            assert len(s) == 1 and name not in self.width, first
            self.width[name] = int(m[2] or 0) + 1
            if m[1] == "localparam":
                self.wiring[name] = self.elements(m[5])
                assert self.wiring[name], first
            else:
                self.decl[name] = (m[1], m[2], m[4])
                assert m[5] is None, first
            return
        if any("$fatal" in x for x in s):
            assert len(s) == 3, s
            return
        if first == "  always @*" and "case (" in s[1]:
            for line in self.case(s):
                self.add([line])
            return
        if first == "  always @*" and len(s) == 2:
            # A signal with an initial value: always @* and initial. The value at time 0 depends
            # on which runs last, and @* may never run if the input is constant.
            m = re.fullmatch(rf"    ({ID})\s*= (.*;)", s[1])
            self.decl[m[1].strip()] = ("wire", *self.decl[m[1].strip()][1:])
            self.driven.add(m[1].strip())
            s = [first := f"  assign {show(m[1].strip())} = {m[2]}"]
        if first == "  initial" and len(s) == 2 and TARGET.match(s[1])[1].strip() in self.driven:
            return
        n = len(self.stmts)
        if m := re.match(rf"  assign ({ID})\s*= (.*);$", first):
            name, rhs = m[1].strip(), m[2]
            if name not in self.outputs:
                assert name not in self.defs and name not in self.wiring, first
                if e := self.elements(rhs):
                    self.wiring[name] = e
                    return
                t = re.fullmatch(rf"({ID})\s*\? ({ID})\s*: ({ID})\s*", rhs)
                if t and self.width[name] > SPLIT:
                    self.split[name] = ("mux", t[1].strip(), t[2].strip(), t[3].strip())
            self.stmts.append(s)
            self.defs.setdefault(name, []).append(n)
            return
        self.stmts.append(s)
        if first.startswith(("  always", "  initial")):
            for x in s[1:]:
                if m := TARGET.match(x):
                    t = self.defs.setdefault(m[1].strip(), [])
                    if first == "  initial" or first == "  initial begin":
                        self.initial.add(m[1].strip())
                    if n not in t:
                        t.append(n)
            if len(s) == 2 and (c := re.fullmatch(rf"  always @\(posedge ({ID})\s*\)", first)):
                if m := re.fullmatch(rf"    ({ID})\s*<= ({ID})\s*;", s[1]):
                    if self.width[m[1].strip()] > SPLIT:
                        self.split[m[1].strip()] = ("ff", c[1].strip(), m[2].strip())
        else:
            assert re.match(r"  \w+ (#\(|\\?\S)", first), first

    def case(self, s):
        """always @* case (sel) -> assigns with ===, which select the same for any X or Z.

        At most 4 choices per assign: Icarus needs quadratic time for a long chain."""
        sel = re.fullmatch(rf"    case \(({ID})\s*\)", s[1])[1].strip()
        assert s[-1] == "    endcase" and "default: " in s[-2], s[-2:]
        name, out, last = None, [], None
        for x in s[2:-1]:
            m = re.fullmatch(rf"      (\S+): ({ID})\s*= (.*);", x)
            assert name in (None, m[2].strip()), x
            name = m[2].strip()
            if m[1] == "default":
                last = m[3]
            else:
                out.append(f"{show(sel)} === {m[1]} ? {m[3]} : ")
        assert self.decl[name][0] == "reg" and name not in self.defs, name
        self.decl[name] = ("wire", *self.decl[name][1:])
        lines = []
        for i in range((len(out) - 1) // 4, 0, -1):
            step = f"{name}_c{i}"
            self.width[step], self.decl[step] = self.width[name], self.decl[name]
            lines.append(f"  assign {show(step)} = {''.join(out[4*i:4*i+4])}{last};")
            last = show(step)
        return lines + [f"  assign {show(name)} = {''.join(out[:4])}{last};"]

    def elements(self, rhs):
        """The parts of a slice, concatenation, alias or constant, left to right; else None."""
        rhs = rhs.strip()
        if rhs.startswith("{") and rhs.endswith("}") and not re.match(r"\{\d+\{", rhs):
            parts = re.split(r",(?![^{]*\})", rhs[1:-1])
        else:
            parts = [rhs]
        out = []
        for p in parts:
            m = ELEMENT.match(p)
            if not m:
                return None
            if m[1]:
                bits = m[2].rjust(int(m[1]), m[2][0] if m[2][0] in "xXzZ" else "0")
                out.append((None, re.sub("[xXzZ]", "0", bits), 0))
            elif m[3]:
                out += [(m[4].strip(), int(m[5] or 0), int(m[5] or 0))] * int(m[3])
            elif m[7] is None:
                out.append((m[6].strip(), None, 0))
            else:
                if self.decl.get(m[6].strip(), (0, 0, None))[2]:
                    return None             # a memory word
                out.append((m[6].strip(), int(m[7]), int(m[8] or m[7])))
        return out

    # A resolved value is a list of (net, high, low), or (None, bits, 0) for a constant.
    def full(self, name):
        """Resolved value of a wiring net, with the offset of each part from the left."""
        if name not in self.memo:
            assert name not in self.active, f"wiring loop at {name}"
            self.active.add(name)
            out = []
            for net, hi, lo in self.wiring[name]:
                if net is None:
                    out.append((net, hi, lo))
                else:
                    out += self.resolve(net, self.width[net] - 1 if hi is None else hi, lo)
            self.active.discard(name)
            out = merge(out)
            offs, pos = [], 0
            for x in out:
                offs.append(pos)
                pos += size(x)
            assert pos == self.width[name], (name, pos, self.width[name])
            self.memo[name] = (out, offs)
        return self.memo[name]

    def resolve(self, net, hi, lo):
        if net not in self.wiring:
            return [(net, hi, lo)]
        parts, offs = self.full(net)
        start, end = self.width[net] - 1 - hi, self.width[net] - lo     # [start, end) from the left
        out, i = [], bisect_right(offs, start) - 1
        while i < len(parts) and offs[i] < end:
            p, a = parts[i], max(start - offs[i], 0)
            b = min(end - offs[i], size(p))
            out.append((None, p[1][a:b], 0) if p[0] is None else (p[0], p[1] - a, p[1] - b + 1))
            i += 1
        return out

    def operands(self, s):
        """(line, start, end, name) of the nets a statement reads."""
        for k, line in enumerate(s):
            inst = not s[0].startswith(("  assign", "  always", "  initial"))
            if inst and not line.lstrip().startswith("."):
                continue
            skip = -1
            if s[0].startswith("  assign"):
                skip = line.index(" = ")
            elif not inst and (m := TARGET.match(line)):
                skip = m.end(1) - 1
            for m in TOKEN.finditer(line):
                name = m[0].strip()
                if m.start() <= skip or name in KEYWORDS or name[0] in "$0123456789":
                    continue
                if inst and line[m.start() - 1] == ".":
                    continue
                assert name in self.width, (name, line[:120])
                yield k, m.start(), m.end(), name

    def use(self, segs, todo):
        for net, hi, lo in segs:
            if net is not None:
                todo.append((net, hi, lo))

    def write(self, out):
        kept, ranges, live, done, todo = {}, {}, set(), set(), []
        roots = [i for i, s in enumerate(self.stmts)
                 if not s[0].startswith(("  assign", "  always", "  initial"))]
        for o in self.outputs:
            roots += self.defs.get(o, [])
        text, zero = {}, set()

        def visit(i):
            if i in live:
                return
            live.add(i)
            s = list(self.stmts[i])
            edits = {}
            for k, a, b, name in self.operands(s):
                new = name
                if name in self.wiring:
                    segs = self.full(name)[0]
                    self.use(segs, todo)
                    # Not inlined: values of several parts, and values that are indexed.
                    seg = segs[0]
                    if (len(segs) == 1 and s[k][b:b + 1] != "[" and seg[0] not in self.split
                            and not (seg[0] is None and len(seg[1]) > 4096)):
                        new = self.show(seg, {})
                    else:
                        kept[name] = segs
                else:
                    todo.append((name, self.width[name] - 1, 0))
                    if name in self.split:
                        kept[name] = [(name, self.width[name] - 1, 0)]
                if new != name:
                    edits.setdefault(k, []).append((a, b, new + " "))
            for k, line in enumerate(s):
                if "'b" in line and re.search("'b[01]*[xXzZ]", line):
                    assert k not in edits or s[0].startswith("  assign"), line
                    zero.add(i)
            for k, e in edits.items():
                line = s[k]
                for a, b, new in reversed(e):
                    line = line[:a] + new + line[b:]
                s[k] = line
            if i in zero:
                s = [re.sub(r"(?<='b)[01xXzZ]+", lambda m: re.sub("[xXzZ]", "0", m[0]), x) for x in s]
            text[i] = s

        for i in roots:
            visit(i)
        while todo:
            r = todo.pop()
            if r in done:
                continue
            done.add(r)
            net, hi, lo = r
            if net in self.split:
                ranges.setdefault(net, set()).add((hi, lo))
                op = self.split[net]
                self.use(self.resolve(op[1], 0, 0), todo)
                for x in op[2:]:
                    self.use(self.resolve(x, hi, lo), todo)
            else:
                for i in self.defs.get(net, ()):
                    visit(i)

        pieces = {}
        for net, rs in sorted(ranges.items()):
            cuts = sorted({lo for _, lo in rs} | {hi + 1 for hi, _ in rs})
            top, covered = -1, []
            for hi, lo in sorted(rs, key=lambda x: x[1]):   # union of the ranges
                if covered and lo <= covered[-1][0] + 1:
                    covered[-1][0] = max(covered[-1][0], hi)
                else:
                    covered.append([hi, lo])
            p = []
            for hi, lo in covered:
                c = [x for x in cuts if lo <= x <= hi + 1]
                p += [(c[i + 1] - 1, c[i]) for i in range(len(c) - 1)]
            pieces[net] = p

        lines, decls, ffs = [], [], {}
        for net, p in pieces.items():
            op = self.split[net]
            for hi, lo in p:
                w, name = hi - lo, f"{net}__{lo} " if net[0] == "\\" else f"{net}__{lo}"
                r = f"[{w}:0] " if w else ""
                src = [self.expr(self.resolve(x, hi, lo), pieces) for x in op[2:]]
                sel = self.expr(self.resolve(op[1], 0, 0), pieces)
                if op[0] == "ff":
                    decls.append(f"  reg {r}{name} = {w + 1}'d0;\n")
                    ffs.setdefault(sel, []).append(f"    {name} <= {src[0]};\n")
                else:
                    decls.append(f"  wire {r}{name};\n")
                    lines.append(f"  assign {name} = {sel} ? {src[0]} : {src[1]};\n")
        for clk, x in ffs.items():
            lines += [f"  always @(posedge {clk}) begin\n", *x, "  end\n"]
        for net, segs in sorted(kept.items()):
            lines.append(f"  assign {show(net)} = {self.expr(segs, pieces)};\n")
        dropped_defs = {n for n in self.split}
        text = {i: t for i, t in text.items()
                if not any(n in dropped_defs and i in self.defs[n] for n in dropped_defs & self.targets(i))}
        used = set(kept) | self.outputs
        for i, t in text.items():
            used |= self.targets(i)
            for line in t:
                used |= {m[0].strip() for m in TOKEN.finditer(line)}
        for x in lines:
            used |= {m[0].strip() for m in TOKEN.finditer(x)}
        out.writelines(x + "\n" for x in self.header)
        fills = []
        for name, w in self.width.items():
            r = f"[{w-1}:0] " if w > 1 else ""
            if name in self.decl and name in used and not (name in self.split and name not in kept):
                kind, _, mem = self.decl[name]
                kind = "wire" if name in kept else kind
                init = ""
                if kind == "reg" and name not in self.initial:
                    if mem:
                        top = int(re.match(r"\[(\d+):0\]$", mem)[1])
                        fills.append((name, w, top))
                    else:
                        init = f" = {w}'d0"
                out.write(f"  {kind} {r}{show(name)}{' ' + mem if mem else ''}{init};\n")
            elif name in kept:
                out.write(f"  wire {r}{show(name)};\n")
        out.writelines(decls)
        for k, (name, w, top) in enumerate(fills):
            out.write(f"  integer fill{k};\n  initial for (fill{k} = 0; fill{k} <= {top}; "
                      f"fill{k} = fill{k} + 1) {show(name)}[fill{k}] = {w}'d0;\n")
        for i in sorted(text):
            out.writelines(split_long(x) + "\n" for x in text[i])
        out.writelines(lines)
        out.write("endmodule\n")

    def targets(self, i):
        if not hasattr(self, "by_stmt"):
            self.by_stmt = {}
            for n, d in self.defs.items():
                for k in d:
                    self.by_stmt.setdefault(k, set()).add(n)
        return self.by_stmt.get(i, set())

    def show(self, seg, pieces):
        net, hi, lo = seg
        if net is None:
            return const(hi)
        if net not in pieces:
            if hi - lo + 1 == self.width[net]:
                return show(net)
            return f"{show(net)}[{hi}]" if hi == lo else f"{show(net)}[{hi}:{lo}]"
        out = []
        for a, b in reversed(pieces[net]):
            h, l = min(a, hi), max(b, lo)
            if h < l:
                continue
            n = show(f"{net}__{b}")
            out.append(n if (h, l) == (a, b) else
                       f"{n}[{h-b}]" if h == l else f"{n}[{h-b}:{l-b}]")
        return ", ".join(out)

    def expr(self, segs, pieces):
        t = ", ".join(self.show(s, pieces) for s in segs)
        return "{" + t + "}" if ", " in t else t


def show(name):
    return name + " " if name[0] == "\\" else name


def size(x):
    return len(x[1]) if x[0] is None else x[1] - x[2] + 1


def merge(segs):
    out = []
    for s in segs:
        if out and out[-1][0] == s[0]:
            p = out[-1]
            if s[0] is None:
                out[-1] = (None, p[1] + s[1], 0)
                continue
            if p[2] == s[1] + 1:
                out[-1] = (p[0], p[1], s[2])
                continue
        out.append(s)
    return out


def split_long(line):
    if len(line) < 4096:
        return line
    return re.sub(r"\b\d+'b([01xXzZ]{4097,})", lambda m: "{" + const(m[1]) + "}", line)


def modules(path):
    header, body, state = [], [], None
    with open(path) as f:
        for line in f:
            line = line.rstrip("\n")
            if "\\" in line:
                line = re.sub(r"\\\S+ ", lambda m: m[0].replace(".", "|"), line)
            if line.startswith("module "):
                header, body, state = [line], [], "header"
            elif line == "endmodule":
                yield header, body
                state = None
            elif state == "header":
                header.append(re.sub(r"\(\* src=\"[^\"]*\" \*\) ", "", line))
                if line.endswith(");"):
                    state = "body"
            elif state == "body" and line.strip() and not line.startswith("  /*# "):
                if line.startswith("   "):
                    body[-1].append(re.sub(r"\s*//.*", "", line))
                else:
                    line = re.sub(r"\(\* src=\"[^\"]*\" \*\) ", "", line)
                    body.append([re.sub(r"\s*//.*", "", line)])


def convert(m):
    header, body = m
    name = header[0].split()[1]
    if SKIP.match(name):
        return ""
    if name.startswith("noelvcore_B"):
        header[0] = "module noelvcore"
    for prefix, (module, generics) in REPLACE.items():
        if name.startswith(prefix + "_Brtl_"):
            # Hand-written module of rtl/: keep the ports, connect it by name.
            values = name.split("_Brtl_")[1].split("_")[1:]
            ports = [show(p[3].strip()) for x in header[1:] if (p := PORT.match(x))]
            return "\n".join(header) + f"\n  {module} #(" + ", ".join(
                f".{g}({v})" for g, v in zip(generics, values, strict=True)) + ") u (" + ", ".join(
                f".{p}({p})" for p in ports) + ");\nendmodule\n"
    out = io.StringIO()
    Module(header, body).write(out)
    return out.getvalue()


def main():
    with open(sys.argv[2], "w") as out, multiprocessing.Pool(4) as pool:
        out.writelines(pool.imap(convert, modules(sys.argv[1])))


if __name__ == "__main__":
    main()
