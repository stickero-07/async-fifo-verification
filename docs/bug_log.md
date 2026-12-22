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

Not done yet.
