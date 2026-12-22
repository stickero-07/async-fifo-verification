# Async FIFO Verification

A dual-clock asynchronous FIFO in SystemVerilog and a testbench for it, written without UVM. The FIFO follows the design in Clifford Cummings' SNUG 2002 paper: Gray-coded pointers, two-flop synchronizers, and registered full and empty flags. The default size is 16 words of 8 bits.

This is a work in progress. The design and a first smoke test exist; the self-checking testbench is next.

## Design

```
   wclk domain                                    rclk domain

 winc,wdata --> [write pointer] --> memory --> rdata
                      |            16 x 8         [read pointer] <-- rinc
                      |                                  |
                      +-- wptr_gray --> [FF][FF] --> rq2_wptr --> rempty
                                                         |
   wfull <-- wq2_rptr <-- [FF][FF] <-- rptr_gray --------+
```

The ports, flag behavior and reset rules are in [docs/spec.md](docs/spec.md).

## Files

- `rtl/async_fifo.sv`: the FIFO
- `tb/tb_top.sv`: smoke testbench
- `docs/spec.md`: design spec

## How to run

On [EDA Playground](https://www.edaplayground.com):

1. Paste `rtl/async_fifo.sv` into the design pane and `tb/tb_top.sv` into the testbench pane.
2. Select Synopsys VCS.
3. For waveforms, add `+WAVES` to Run Options and tick "Open EPWave after run".
4. Run. The log ends with `RESULT: PASS` or `RESULT: FAIL`.

## Results so far

Smoke test on Synopsys VCS X-2025.06-SP1, with a 10 ns write clock and a 14 ns read clock: PASS. It checks that:

- reset sets the flags without needing a clock edge
- the FIFO is empty and not full after reset
- one word written is read back correctly
- the FIFO is empty again after that read

## Status

- [x] Spec, RTL and smoke test
- [ ] Self-checking testbench with a scoreboard and directed tests
- [ ] Random tests, five clock ratios, regression script
- [ ] Assertions and functional coverage
- [ ] Bug injection

## Limitations

- The smoke test does one write and one read. It does not fill the FIFO, write while full, read while empty, or reset during traffic.
- RTL simulation does not model metastability, and there is no CDC signoff, formal proof, synthesis or gate-level simulation.
- Both sides share one reset.

## Reference

Clifford E. Cummings, "Simulation and Synthesis Techniques for Asynchronous FIFO Design," SNUG 2002.
