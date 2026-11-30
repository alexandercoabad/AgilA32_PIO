#!/usr/bin/env python3
"""Independent decoding of the PIO simulation waveforms with sigrok-cli.

    cd test && make -f Makefile.sigrok          # writes sigrok_out/*.vcd + *.json (payload that was sent)
    python3 ../tools/sigrok_check.py sigrok_out # decodes with sigrok's uart / spi / i2c decoders and compares

sigrok knows nothing about this design: it sees only the pad levels.  A pass means the bytes a
third-party protocol decoder recovers from the waveform are exactly the bytes the program was
asked to send.  Each file is also decoded with a deliberately wrong setting (other baud rate, MOSI/MISO
swapped, SDA/SCL swapped) which must NOT reproduce the payload, so a decoder that "passes"
everything would be caught.
"""
import json
import re
import subprocess
import sys
from pathlib import Path


def sigrok(vcd, decoder, ann):
    r = subprocess.run(["sigrok-cli", "-i", str(vcd), "-I", "vcd", "-P", decoder, "-A", ann],
                       capture_output=True, text=True, timeout=60)
    if r.returncode:
        raise RuntimeError(r.stderr.strip())
    return [l.split(": ", 1)[1].strip() for l in r.stdout.splitlines() if ": " in l]


def hexbytes(lines):
    return [int(l, 16) for l in lines if re.fullmatch(r"[0-9A-Fa-f]{2}", l)]


def decode_uart(vcd, e, baud=None):
    return {"tx": hexbytes(sigrok(vcd, "uart:tx=TXD:baudrate=%d:format=hex" % (baud or e["baud"]), "uart=tx-data"))}


def decode_spi(vcd, e, swap=False):
    m = e["mode"]
    a, b = ("MISO", "MOSI") if swap else ("MOSI", "MISO")
    d = "spi:mosi=%s:miso=%s:clk=SCK:cpol=%d:cpha=%d" % (a, b, m >> 1, m & 1)
    return {"mosi": hexbytes(sigrok(vcd, d, "spi=mosi-data")), "miso": hexbytes(sigrok(vcd, d, "spi=miso-data"))}


def decode_i2c(vcd, e, swap=False):
    scl, sda = ("SDA", "SCL") if swap else ("SCL", "SDA")
    ev = sigrok(vcd, "i2c:scl=%s:sda=%s" % (scl, sda), "i2c=start:stop:address-read:address-write:data-read:data-write:ack:nack")
    out = {"starts": ev.count("Start"), "stops": ev.count("Stop"), "acks": ev.count("ACK"), "nacks": ev.count("NACK"),
           "addr": None, "rw": None, "data": []}
    for l in ev:
        m = re.fullmatch(r"Address (read|write): ([0-9A-F]{2})", l)
        if m:
            out["rw"], out["addr"] = m.group(1), int(m.group(2), 16)
        m = re.fullmatch(r"Data (read|write): ([0-9A-F]{2})", l)
        if m:
            out["data"].append(int(m.group(2), 16))
    return out


def main():
    d = Path(sys.argv[1] if len(sys.argv) > 1 else "sigrok_out")
    fails, rows = [], []

    def check(name, ok, detail):
        rows.append((name, ok))
        print("%-4s %s  %s" % ("PASS" if ok else "FAIL", name, detail))
        if not ok:
            fails.append(name)

    files = sorted(d.glob("*.json"))
    if not files:
        sys.exit("no captures in %s (run make -f Makefile.sigrok first)" % d)
    for j in files:
        e = json.loads(j.read_text())
        vcd, n = j.with_suffix(".vcd"), j.stem
        if e["kind"] == "uart":
            got = decode_uart(vcd, e)
            check(n, got["tx"] == e["tx"], "sent %s decoded %s" % (bytes(e["tx"]).hex(" "), bytes(got["tx"]).hex(" ")))
            bad = decode_uart(vcd, e, baud=e["baud"] * 3 // 2)
            check(n + " [wrong baud must fail]", bad["tx"] != e["tx"], "decoded %s" % bytes(bad["tx"]).hex(" "))
        elif e["kind"] == "spi":
            got = decode_spi(vcd, e)
            ok = got["mosi"] == e["mosi"] and got["miso"] == e["miso"]
            check(n, ok, "MOSI sent %s decoded %s | MISO sent %s decoded %s" % (
                bytes(e["mosi"]).hex(" "), bytes(got["mosi"]).hex(" "), bytes(e["miso"]).hex(" "), bytes(got["miso"]).hex(" ")))
            bad = decode_spi(vcd, e, swap=True)
            check(n + " [MOSI/MISO swapped must fail]", bad["mosi"] != e["mosi"] and bad["miso"] != e["miso"],
                  "decoded MOSI %s" % bytes(bad["mosi"]).hex(" "))
        elif e["kind"] == "i2c":
            got = decode_i2c(vcd, e)
            nd = len(e["data"])
            exp_nack = 1 if e["rw"] == "read" else 0          # master NAKs the last byte it reads
            ok = (got["addr"] == e["addr"] and got["rw"] == e["rw"] and got["data"] == e["data"]
                  and got["starts"] == 1 and got["stops"] == 1 and got["nacks"] == exp_nack
                  and got["acks"] + got["nacks"] == nd + 1)
            check(n, ok, "addr 0x%02X %s data %s (sent %s), %d start, %d stop, %d ACK, %d NACK" % (
                got["addr"] or 0, got["rw"], bytes(got["data"]).hex(" "), bytes(e["data"]).hex(" "),
                got["starts"], got["stops"], got["acks"], got["nacks"]))
            bad = decode_i2c(vcd, e, swap=True)
            check(n + " [SDA/SCL swapped must fail]", not (bad["addr"] == e["addr"] and bad["data"] == e["data"]),
                  "decoded addr %s data %s" % (bad["addr"], bytes(bad["data"]).hex(" ")))
    print("\n%d checks, %d failed" % (len(rows), len(fails)))
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
