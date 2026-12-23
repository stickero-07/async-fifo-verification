# Async FIFO Verification

A dual-clock asynchronous FIFO in SystemVerilog and a testbench for it, written without UVM. The FIFO follows the design in Clifford Cummings' SNUG 2002 paper: Gray-coded pointers, two-flop synchronizers, and registered full and empty flags. The default size is 16 words of 8 bits.

The testbench has a scoreboard, eight tests, 12 assertions, functional coverage and a regression script. It was tried on ten deliberately broken copies of the FIFO and caught eight.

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
- `tb/fifo_assertions.sv`: rules checked on every clock edge
- `tb/fifo_coverage.sv`: records which situations the tests reached
- `scripts/regress.py`: compiles once and runs every test
- `scripts/mutants.py`: runs every test on each broken FIFO
- `mutants/`: ten copies of the FIFO, each with one bug
- `results/mutation_summary.md`: output of the last `mutants.py` run
- `results/regression_summary.md`: output of the last full regression
- `results/regression_summary_dw16_aw3.md`: the same for a 16-bit, 8-word FIFO
- `docs/spec.md`: design spec
- `docs/verification_plan.md`: what is checked, and by which test
- `docs/results.md`: measured results
- `docs/bug_log.md`: debugging stories and the injected bugs

## How to run

### One run in a browser

On [EDA Playground](https://www.edaplayground.com):

1. Paste `rtl/async_fifo.sv` into the design pane and `tb/tb_top.sv` into the testbench pane. Add `fifo_assertions.sv` and `fifo_coverage.sv` as extra testbench files with those names.
2. Select Synopsys VCS.
3. For waveforms, add `+WAVES` to Run Options and tick "Open EPWave after run".
4. Run. The log ends with `RESULT: PASS` or `RESULT: FAIL`.

All eight tests run by default. Other Run Options:

- `+TEST=fill_and_overflow` runs one test
- `+WPER_NS=10 +RPER_NS=37 +RPHASE_NS=0` sets the clock periods and the read clock offset
- `+ALL_MODES` runs the tests in all five clock modes, for coverage
- `+SEED=7` changes the random traffic

### Full regression

Needs Python 3 and Verilator 5. On Ubuntu 24.04, or WSL on Windows:

```
sudo apt install verilator g++ make python3
python3 scripts/regress.py
```

This runs seven tests in five clock modes, and `random_stress` in the same modes with 10 seeds each: 85 runs. `--suite`, `--tests`, `--seeds`, `--jobs` and `--timeout` change what is run; `--help` lists them. `--data-width 16 --addr-width 3` tests a 16-bit, 8-word FIFO and writes its own summary file. The script exits with an error code if any run fails or times out.

### Injected bugs

```
python3 scripts/mutants.py
```

This runs all eight tests in five clock modes on the good design and on each broken copy.

## Testbench

Two monitors watch the pins. Each accepted write puts its word in a queue, and each accepted read takes the oldest word out and compares it with `rdata`. A semaphore stops both monitors changing the queue at once, since the two clocks can have edges at the same time. A watchdog ends the run if it hangs.

12 assertions check the flags and pointers on every clock edge, for example that the write pointer does not move when a write is blocked, and that a Gray pointer changes one bit at a time.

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

## Results

### Regression

85 of 85 runs passed on Verilator, with no scoreboard or assertion errors. The full table is in [results/regression_summary.md](results/regression_summary.md).

| Clock mode | wclk | rclk | Runs | Writes | Reads |
|---|---:|---:|---:|---:|---:|
| `c0_equal_offset` | 10 ns | 10 ns, 3 ns offset | 17 | 6054 | 6039 |
| `c1_write_fast` | 10 ns | 14 ns | 17 | 5590 | 5575 |
| `c2_read_fast` | 14 ns | 10 ns | 17 | 5399 | 5384 |
| `c3_write_much_faster` | 10 ns | 37 ns | 17 | 5119 | 5104 |
| `c4_read_much_faster` | 37 ns | 10 ns | 17 | 5003 | 4988 |

Each mode has 15 fewer reads than writes. Those are the words `reset_mid_traffic` throws away on purpose: 5 stored words in each of 3 resets.

The same 85 runs also passed with a 16-bit, 8-word FIFO: 26065 writes, 25990 reads and no errors. That table is in [results/regression_summary_dw16_aw3.md](results/regression_summary_dw16_aw3.md).

### Assertions and coverage

One run on Synopsys VCS X-2025.06-SP1 with `+ALL_MODES`, seed 1: 3816 writes, 3741 reads, 0 scoreboard errors, 0 assertion errors, PASS. Every bin in the coverage model was hit, after six exclusions that are explained in the [verification plan](docs/verification_plan.md). The numbers are in [docs/results.md](docs/results.md).

### Waveform

![rempty falling two synchronizer stages after the first write](docs/waveform.png)

`basic_order` on VCS, 10 ns write clock and 14 ns read clock. The first write moves `wptr_gray` to 01 at 240 ns. The read side sees it in `rq2_wptr` at 256 ns, after two flip-flops, and `rempty` falls at 270 ns. The red part and the XX values are the time before the first reset.

### Injected bugs

8 of 10 injected bugs were detected, on Verilator with seed 1. The two that were missed:

- binary pointers crossing between the clocks instead of Gray pointers
- one synchronizer flip-flop instead of two

Both are real hardware bugs that RTL simulation cannot show, because it has no metastability and all the bits of a signal change at the same instant. The [bug log](docs/bug_log.md) covers all ten.

### Checking the checkers

- I flipped one bit of every expected word. All 50 reads in the first four tests were reported as mismatches.
- I broke the write pointer's Gray code. An assertion caught it at 340 ns, before the first scoreboard error at 650 ns.

Both changes were then removed.

## Limitations

- Two sizes have been through the regression: 16 words of 8 bits and 8 words of 16 bits. Coverage and bug injection were done at the first size only.
- The full regression runs on Verilator. VCS has only been used for single runs, with seed 1.
- Coverage comes from one VCS run and is not merged across seeds. Verilator 5.020 does not support covergroups.
- RTL simulation does not model metastability, and there is no CDC signoff, formal proof, synthesis or gate-level simulation.
- Both sides share one reset.

## Reference

Clifford E. Cummings, "Simulation and Synthesis Techniques for Asynchronous FIFO Design," SNUG 2002.
