# ATCONV 4ROW RTL

This repository contains the original four-row line-buffer implementation of
the byte-wide, single-clock ATCONV design used as the baseline in the 2026-08-10
line-buffer comparison.

The exported `RTL/atconv_stream_core.v` has SHA-256:

```text
AA66D2A9D52D670BA8513CFB2EB5F90630AF05406E4464419D51B0B88611DA74
```

Its vertical storage is four 68 x 13-bit register rows (`line1` through
`line4`). It is the tested 4ROW baseline, not the six-bank pointer experiment
and not the later fixed-delay redesign.

## Contents

- `RTL/`: synthesizable design and pad wrapper.
- `PRESIM/`: RTL/FIFO/pad-stub testbenches, VCS runners, and file lists.
- `SYN/`: Design Compiler source flow. Generated netlists, SDF, and foundry
  libraries are intentionally excluded.
- `reports/4row_generic/`: selected, sanitized DC reports for this exact 4ROW
  snapshot, including full max/min timing and dedicated serial-output paths.
- `data/`: input image and Layer-0/Layer-1 golden vectors required by PRESIM.

## Verification baseline

The isolated workstation regression for this snapshot passed:

```text
Layer 0 count=4096 errors=0
Layer 1 count=1024 errors=0 bytes=4096
Decoder pixels=4624 protocol_error=0
Drain cycles=12 irq=1
```

Run the RTL regression from the repository root in an environment with VCS:

```sh
bash PRESIM/run_presim.sh
```

## Published DC evidence

The checked-in reports are evidence for the original 4ROW snapshot, but they
are not a T18 tape-out sign-off. The original comparison used Synopsys
`lsi_10k`, an ideal clock, rising-edge I/O delays, and a small core-only output
load. Its PPA summary is:

| Metric | 4ROW generic result |
|---|---:|
| Clock period | 15.0 ns |
| Whole-design max slack | +0.00485229 ns |
| Whole-design min slack | +1.2476 ns |
| Cell area | 57,826 generic area units |
| Leaf cells | 15,224 |
| Estimated switching power | 6.3805 uW |

The power library has no characterized internal or leakage power, so the power
number is switching-only and must not be compared with T18 sign-off power.

The same mapped 4ROW DDC was also re-constrained after mapping to the actual
serial-output edge relationship: 15 ns clock, 0.2 ns uncertainty, rising-edge
launch, falling-edge capture, and 2 ns maximum output delay. With the original
small generic load, the worst serial-output setup path is
`u_encoder/data_out_valid_reg -> data_out_valid` with +3.872470 ns slack. See
[`02_output_halfcycle_generic_max.rpt`](reports/4row_generic/output_timing_audit/02_output_halfcycle_generic_max.rpt).

`report_units` proves that the generic library capacitance unit is 0.1 ff. A
literal 40 pF therefore requires a load value of 400,000, not 40. The resulting
core-only stress test has -58316.035156 ns worst output setup slack. This is not
a T18 pad result; it proves that a core-only generic cell cannot be used to
judge the package load. The complete diagnostic is in
[`04_output_40pf_generic_stress_max.rpt`](reports/4row_generic/output_timing_audit/04_output_40pf_generic_stress_max.rpt).

Consequently, **15 ns + half-cycle + 2 ns + 40 pF is not yet demonstrated for
tape-out by these reports**. A valid decision requires a `CHIP` run with the
authorized T18 standard-cell and pad timing databases, followed by post-route
STA. `SYN/dc.tcl` now writes dedicated serial-output max/min reports plus a unit
and I/O-assumption manifest on every official run.

## Synthesis library setup

Foundry installation paths are not included. Set the authorized library
locations in the shell before invoking synthesis:

```sh
setenv T18_DB_DIR <authorized-standard-cell-db-directory>
setenv T18_PAD_DB <authorized-io-worst-case-db-file>
bash SYN/run_syn.sh
```

For a core-only diagnostic, `T18_PAD_DB` is not required:

```sh
setenv T18_DB_DIR <authorized-standard-cell-db-directory>
setenv SYNTH_WITH_PADS 0
bash SYN/run_syn.sh
```

The process kit, standard-cell databases, pad databases, generated DDC/netlist,
SDF, SVF, and simulation executables are not part of this repository. Selected
sanitized text reports are tracked under `reports/`.
