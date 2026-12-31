#!/usr/bin/env python3
"""Values of the SDC, read from the liberty file and from the SDF of the bench.

ff_extract.py buf <lib>                  -> BUF_CELL and BUF_CIN (pF)
ff_extract.py ff  <slow.sdf> <fast.sdf>  -> TCQ_MAX TCQ_MIN TSU THOLD (ns)
"""
import re
import sys


def block(text, start):
    """Text of the { } group that opens at or after start."""
    i = text.index("{", start)
    depth = 0
    for j in range(i, len(text)):
        if text[j] == "{":
            depth += 1
        elif text[j] == "}":
            depth -= 1
            if depth == 0:
                return text[i:j + 1]
    sys.exit("ERROR: unbalanced braces in the library")


def buffer(lib):
    text = open(lib, errors="replace").read()
    unit = re.search(r"capacitive_load_unit\s*\(\s*([\d.]+)\s*,\s*\"?(\w+)", text)
    if not unit:
        sys.exit("ERROR: no capacitive_load_unit in the library")
    to_pf = float(unit.group(1)) * {"pf": 1.0, "ff": 1e-3}[unit.group(2).lower()]
    cell = re.search(r"\bcell\s*\(\s*\"?(BUFX2(?:HVT|LVT)?)\"?\s*\)", text)
    if not cell:
        sys.exit("ERROR: no BUFX2 cell in the library")
    body = block(text, cell.end())
    pin = re.search(r"\bpin\s*\(\s*\"?A\"?\s*\)", body)
    cap = re.search(r"\bcapacitance\s*:\s*\"?([\d.eE+-]+)", block(body, pin.end()))
    print(f"BUF_CELL={cell.group(1)}")
    print(f"BUF_CIN={float(cap.group(1)) * to_pf:.6f}")


def parse(text):
    """S-expression of the SDF as nested lists."""
    stack = [[]]
    for tok in re.findall(r"\(|\)|\"[^\"]*\"|[^\s()]+", re.sub(r"//.*", "", text)):
        if tok == "(":
            stack.append([])
        elif tok == ")":
            done = stack.pop()
            stack[-1].append(done)
        else:
            stack[-1].append(tok)
    return stack[0]


def walk(node):
    if isinstance(node, list):
        yield node
        for n in node:
            yield from walk(n)


def numbers(items):
    out = []
    for it in items:
        if isinstance(it, list) and len(it) == 1 and isinstance(it[0], str):
            out += [float(x) for x in it[0].split(":") if x]
    return out


def flop(path):
    """-> clock-to-Q, setup and hold numbers of the DFFRHQX1 instance, in ns"""
    tree = parse(open(path, errors="replace").read())
    scale, cells = 1.0, []
    for n in walk(tree):
        if n and n[0] == "TIMESCALE":
            m = re.match(r"([\d.]+)(ps|ns)", "".join(n[1:]))
            scale = float(m.group(1)) * (1e-3 if m.group(2) == "ps" else 1.0)
        if n and n[0] == "CELL":
            kind = [x[1].strip('"') for x in n
                    if isinstance(x, list) and x and x[0] == "CELLTYPE"]
            if kind and kind[0].startswith("DFFRHQX1"):
                cells.append(n)
    if len(cells) != 1:
        sys.exit(f"ERROR: {path} has {len(cells)} DFFRHQX1 cells, expected 1")
    cq, su, ho = [], [], []
    for n in walk(cells[0]):
        if not n or not isinstance(n[0], str):
            continue
        if n[0] == "IOPATH":
            src = n[1] if isinstance(n[1], str) else n[1][-1]
            if src == "CK" and n[2] == "Q":
                cq += numbers(n[3:])
        elif n[0] == "SETUP":
            su += numbers(n[-1:])
        elif n[0] == "HOLD":
            ho += numbers(n[-1:])
        elif n[0] == "SETUPHOLD":
            su += numbers(n[-2:-1])
            ho += numbers(n[-1:])
    if not (cq and su and ho):
        sys.exit(f"ERROR: IOPATH CK Q, SETUP or HOLD not found in {path}")
    return [[v * scale for v in x] for x in (cq, su, ho)]


if sys.argv[1] == "buf":
    buffer(sys.argv[2])
else:
    slow, fast = flop(sys.argv[2]), flop(sys.argv[3])
    print(f"TCQ_MAX={max(slow[0]):.4f}")
    print(f"TCQ_MIN={min(fast[0]):.4f}")
    print(f"TSU={max(slow[1]):.4f}")
    print(f"THOLD={max(fast[2]):.4f}")
