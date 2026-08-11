# Original 4ROW DC evidence

These reports correspond to the original 4ROW RTL whose normalized-LF
`RTL/atconv_stream_core.v` SHA-256 is:

```text
AA66D2A9D52D670BA8513CFB2EB5F90630AF05406E4464419D51B0B88611DA74
```

## `baseline/`

This is the original A/B synthesis baseline produced by Design Compiler
Q-2019.12 with `lsi_10k.db`:

- 15.0 ns clock and 0.2 ns uncertainty.
- Rising-edge-referenced 2.0 ns input/output delays.
- Core-only output load value 0.1.
- All architectural registers protected from retiming.

It reports +0.00485229 ns max slack, +1.2476 ns min slack, 57,826 generic area
units, 15,224 cells, and 6.3805 uW switching-only power. This baseline is useful
for the 4ROW architectural comparison, but it is not the intended half-cycle
package interface and is not T18 sign-off.

## `output_timing_audit/`

This audit reads the exact baseline mapped DDC and replaces its output timing
constraints with the production serial interface:

- 15.0 ns period.
- 0.2 ns uncertainty.
- Rising-edge output launch and falling-edge external capture.
- 2.0 ns maximum and 0.0 ns minimum output delay.

`00_units.rpt` reports a capacitance unit of `1e-16 F`, or 0.1 ff. The corrected
half-cycle report with the original small generic load has +3.872470 ns worst
serial-output setup slack.

For audit transparency, `04_*` and `05_*` apply the true generic-library numeric
equivalent of 40 pF: `40 pF / 0.1 ff = 400000` load units. The enormous setup
failure is expected because this is a core-only generic netlist with no output
pad. It cannot predict T18 pad drive strength and must not be quoted as T18
slack.

## Tape-out status

These artifacts do **not** demonstrate that 15 ns + half-cycle + 2 ns + 40 pF
passes tape-out. The required evidence is an authorized T18 `CHIP` synthesis
and post-route STA run with pad cells, verified capacitance units, and
non-negative serial-output max/min slack. The public `SYN/dc.tcl` is configured
to generate those dedicated reports when run in that environment.
