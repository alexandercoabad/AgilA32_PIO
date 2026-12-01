"""Unmodified Raspberry Pi example programs, assembled by the official `pioasm`, run on pio.v.

The words loaded into the instruction memory come from the official `pioasm` (its JSON output, written by
`tools/pioasm_crosscheck.py --emit test/stock_official`), not from tools/pioasm.py, and the source files in
pio/stock/ are byte-for-byte the pico-examples files (see pio/stock/README.md).  So neither this project's
assembler nor any edited source is in the loop.  UART TX and SPI modes 0/1 are also exported as VCD for
sigrok (tools/sigrok_check.py), UART RX is checked from the received bytes.

    PIOASM=$(sh tools/build_pioasm.sh) python3 tools/pioasm_crosscheck.py --emit test/stock_official
    cd test && make -f Makefile.stock
"""
import json
import os

import cocotb
from cocotb.triggers import ClockCycles

from pio_tb_lib import (SerialSource, SpiSlave, decode_uart, R_PIN_OWN, R_IRQ, FIFO_DEPTH)
from pioasm import Program
from test_pio_protocols import setup, collect_rx
from test_pio_sigrok import write_vcd, Probe, SPI_CASES, CLK_HZ

STOCK = os.environ.get("STOCK_OFFICIAL") or "stock_official"


def official(file, name):
    """Program built from the official pioasm's JSON output for `name` in pio/stock/<file>."""
    path = os.path.join(STOCK, "stock__" + file + ".json")
    assert os.path.exists(path), "run tools/pioasm_crosscheck.py --emit %s first" % STOCK
    d = json.load(open(path))
    j = next(p for p in d["programs"] if p["name"] == name)
    p = Program(name)
    p.instrs = [int(i["hex"], 16) for i in j["instructions"]]
    p.wrap_target, p.wrap = j["wrapTarget"], j["wrap"]
    sd = j["sideset"] or {"size": 0, "optional": False, "pindirs": False}
    p.side_opt, p.side_pindirs = bool(sd["optional"]), bool(sd["pindirs"])
    p.side_n = sd["size"] - int(sd["optional"]) if sd["size"] else 0
    return p


@cocotb.test()
async def test_stock_uart_tx(dut):
    """pico-examples `uart_tx` (unmodified, official pioasm): exact 8N1 waveform at 32 clk/bit; sigrok decodes it too."""
    data = [0x55, 0xA5, 0x00, 0xFF, 0x3C, 0xC3, 0x81]
    bus, world = await setup(dut)
    prog = official("uart_tx.pio", "uart_tx")
    await bus.load_program(prog)
    await bus.sm_setup(0, prog, out_base=0, out_count=1, set_base=0, set_count=1, side_base=0,
                       out_right=True, div=(4, 0))
    await bus.force(0, 0xE001)                      # set pins, 1  (idle high before PIO owns the pad)
    await bus.write(R_PIN_OWN, 0x1)
    await bus.set_enable(0)
    for b in data:
        await bus.tx_put_blocking(0, b)
    await ClockCycles(dut.clk, 32 * 10 * (FIFO_DEPTH + 1) + 40)
    tr = world.bit_trace(0)
    got, problems = decode_uart(tr, 32, nframes=len(data))
    assert not problems, problems
    assert got == data, [hex(g) for g in got]
    write_vcd("stock_uart", {"TXD": tr}, {"kind": "uart", "baud": CLK_HZ // 32, "tx": data})


async def rx_run(dut, name, autopush):
    bus, world = await setup(dut)
    prog = official("uart_rx.pio", name)
    await bus.load_program(prog)
    kw = dict(autopush=True, push_thresh=8) if autopush else {}
    await bus.sm_setup(0, prog, in_base=0, jmp_pin=0, in_right=True, **kw)
    src = SerialSource(0)
    world.devs.append(src)
    world.ext_in |= 1
    await ClockCycles(dut.clk, 4)
    await bus.set_enable(0)
    data = [0x5A, 0xC3, 0x81, 0x00, 0xFF, 0x18, 0xE7]
    for b in data:
        src.add_uart_frame(b, 8.0)
    got = await collect_rx(bus, 0, len(data))
    assert got == data, [hex(g) for g in got]
    assert (await bus.read(R_IRQ)) & 0x10 == 0, "no framing error expected"


@cocotb.test()
async def test_stock_uart_rx_mini(dut):
    """pico-examples `uart_rx_mini` (unmodified; autopush at 8 bits): 7 back-to-back frames."""
    await rx_run(dut, "uart_rx_mini", True)


@cocotb.test()
async def test_stock_uart_rx(dut):
    """pico-examples `uart_rx` (unmodified; explicit push, framing-error handling): 7 back-to-back frames."""
    await rx_run(dut, "uart_rx", False)


async def spi_stock(dut, mode):
    tx, miso = SPI_CASES[mode]
    bus, world = await setup(dut)
    prog = official("spi.pio", "spi_cpha%d" % mode)
    await bus.load_program(prog)
    await bus.sm_setup(0, prog, out_base=0, out_count=1, side_base=1, in_base=2, set_base=1, set_count=1,
                       autopull=True, pull_thresh=8, autopush=True, push_thresh=8,
                       out_right=False, in_right=False, div=(4, 0))
    slave, probe = SpiSlave(mode, miso), Probe(2, world)
    world.devs += [slave, probe]
    await bus.write(R_PIN_OWN, 0b011)
    await bus.set_enable(0)
    got, sent = [], 0
    for _ in range(20000):
        if sent < len(tx) and await bus.tx_level(0) < FIFO_DEPTH:
            await bus.tx_put(0, tx[sent] << 24)
            sent += 1
        if await bus.rx_level(0):
            got.append((await bus.rx_get(0)) & 0xFF)
        if len(got) == len(tx):
            break
    await ClockCycles(dut.clk, 64)
    assert slave.mosi_bytes == tx, [hex(b) for b in slave.mosi_bytes]
    assert got == miso, [hex(b) for b in got]
    write_vcd("stock_spi_mode%d" % mode,
              {"MOSI": world.bit_trace(0), "SCK": world.bit_trace(1), "MISO": probe.tr},
              {"kind": "spi", "mode": mode, "mosi": tx, "miso": miso})


@cocotb.test()
async def test_stock_spi_cpha0(dut):
    """pico-examples `spi_cpha0` (unmodified): MOSI bytes at the slave, MISO bytes in the RX FIFO."""
    await spi_stock(dut, 0)


@cocotb.test()
async def test_stock_spi_cpha1(dut):
    """pico-examples `spi_cpha1` (unmodified)."""
    await spi_stock(dut, 1)
