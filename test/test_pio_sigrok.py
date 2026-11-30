"""Waveform export for independent decoding with sigrok (see tools/sigrok_check.py).

Runs the Pico SDK UART TX, SPI (modes 0-3) and I2C (write, read) programs on pio.v with the same bench as
test_pio_protocols.py, but records every pad per clock and writes it as a VCD file.  The expected
payload goes next to it as JSON.  Nothing is asserted about the waveform here: the
decoding and the comparison are done by sigrok-cli (a third-party decoder that knows nothing
about this design) in tools/sigrok_check.py.

    cd test && make -f Makefile.sigrok && python3 ../tools/sigrok_check.py sigrok_out
"""
import json
import os

import cocotb
from cocotb.triggers import ClockCycles

from pio_tb_lib import (SpiSlave, I2cSlave, R_PIN_OWN, FIFO_DEPTH)
import pio_i2c
from test_pio_protocols import setup, load_src, i2c_setup, i2c_run, SPI_PROGS, uart_tx_run

OUT = os.environ.get("SIGROK_OUT") or "sigrok_out"
CLK_NS = 20                                   # setup() clocks the PIO at 50 MHz
CLK_HZ = int(1e9 / CLK_NS)


def write_vcd(name, channels, expect):
    """channels: {name: [0/1 per clock]}.  Writes <name>.vcd (1 ns timescale) and <name>.json."""
    os.makedirs(OUT, exist_ok=True)
    names = list(channels)
    n = min(len(v) for v in channels.values())
    ids = {c: chr(33 + i) for i, c in enumerate(names)}
    with open(os.path.join(OUT, name + ".vcd"), "w") as f:
        f.write("$timescale 1 ns $end\n$scope module pio $end\n")
        for c in names:
            f.write("$var wire 1 %s %s $end\n" % (ids[c], c))
        f.write("$upscope $end\n$enddefinitions $end\n")
        prev = {}
        for t in range(n):
            ch = [c for c in names if channels[c][t] != prev.get(c)]
            if ch:
                f.write("#%d\n" % (t * CLK_NS))
                for c in ch:
                    f.write("%d%s\n" % (channels[c][t], ids[c]))
                    prev[c] = channels[c][t]
        f.write("#%d\n" % (n * CLK_NS))
    expect = dict(expect, samplerate=CLK_HZ)
    with open(os.path.join(OUT, name + ".json"), "w") as f:
        json.dump(expect, f)


class Probe:
    """Records the MISO pad (driven by the slave model) every clock."""
    def __init__(self, pin, world):
        self.pin = pin
        self.tr = [0] * len(world.out_trace)       # the World started earlier: keep both traces aligned

    def step(self, w):
        self.tr.append((w.ext_in >> self.pin) & 1)


@cocotb.test()
async def export_uart(dut):
    """UART TX, 8N1, 32 clk/bit (1.5625 Mbaud at 50 MHz), 7 bytes."""
    data = [0x55, 0xA5, 0x00, 0xFF, 0x3C, 0xC3, 0x81]
    (got, problems), tr = await uart_tx_run(dut, (4, 0), 32, data)
    assert not problems and got == data, problems
    write_vcd("uart", {"TXD": tr}, {"kind": "uart", "baud": CLK_HZ // 32, "tx": data})


SPI_CASES = {0: ([0xA5, 0x3C, 0xFF, 0x00], [0xC3, 0x5A, 0x81, 0x7E]),
             1: ([0x96, 0x69, 0xF0, 0x0F], [0xA1, 0x1A, 0xFF, 0x00]),
             2: ([0x12, 0x34, 0xAB, 0xCD], [0x0F, 0xF0, 0x55, 0xAA]),
             3: ([0x80, 0x01, 0x7F, 0xFE], [0xDE, 0xAD, 0xBE, 0xEF])}


async def spi_export(dut, mode):
    """SPI master, MOSI and MISO both carry data (one World per test, so nothing else drives the pads)."""
    tx, miso = SPI_CASES[mode]
    bus, world = await setup(dut)
    prog = load_src(SPI_PROGS[mode])
    await bus.load_program(prog)
    await bus.sm_setup(0, prog, out_base=0, out_count=1, side_base=1, in_base=2,
                       set_base=1, set_count=1, autopull=True, pull_thresh=8,
                       autopush=True, push_thresh=8, out_right=False, in_right=False,
                       div=(4, 0))
    if mode >> 1:
        await bus.force(0, 0xF001)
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
    assert slave.mosi_bytes == tx and got == miso
    mosi, sck, mi = world.bit_trace(0), world.bit_trace(1), probe.tr
    # CPOL = 1: SCK sits at 0 until the testbench forces it high before handing the pad to PIO.  That
    # setup step is not part of the protocol (a logic analyser would be armed on the idle level), so the
    # capture starts at the first clock where SCK is at its idle level.
    t0 = sck.index(1) if mode >> 1 else 0
    write_vcd("spi_mode%d" % mode,
              {"MOSI": mosi[t0:], "SCK": sck[t0:], "MISO": mi[t0:]},
              {"kind": "spi", "mode": mode, "mosi": tx, "miso": miso})


@cocotb.test()
async def export_spi_mode0(dut):
    await spi_export(dut, 0)


@cocotb.test()
async def export_spi_mode1(dut):
    await spi_export(dut, 1)


@cocotb.test()
async def export_spi_mode2(dut):
    await spi_export(dut, 2)


@cocotb.test()
async def export_spi_mode3(dut):
    await spi_export(dut, 3)


async def i2c_export(dut, name, slave, words, expect):
    bus, world = await i2c_setup(dut, slave)
    await i2c_run(dut, bus, words, slave, 1, 4)
    sda = [b & 1 for b in world.bus_trace]
    scl = [(b >> 1) & 1 for b in world.bus_trace]
    write_vcd(name, {"SDA": sda, "SCL": scl}, dict(expect, kind="i2c"))


@cocotb.test()
async def export_i2c_write(dut):
    data = [0xDE, 0xAD, 0x5A]
    await i2c_export(dut, "i2c_write", I2cSlave(addr=0x50), pio_i2c.write_transaction(0x50, data),
                     {"addr": 0x50, "rw": "write", "data": data})


@cocotb.test()
async def export_i2c_read(dut):
    data = [0x11, 0x80, 0xFE]
    await i2c_export(dut, "i2c_read", I2cSlave(addr=0x50, read_bytes=data), pio_i2c.read_transaction(0x50, 3),
                     {"addr": 0x50, "rw": "read", "data": data})
