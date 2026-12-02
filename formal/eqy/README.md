# RTL vs final netlist with eqy (partial)

`run.sh <netlist.v>` compares the RTL in `src/` with the final Tiny Tapeout netlist (`tt_um_agila32.v` from the `gds` run's `tt_submission`
artifact) using eqy (Yosys equivalence checking, OSS CAD Suite) with SymbiYosys `abc pdr` as the engine.

## Result (2 Dec 2026; the GitHub workflow gave the same 151 / 152 in 3 min 34 s; the numbers below are from the local run, Yosys 0.43 + eqy 0.43 + sby, netlist of the 8x4 submission: 31.7k cells, 3,433 flops)

- **151 of 152 partitions proved**, 1 not proved. About 1.5 minutes for the 151, about 4.5 minutes more for the unproven one.
- Proved: 943 of 3,310 partition bits (28 %): the PIO instruction memory (`u_pio.imem`), the state-machine registers and FIFOs not tied to the
  CPU bus, the input synchronisers, the pin multiplexing and the pad outputs (`uo_out`, `uio_out`, `uio_oe`, LEDs).
- **Not proved:** partition `tt_um_agila32.mem_we` (2,367 bits): the CPU register file and datapath (`u_core.*`), the 32-word RAM
  (`u_mem.ram_words`), the QSPI engine (`u_mem.u_qspi`) and the part of the PIO connected to the CPU bus. PDR reports a counterexample at the start state (frame 0), before any clock edge. In the trace of the GitHub run
  exactly one of about 7,900 compared signals differs: `u_core.mem_size[1]` (RTL 1, netlist 0). The RTL register is a 2-bit binary number,
  the netlist has it one-hot (one flop per value), so eqy compares a binary bit with a one-hot bit because the names are equal. This is
  very likely an **artefact of the encoding, not a logic difference**, but it is not proved: the check stops at the first mismatch and the
  other three re-encoded registers are not yet checked.
- Probable cause of the artefact: eqy matches registers by name. 3,395 of the 3,433 netlist flops match an RTL register by name; 38
  do not (44 RTL flops have no counterpart). Yosys re-encoded four state machines one-hot (`u_core.state`, `u_core.mem_size`,
  `u_mem.u_qspi.data_bits`, `u_mem.u_qspi.half_period_r`) and merged some duplicate registers, which then have no name. Those flops sit in the
  unproven partition. Giving every flop its reset value as start value (`reset_init.v`) did not change the result.

So this is **not** an equivalence proof of the whole design. It does show that the part of the logic that can be matched register by register is
the same in RTL and netlist, and it is a start for a full proof.

## How to close it
1. Get the counterexample (the GitHub OSS CAD Suite includes the `yices` solver, so eqy shows the trace in `eqy.log` / the partition logs).
2. If it is the state encoding: describe it to eqy with a `[recode]` section, or keep the encoding in the RTL
   (`(* fsm_encoding = "none" *)` on the four state registers) at the next GDS run, which would also make the register names match.
3. Remove `tt_um_agila32.mem_we` from `expected_unproven.txt` when it proves.

## Files
- `agila.eqy`: gold = RTL, gate = netlist + cell models, script (`prep -flatten`, `memory_map`, `splitnets`, reset values, `async2sync`).
  `splitnets` is what makes the RTL vectors match the netlist's one-wire-per-bit names (`u_pio.sync2[3]`).
- `make_cells.py`: functional Verilog models of the 36 cell types the netlist uses, generated from the IHP liberty file with Yosys; also
  removes fill / decap instances. `run.sh` fetches the PDK liberty file (pinned commit) unless `STDCELL_LIB` points to one.
- `run.sh`: runs everything and exits 0 only while the unproven partitions are exactly those in `expected_unproven.txt`, 1 if any other
  partition fails or eqy does not run every partition.
- `.github/workflows/eqy.yaml`: manual workflow; input is the run id of a finished `gds` run (artifact `tt_submission`, name not verified).
  Ran on GitHub on 2 Dec 2026 (OSS CAD Suite): 151 / 152 proved, `mem_we` unproven, as expected. The first local runs used a source build of Yosys / eqy 0.43.
