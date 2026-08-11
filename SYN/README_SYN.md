# T18 Design Compiler flow

Run from the project root in the authorized TSRI T18 environment:

```sh
bash SYN/run_syn.sh
```

The default top is `CHIP`, containing the 23-pad, 8-bit-wide valid-only
interface.
The active design has one functional clock input, `clk`, constrained as `CLK`
at a period of 15 ns. `reset_n`, `ad_sel`, `data_in[7:0]`, `data_in_valid`, and
`serial_cs_n` are driven relative to the falling edge and captured at the
following rising edge. The four serial fields are captured together by
chip-boundary input staging registers; the decoder consumes that staged vector
one rising edge later. `data_out[7:0]` and
`data_out_valid` are launched by rising-edge registers and sampled externally
at the falling edge. There is no falling-edge functional register or external
ready signal.

Core retiming is enabled by default:

```sh
setenv ENABLE_RETIMING 1
bash SYN/run_syn.sh
```

The script applies `set_optimize_registers` only to the
`atconv_stream_core` design before running:

```text
compile_ultra -no_autoungroup
```

The `optimize_registers` design attribute causes `compile_ultra` to invoke
retiming for that selected subdesign. This follows the scoped DC flow and
avoids simultaneously enabling a second, global adaptive-retiming pass.
It protects every sequential cell outside `u_core`, including the reset
synchronizer, serial-input staging registers, command decoder, result FIFO,
result encoder, IRQ, and chip-interface cycle boundaries. Inside `u_core`, the
explicit `pool_pair` and `pool_vertical` registers are also protected from
retiming so synthesis cannot recreate the pool-row-mux-to-output path that
those boundaries cut. The selected mode is
`minimum_period_only`, synchronous transformation is `multiclass`, and the
delay threshold is the configured clock period.

For a non-retimed A/B baseline:

```sh
setenv ENABLE_RETIMING 0
bash SYN/run_syn.sh
```

Hold-time repair is enabled by default and is independent of retiming:

```sh
setenv ENABLE_HOLD_FIX 1
bash SYN/run_syn.sh
```

After the setup-driven `compile_ultra`, the flow saves
`00_timing_max_before_hold_fix.rpt` and
`00_timing_min_before_hold_fix.rpt`, applies `set_fix_hold CLK`, and runs:

```text
compile -incremental_mapping -only_hold_time
```

The final `04_timing_max.rpt` and `05_timing_min.rpt` are generated after that
hold-only pass. For an A/B diagnostic without buffer insertion, set
`ENABLE_HOLD_FIX=0`.

Save or rename the first run's `SYN/report` and `SYN/result` directories
before starting the second run because a new synthesis run overwrites files
with the same names.

The wrapper saves the complete console transcript as `SYN/dc_console.log` and
prints the DC exit status plus Error/Warning counts. `SYN/dc.tcl` also prints
configuration, library resolution, every RTL input, pre/post design checks,
clock and port constraints, ten worst max/min paths, hierarchical area, power,
all constraint violators, QoR, mapped cell counts, area, worst slack, retiming
scope, candidate/protected register counts, and the selected retiming mode.
The final report set also includes:

- `03a_units.rpt`: time and capacitance units from the loaded libraries.
- `03b_io_timing_assumptions.rpt`: clock, half-cycle edge, output delay, load,
  pad/core scope, and analysis level.
- `04a_timing_serial_output_max.rpt` and
  `05a_timing_serial_output_min.rpt`: the twenty worst serial-output paths.
- `04b_timing_irq_output_max.rpt` and
  `05b_timing_irq_output_min.rpt`: dedicated IRQ output paths.

Do not approve 40 pF package timing from `04_timing_max.rpt` alone. Confirm
that `03a_units.rpt` says the capacitance unit is pF, that
`03b_io_timing_assumptions.rpt` says `package_output_with_T18_pad`, and that
both dedicated serial-output reports have non-negative slack.
The retiming setup is saved in `SYN/report/00_retiming_setup.rpt`.
The script also records `SYN/result/CHIP.svf` (or
`serial_atconv_top.svf` for core-only mode) before analyze/elaborate and closes
it after writing the netlist. Preserve this encrypted guidance file with the
matching RTL and synthesized netlist for Formality.

Before running synthesis, provide the authorized library locations through
environment variables. No foundry installation path is stored in this
repository:

```sh
setenv T18_DB_DIR <authorized-standard-cell-db-directory>
setenv T18_PAD_DB <authorized-io-worst-case-db-file>
bash SYN/run_syn.sh
```

`T18_DB_DIR` must contain `slow.db`. The link-only database selected by
`T18_PAD_DB` must resolve `PDIDGZ` and `PDO16CDG`.

Do not substitute the pad Verilog simulation model for the `.db`. A temporary
core-only diagnostic run is available with:

```sh
setenv T18_DB_DIR <authorized-standard-cell-db-directory>
setenv SYNTH_WITH_PADS 0
bash SYN/run_syn.sh
```

Outputs are written below `SYN/report` and `SYN/result`. The result directory
contains DDC, mapped Verilog, SDF, and SDC handoff files. Core-only loading is
diagnostic only. The package-level 40 pF output load is the confirmed V93000
ATE load; verify with `report_units` that the loaded library capacitance unit
is pF. The initial external delays remain interface assumptions until matched
to the final tester timing set. Both max/setup and min/hold slack must be
non-negative before tape-out.
Synthesis hold repair is pre-CTS only; APR must still perform hold optimization
after clock-tree synthesis and pass post-route min timing.

Retiming moves existing registers; it does not insert a new pipeline stage.
If the reported critical loop cannot meet 15 ns, RTL pipelining or datapath
restructuring is still required. A retimed netlist must pass SDF POSTSIM and,
when available, sequential equivalence checking before it is accepted.

The script intentionally rejects a missing pad library or a signal-pad count
other than 23. The two reset synchronizer flops are marked `async_reg` and
`dont_retime`, but are not `dont_touch`, so they must still map from generic
SEQGENs to T18 cells. There is no asynchronous data FIFO or functional CDC
logic to constrain away. Retiming protection is applied separately to
non-core cycle boundaries and the explicit pooling pipeline registers.

`reset_n` is timed as a falling-edge-referenced package input. Its synchronized
copy controls ordinary functional state, while the raw pin drives only the
explicit clear-pin FIFO, encoder, and 13-bit decoder pixel-counter state. It is
neither an ideal network nor a false path. Confirm package input timing and all
mapped clear-flop recovery/removal checks in synthesis and post-route STA.

Before writing handoff files, the flow writes
`00_reset_sync_postcompile.rpt` and requires exactly two mapped synchronizer
registers. It also writes `00_unmapped_cells_postcompile.rpt` and rejects any
remaining unmapped cell. A `CHIP_syn.v` containing `\**SEQGEN**` is not an
acceptable gate-level netlist.

For v23 it also writes `00_fifo_mapping_postcompile.rpt`. Synthesis stops
unless `u_tx_fifo` has exactly five write-pointer and five read-pointer
registers and no obsolete `count` cells, and unless the encoder retains its
mapped `active`, two-bit `byte_index`, and `data_out_valid` state. It also
requires all thirteen `u_decoder/pixel_count` bits to map to DFFR/DFFS-family
asynchronous-control cells. A DFFS cell is valid when DC uses its inverted QN
output to implement a logical clear. POSTSIM requires the matching v23 schema stamp, so a stale
pre-v23 netlist cannot be reused accidentally.
