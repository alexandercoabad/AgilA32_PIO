# Independent decoding with sigrok (Nov 2026) -- no change to `src/`

New:
- `test/test_pio_sigrok.py`, `test/Makefile.sigrok`: cocotb bench (same `PioBus`/`World` as the protocol tests) that runs UART TX,
  SPI modes 0-3 and I2C write/read on `pio.v` and writes every pad per clock to `sigrok_out/<name>.vcd` (+ `.json` with the payload).
- `tools/sigrok_check.py`: runs `sigrok-cli` (decoders `uart`, `spi`, `i2c`) on each VCD and compares the decoded bytes, START/STOP/ACK/NAK
  counts and address with the payload. Every capture is also decoded with a wrong setting (baud x1.5, MOSI/MISO swapped, SDA/SCL
  swapped) that must not reproduce the payload.
- `.github/workflows/pio-tests.yaml`: installs `sigrok-cli` and runs the two steps above (new step "Independent decoding (sigrok)").

Local result (sigrok-cli 0.7.2): 14 checks, 0 failed (7 captures + 7 negative checks). The CI step has not run on GitHub yet.

Limits: simulated RTL pads only (no gate delays or analogue effects); SPI has no chip select; the CPOL = 1 captures start at the idle level
(the testbench forces SCK high before PIO owns the pad). VCD files are git-ignored.
