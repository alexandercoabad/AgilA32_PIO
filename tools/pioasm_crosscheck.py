#!/usr/bin/env python3
"""Cross-check tools/pioasm.py against the official Raspberry Pi `pioasm`.

    PIOASM=$(sh tools/build_pioasm.sh) python3 tools/pioasm_crosscheck.py [--emit DIR]

For every program in pio/*.pio (this project's) and pio/stock/*.pio (verbatim pico-examples) the official
`pioasm -o json` output and tools/pioasm.py must agree on every instruction word, the wrap points and the
side-set configuration.  `--emit DIR` also writes the official JSON (one file per .pio; pio/stock/x.pio -> stock__x.pio.json) for test/test_pio_stock.py,
which loads those words into pio.v without going through our assembler.
"""
import glob
import json
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__))))
from pioasm import assemble_all  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def official(exe, path):
    with tempfile.TemporaryDirectory() as d:
        out = os.path.join(d, "o.json")
        r = subprocess.run([exe, "-o", "json", path, out], capture_output=True, text=True)
        if r.returncode:
            return None, r.stderr.strip()
        return json.load(open(out)), ""


def main():
    exe = os.environ.get("PIOASM") or "pioasm"
    emit = sys.argv[sys.argv.index("--emit") + 1] if "--emit" in sys.argv else None
    if emit:
        os.makedirs(emit, exist_ok=True)
    files = sorted(glob.glob(os.path.join(ROOT, "pio", "*.pio")) + glob.glob(os.path.join(ROOT, "pio", "stock", "*.pio")))
    nprog = nfail = 0
    ver = None
    for f in files:
        rel = os.path.relpath(f, ROOT)
        off, err = official(exe, f)
        if off is None:
            print("FAIL %-32s official pioasm rejects it: %s" % (rel, err.splitlines()[0] if err else "?"))
            nfail += 1
            continue
        ver = off["pioASMVersion"]
        if emit:
            json.dump(off, open(os.path.join(emit, rel.replace("pio/", "", 1).replace("/", "__") + ".json"), "w"))
        try:
            ours = assemble_all(open(f).read())
        except Exception as e:
            print("FAIL %-32s tools/pioasm.py rejects it: %s" % (rel, e))
            nfail += 1
            continue
        if [p["name"] for p in off["programs"]] != [p.name for p in ours]:
            print("FAIL %-32s program names differ" % rel)
            nfail += 1
            continue
        for o, m in zip(off["programs"], ours):
            nprog += 1
            ow = [int(i["hex"], 16) for i in o["instructions"]]
            sd = o["sideset"] or {"size": 0, "optional": False, "pindirs": False}
            oside = (sd["size"] - int(sd["optional"]) if sd["size"] else 0, bool(sd["optional"]) and bool(sd["size"]), bool(sd["pindirs"]))
            mside = (m.side_n, m.side_opt and m.side_n > 0, m.side_pindirs)
            problems = []
            if ow != m.instrs:
                problems.append("words: " + ", ".join("%d: official %04x ours %04x" % (i, a, b)
                                for i, (a, b) in enumerate(zip(ow, m.instrs)) if a != b) +
                                ("" if len(ow) == len(m.instrs) else " (length %d vs %d)" % (len(ow), len(m.instrs))))
            if (o["wrapTarget"], o["wrap"]) != (m.wrap_bottom, m.wrap_top):
                problems.append("wrap official %s/%s ours %s/%s" % (o["wrapTarget"], o["wrap"], m.wrap_bottom, m.wrap_top))
            if oside != mside:
                problems.append("side-set official %s ours %s" % (oside, mside))
            print("%s %-32s %-16s %2d words" % ("FAIL" if problems else "SAME", rel, o["name"], len(ow)),
                  "; ".join(problems))
            nfail += bool(problems)
    print("\nofficial pioasm %s: %d programs in %d files, %d mismatches" % (ver, nprog, len(files), nfail))
    sys.exit(1 if nfail else 0)


if __name__ == "__main__":
    main()
