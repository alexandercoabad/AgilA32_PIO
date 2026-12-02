# eqy: RTL vs final netlist (Dec 2026) -- experimental, partial, no change to `src/`

New: `formal/eqy/` (`agila.eqy`, `make_cells.py`, `reset_init.v`, `run.sh`, `expected_unproven.txt`, `README.md`) and the manual workflow
`.github/workflows/eqy.yaml` (input: run id of a finished `gds` run).

Local result (Yosys/eqy 0.43 built from source, netlist from `tt_submission_4.zip`): 151 of 152 partitions proved; partition
`tt_um_agila32.mem_we` (CPU, RAM, QSPI, 2,367 bits) not proved, counterexample trace not inspected. It is not a full equivalence proof.
`run.sh` passes only while exactly that partition is unproven. The workflow has not run on GitHub; the netlist artifact name `tt_submission`
is an assumption.
