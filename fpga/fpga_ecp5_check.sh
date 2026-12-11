#!/bin/sh
# Full-chip FPGA implementation check (Lattice ECP5 LFE5U-85F), open-source flow.
# Needs: yosys, nextpnr-ecp5.  design.sv = all src/*.v with the two .vh files inlined.
yosys -q -p "read_verilog -sv design.sv; synth_ecp5 -top tt_um_agila32 -json agila32.json; tee -o stat.txt stat"
nextpnr-ecp5 --85k --package CABGA381 --json agila32.json --freq 24 --seed 1 --timing-allow-fail 2>&1 | tee pnr.log | grep -E "Max frequency|utilisation|TRELLIS_FF|LUT4"
