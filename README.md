# Async FIFO Verification

A dual-clock asynchronous FIFO in SystemVerilog and a testbench for it, written without UVM. The FIFO follows the design in Clifford Cummings' SNUG 2002 paper: Gray-coded pointers, two-flop synchronizers, and registered full and empty flags. The default size is 16 words of 8 bits.

This is a work in progress. The design, a self-checking testbench with eight tests, and a regression script exist; assertions and functional coverage are next.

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
- `scripts/regress.py`: compiles once and runs every test
- `results/regression_summary.md`: output of the last full regression
- `docs/spec.md`: design spec

## How to run

### One run in a browser

On [EDA Playground](https://www.edaplayground.com):

1. Paste `rtl/async_fifo.sv` into the design pane and `tb/tb_top.sv` into the testbench pane.
2. Select Synopsys VCS.
3. For waveforms, add `+WAVES` to Run Options and tick "Open EPWave after run".
4. Run. The log ends with `RESULT: PASS` or `RESULT: FAIL`.

All eight tests run by default. Other Run Options:

- `+TEST=fill_and_overflow` runs one test
- `+WPER_NS=10 +RPER_NS=37 +RPHASE_NS=0` sets the clock periods and the read clock offset
- `+SEED=7` changes the random traffic

### Full regression

Needs Python 3 and Verilator 5. On Ubuntu 24.04, or WSL on Windows:

```
sudo apt install verilator g++ make python3
python3 scripts/regress.py
```

This runs seven tests in five clock modes, and `random_stress` in the same modes with 10 seeds each: 85 runs. `--suite`, `--tests`, `--seeds`, `--jobs` and `--timeout` change what is run; `--help` lists them. The script exits with an error code if any run fails or times out.

## Testbench

Two monitors watch the pins. Each accepted write puts its word in a queue, and each accepted read takes the oldest word out and compares it with `rdata`. A semaphore stops both monitors changing the queue at once, since the two clocks can have edges at the same time. A watchdog ends the run if it hangs.

| Test | What it does |
|---|---|
| `reset_smoke` | checks the flags after reset, tries a read while empty and a write while full |
| `basic_order` | writes 5 words and reads them back in order |
| `fill_and_overflow` | tries 20 writes in a row and checks that exactly 16 are accepted |
| `drain_and_underflow` | writes 10 words, tries 14 reads and checks that exactly 10 are accepted |
| `full_empty_boundary` | writes and reads on every cycle, starting full, empty, one below full and one above empty |
| `pointer_wrap` | writes and reads 64 words at the same time, so both pointers wrap twice |
| `random_stress` | random traffic that leans towards full, then empty, then balanced, then flat out |
| `reset_mid_traffic` | resets with words still stored and checks that none of them come out later |

## Results so far

### Regression

85 of 85 runs passed on Verilator, with no scoreboard errors. The full table is in [results/regression_summary.md](results/regression_summary.md).

| Clock mode | wclk | rclk | Runs | Writes | Reads |
|---|---:|---:|---:|---:|---:|
| `c0_equal_offset` | 10 ns | 10 ns, 3 ns offset | 17 | 6054 | 6039 |
| `c1_write_fast` | 10 ns | 14 ns | 17 | 5590 | 5575 |
| `c2_read_fast` | 14 ns | 10 ns | 17 | 5399 | 5384 |
| `c3_write_much_faster` | 10 ns | 37 ns | 17 | 5119 | 5104 |
| `c4_read_much_faster` | 37 ns | 10 ns | 17 | 5003 | 4988 |

Each mode has 15 fewer reads than writes. Those are the words `reset_mid_traffic` throws away on purpose: 5 stored words in each of 3 resets.

### Synopsys VCS

All eight tests also passed in one run on VCS X-2025.06-SP1 at 10/14 ns, seed 1: 781 writes, 766 reads, 0 errors. An earlier version with only the first four tests passed at 10/14 ns and 10/37 ns.

To check that the scoreboard can fail, I flipped one bit of every expected word and ran the first four tests again at 10/14 ns. All 50 reads were reported as mismatches and the run ended in FAIL. The change was then removed.

## Status

- [x] Spec, RTL and smoke test
- [x] Self-checking testbench with a scoreboard and directed tests
- [x] Random tests, five clock ratios, regression script
- [ ] Assertions and functional coverage
- [ ] Bug injection

## Limitations

- Only the default size, 16 words of 8 bits, has been through the regression.
- The full regression runs on Verilator. VCS has only been used for single runs at two clock ratios.
- RTL simulation does not model metastability, and there is no CDC signoff, formal proof, synthesis or gate-level simulation.
- Both sides share one reset.

## Reference

Clifford E. Cummings, "Simulation and Synthesis Techniques for Asynchronous FIFO Design," SNUG 2002.
