# Bug Log

## Debug stories

### 1. Assertions failed on VCS but not on Verilator

**Symptom.** The first VCS run with assertions ended in FAIL with 12 assertion errors, all between 30 and 73 ns and only in the first clock mode. The scoreboard had 0 errors. The same code had passed on Verilator.

**Investigation.** Most of the failures were `a_wfull_known` and `a_rempty_known`, which check that the flags are not X. The testbench runs a few clocks before the first reset, and all the failures were in that window.

**Cause.** The mistake was in the checker. It waited three clocks and then switched on, without checking that a reset had happened. Before the first reset the flags are X, so checking them means nothing. Verilator has no X, only 0 and 1, so it could not show the problem.

**Fix.** `fifo_assertions.sv` now waits until it has seen `rst_n` fall. No assertion was removed or changed. The repeated VCS run had 0 assertion errors.

### 2. Coverage printed 0% for cases that had happened

**Symptom.** In the same VCS run, the write and event coverage printed as 0.0%, while mode and read coverage printed 100.0%. The hit counters in the log showed that the write and event cases had been reached.

**Investigation.** The write and read covergroups are built the same way, so the bins were not the likely problem. All four percentages were printed by one `$display`.

**Fix.** Each percentage is now printed by its own `$display`. The repeated run printed 100.0% for all of them, with the same hit counts. Why VCS printed zeros in the first form was not found.

## Injected bugs

Ten bugs, each in its own copy of the FIFO in `mutants/`. `scripts/mutants.py` ran all 8 tests in all 5 clock modes with seed 1 on each copy, using Verilator, on 2026-12-22. **8 of 10 were detected.** The good design passed all 40 runs in the same session.

The full table, with every test and assertion that caught each bug, is in [mutation_summary.md](../results/mutation_summary.md). The symptoms below are from the 10/14 ns clock mode.

| ID | Bug | Failed runs | Symptom |
|---|---|---:|---|
| m01 | Binary pointers cross the clock domains and are converted to Gray afterwards | 0/40 | **Not detected** |
| m02 | One synchronizer flip-flop instead of two | 0/40 | **Not detected** |
| m03 | `wfull` rises one write late | 21/40 | `fill_and_overflow`: 19 writes accepted instead of 16 |
| m04 | `rempty` rises one read late | 31/40 | `drain_and_underflow`: 13 reads accepted instead of 10 |
| m05 | Writes accepted while full | 22/40 | `fill_and_overflow`: overflow error and `a_write_blocked_when_full` at the same edge |
| m06 | Read pointer moves while empty | 36/40 | `drain_and_underflow`: underflow error and `a_read_blocked_when_empty` at the same edge |
| m07 | The extra pointer bit is never set | 20/40 | `fill_and_overflow`: writes accepted past 16 words, then a timeout |
| m08 | Write pointer Gray code shifts by 2 | 40/40 | `basic_order`: `a_wptr_one_bit`, before any other error |
| m09 | Reset does not clear the binary read pointer | 5/40 | `reset_mid_traffic`: `rempty` is low after the reset |
| m10 | `rdata` shows the next address while `rinc` is high | 40/40 | `basic_order`: each read returns the following word |

### The two that were not detected

**m01.** When a binary pointer goes from 7 to 8, four bits change. In hardware they do not all arrive at the same moment, so the other clock can sample a value that never existed. In RTL simulation all the bits change at the same instant, so the other side always sees a correct pointer and the FIFO works.

**m02.** The second flip-flop gives a metastable signal time to settle. RTL simulation has no metastability, so one flip-flop only makes the flags react one clock sooner. The tests allow the flags to be early or late as long as they are safe.

Finding these two needs a structural CDC check, which is outside this project.

### Other observations

- **m09** was caught by one test only. In Verilator the registers start at 0, so the first reset looks correct even when it does nothing. The bug shows only when a reset arrives after the pointer has moved.
- **m10** was caught by the scoreboard only. No assertion looks at `rdata`.
