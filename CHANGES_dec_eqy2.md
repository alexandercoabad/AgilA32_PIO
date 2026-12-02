# eqy result on GitHub (2 Dec 2026)
Manual `eqy` workflow ran on GitHub: 151 / 152 partitions proved, `tt_um_agila32.mem_we` (CPU, RAM, QSPI) unproven, 3 min 34 s -- same as local.
Changed: README bullet, docs/info.md paragraph, formal/eqy/README.md wording, eqy.yaml also uploads the whole `agila/` work directory (to read the counterexample).
Counterexample read from the GitHub logs: fails at frame 0; the only differing signal is u_core.mem_size[1] (binary in RTL, one-hot in the netlist) -> artefact of the FSM re-encoding, not a logic difference (not proved). README, info.md and formal/eqy/README.md explain this.
