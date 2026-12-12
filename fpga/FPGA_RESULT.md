# AgilA32 full chip on FPGA (synthesis + place-and-route)

Date: 12 Dec 2026. Source: src/ of repo at commit 7f4c8d2 (design.sv = all sources concatenated).
Tools: Yosys `synth_ecp5` + nextpnr-ecp5 (open source). Target: Lattice ECP5 LFE5U-85F, CABGA381.

| Item | Result |
|---|---|
| Top module | tt_um_agila32 (core + boot ROM + memory + QSPI engine + 2-SM PIO) |
| LUT4 | 25,419 |
| Flip-flops (TRELLIS_FF) | 3,432 |
| Carry cells (CCU2C) | 499 |
| Multiplier blocks | 1 (MULT18X18D) |
| Placed and routed | yes, 24 MHz target |
| Max frequency (nextpnr) | 32.20 MHz (PASS at 24 MHz) |

Scope: this is an FPGA implementation (timing closure at 24 MHz) of the whole chip; the whole chip was not run on a board.
Behaviour is checked by the RTL/gate-level testbenches (tb_boot_timeout etc.).
Run `sh fpga_ecp5_check.sh` to reproduce.

## Hardware run of the RV32I core (Tiny Tapeout FPGA board, 12 Dec 2026)
The RV32I core alone (not the PIO, QSPI engine or boot ROM; they do not fit) ran on the Tiny Tapeout FPGA breakout (iCE40UP5K) on a demoboard.
A program in its own 256-byte memory writes one character at a time to an output register that drives the demoboard's 7-segment display
(PILIPINAS AGILA32, about 0.3 s per character, repeating). Bitstream built by the GitHub `fpga` workflow of https://github.com/alexandercoabad/AgilA32_FPGA_core
(OSS CAD Suite, nextpnr: about 4,000 of 5,280 logic cells, about 16.75 MHz maximum), run at 2 MHz, set as the board's default project (config.ini);
it starts by itself at power-up. A video was recorded. The character table is the same 16 patterns as the ASIC's PILIPINAS AGILA32 image (roofed N, decimal point lit on I, A and 2), so the board matches the web simulator (confirmed on the video). Details: https://github.com/alexandercoabad/AgilA32_FPGA_core (HARDWARE_7SEG.md).
