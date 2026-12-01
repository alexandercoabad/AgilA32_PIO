# Official `pioasm` cross-check and unmodified Pico examples (Dec 2026) -- no change to `src/`

New:
- `tools/build_pioasm.sh`: builds the official `pioasm` from the Pico SDK at a pinned commit (`079c6f3`).
- `tools/pioasm_crosscheck.py`: official `pioasm -o json` vs `tools/pioasm.py` for every program in `pio/` and `pio/stock/`
  (instruction words, wrap points, side-set); `--emit DIR` saves the official output. Result: 36 programs in 30 files, 0 mismatches.
- `pio/stock/`: five pico-examples files copied verbatim (commit `0d62f75`, hashes in `pio/stock/README.md`).
- `test/test_pio_stock.py`, `test/Makefile.stock`: stock `uart_tx`, `uart_rx_mini`, `uart_rx`, `spi_cpha0`, `spi_cpha1` run on `pio.v` from the
  official assembler's words (5/5 pass); the UART TX and SPI runs also write VCDs that `tools/sigrok_check.py` decodes (now 10 captures, 20 checks).
- `.github/workflows/pio-tests.yaml`: installs `cmake bison flex`, new step "Official pioasm cross-check + unmodified Pico examples".

Fixed (found by the check):
- `tools/pioasm.py`: accepts `.pio_version 0`, skips `% lang { ... %}` code blocks, `assemble_all()` / `assemble(name=...)` for files with several
  programs (`assemble()` now refuses a multi-program file without `name`).
- `pio/i2c_slave_rx.pio`: `set x, (WRITE_BYTES + 1)` (parentheses; the official tool rejects the bare form; same machine words).
- `NOTICE.md`: `pio/uart_rx.pio` is the pico-examples `uart_rx` (framing-error variant), not `uart_rx_mini`; stock copies listed.
- `README.md`: AI disclosure now states the account and model settings (Free Claude account, Sonnet 5.5, Medium, Manual).

Local result: cross-check 0 mismatches, stock tests 5/5, sigrok 20 checks 0 failed. Not yet run on GitHub.
