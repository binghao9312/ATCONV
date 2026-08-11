# PRESIM

PRESIM is self-contained with respect to simulation sources: it uses RTL,
golden data, and the local functional pad stub. It does not read
`SYN/result`, T18 standard-cell models, or SDF files.

Run the single entry point:

```sh
cd PRESIM
module load vcs
bsub -Ip bash run_presim.sh
```

The runner first verifies the wrap-bit FIFO at empty/full boundaries,
including a simultaneous read/write while full, ordering, clear, and X-state
checks. It then executes both system regressions with the same fixed-cycle TB.
The core run instantiates
`serial_atconv_top`; the wrapper run instantiates the 23-pad `CHIP` through
functional pad stubs.

Each regression deletes only its own generated build directory before
compiling, so stale VCS objects cannot mask source, file-list, or option
changes. RTL, testbench, and data inputs are never removed.

`serial_cs_n`, `ad_sel`, `data_in[7:0]`, and `data_in_valid` pass through one
shared input staging cycle before decoding. The TB therefore verifies both
byte alignment and continuous one-byte-per-clock throughput across that stage.

The legal input pattern contains no ready observation or retry:

- `FRAME_BEGIN`;
- `PIXEL_STREAM`;
- 9248 valid bytes representing a tester-generated 68x68 padded frame;
- `END_INPUT`;
- fixed idle clocks while autonomous output packets complete.

The TB compares all Layer 0 and Layer 1 golden values, explicit output
addresses, four consecutive valid bytes per packet, sticky IRQ, and
`protocol_error=0`.

The testbench explicitly checks reset synchronization (`00` while asserted,
then `11` after release) and rejects unknown/non-idle outputs before sending
commands. Its drain loop treats `irq=x` as unfinished instead of accidentally
ending the test.

`PRESIM/build/core/ate_cycle_trace.csv` and
`PRESIM/build/pad_stub/ate_cycle_trace.csv` record every pin-level cycle for
their respective regressions. Mask output values while reset is asserted.
After reset release, use `data_out_valid=0` rows as V93000 `X` compare cycles
and compare all output bits in valid rows.
