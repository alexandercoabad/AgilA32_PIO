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

Scope: this is an FPGA implementation (timing closure at 24 MHz), not a run on a physical board.
Behaviour is checked by the RTL/gate-level testbenches (tb_boot_timeout etc.).
Run `sh fpga_ecp5_check.sh` to reproduce.
