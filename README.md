# Async FIFO Verification

A dual-clock asynchronous FIFO in SystemVerilog and a testbench for it, written without UVM. The FIFO follows the design in Clifford Cummings' SNUG 2002 paper: Gray-coded pointers, two-flop synchronizers, and registered full and empty flags. The default size is 16 words of 8 bits.

This is a work in progress. The design and a self-checking testbench with four directed tests exist; random tests and a regression script are next.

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
- `tb/tb_top.sv`: self-checking testbench and tests
- `docs/spec.md`: design spec

## How to run

On [EDA Playground](https://www.edaplayground.com):

1. Paste `rtl/async_fifo.sv` into the design pane and `tb/tb_top.sv` into the testbench pane.
2. Select Synopsys VCS.
3. For waveforms, add `+WAVES` to Run Options and tick "Open EPWave after run".
4. Run. The log ends with `RESULT: PASS` or `RESULT: FAIL`.

All four tests run by default. Other Run Options:

- `+TEST=fill_and_overflow` runs one test
- `+WPER_NS=10 +RPER_NS=37 +RPHASE_NS=0` sets the clock periods and the read clock offset

## Testbench

Two monitors watch the pins. Each accepted write puts its word in a queue, and each accepted read takes the oldest word out and compares it with `rdata`. A semaphore stops both monitors changing the queue at once, since the two clocks can have edges at the same time. A watchdog ends the run if it hangs.

| Test | What it does |
|---|---|
| `reset_smoke` | checks the flags after reset, tries a read while empty and a write while full |
| `basic_order` | writes 5 words and reads them back in order |
| `fill_and_overflow` | tries 20 writes in a row and checks that exactly 16 are accepted |
| `drain_and_underflow` | writes 10 words, tries 14 reads and checks that exactly 10 are accepted |

## Results so far

Run on Synopsys VCS X-2025.06-SP1. The accepted writes and reads are totals over the four tests.

| wclk | rclk | Tests | Writes | Reads | Errors | Result |
|---:|---:|---:|---:|---:|---:|---|
| 10 ns | 14 ns | 4 | 50 | 50 | 0 | PASS |
| 10 ns | 37 ns | 4 | 50 | 50 | 0 | PASS |

To check that the scoreboard can fail, I flipped one bit of every expected word and ran the 10/14 ns case again. All 50 reads were reported as mismatches and the run ended in FAIL. The change was then removed.

## Status

- [x] Spec, RTL and smoke test
- [x] Self-checking testbench with a scoreboard and directed tests
- [ ] Random tests, five clock ratios, regression script
- [ ] Assertions and functional coverage
- [ ] Bug injection

## Limitations

- The current tests never write and read at the same time, and do not reset during traffic. Only two clock ratios have been run on VCS.
- RTL simulation does not model metastability, and there is no CDC signoff, formal proof, synthesis or gate-level simulation.
- Both sides share one reset.

## Reference

Clifford E. Cummings, "Simulation and Synthesis Techniques for Asynchronous FIFO Design," SNUG 2002.
