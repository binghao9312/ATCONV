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
- `SYN/`: Design Compiler source flow. Generated netlists, SDF, reports, and
  foundry libraries are intentionally excluded.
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
SDF, SVF, and simulation executables are not part of this repository.
