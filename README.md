# ATCONV V24 fixed-delay RTL

This branch contains the V24 APR timing redesign of the byte-wide,
single-clock ATCONV design. The original four-row baseline remains on `main`.

The workstation-tested V24 source hashes are:

```text
RTL/atconv_stream_core.v  206A068897AC8DB2E0079D361B30D13AD592F2EAD266CEAE2A1AC85FCEF257D7
RTL/serial_atconv_top.v   E014DAB640A9BAB799D0A11EF5523B6B53F03554CFEBA614345B1CD200335A1B
RTL/sync_serial_fifo.v    FB6C3B3BE341063E514B97FCCB6B97DB85FF182E26C0A08CE7F562582B14ACC6
```

V24 replaces column-addressed row storage with a 272-pixel fixed delay. Taps
135 and 271 provide y-2 and y-4 without a 68-entry column mux. Local input,
convolution-sum, and pool-max pipeline boundaries cut the APR timing cones.
The fixed-rate TX path is always ready after PRESIM proved zero FIFO-full and
zero core-stall cycles.

## Contents

- `RTL/`: synthesizable design and pad wrapper.
- `PRESIM/`: RTL/FIFO/pad-stub testbenches, VCS runners, and file lists.
- `SYN/`: Design Compiler source flow. Generated netlists, SDF, reports, and
  foundry libraries are intentionally excluded.
- `data/`: input image and Layer-0/Layer-1 golden vectors required by PRESIM.

## Verification baseline

The isolated workstation regression for this exact RTL passed:

```text
Layer 0 count=4096 errors=0
Layer 1 count=1024 errors=0 bytes=4096
Decoder pixels=4624 protocol_error=0
Drain cycles=15 irq=1
```

Ten mapped functional runs with different randomized legal 0/1 power-up
states also passed 1,024 Layer-1 results with zero errors. With the generic
comparison library and the same 15 ns target, synthesis reported +0.1269 ns
setup slack, +0.8358 ns hold slack, 52,347 area units, and zero violating
paths. These are controlled comparison numbers, not process signoff.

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
