# Results

## Regression

`scripts/regress.py`, Verilator, 2026-12-22: 85 of 85 runs passed with 0 scoreboard errors and 0 assertion errors. The per-run table is in [regression_summary.md](../results/regression_summary.md).

| Clock mode | Runs | Writes | Reads | Scoreboard errors | Assertion errors |
|---|---:|---:|---:|---:|---:|
| `c0_equal_offset` | 17 | 6054 | 6039 | 0 | 0 |
| `c1_write_fast` | 17 | 5590 | 5575 | 0 | 0 |
| `c2_read_fast` | 17 | 5399 | 5384 | 0 | 0 |
| `c3_write_much_faster` | 17 | 5119 | 5104 | 0 | 0 |
| `c4_read_much_faster` | 17 | 5003 | 4988 | 0 | 0 |

Each mode has 15 fewer reads than writes: `reset_mid_traffic` throws away 5 stored words in each of 3 resets.

### Second size

The same 85 runs with `DATA_WIDTH = 16` and `ADDR_WIDTH = 3` (8 words), Verilator, 2026-12-22: 85 of 85 passed with 0 scoreboard errors and 0 assertion errors. The per-run table is in [regression_summary_dw16_aw3.md](../results/regression_summary_dw16_aw3.md).

| Clock mode | Runs | Writes | Reads |
|---|---:|---:|---:|
| `c0_equal_offset` | 17 | 5827 | 5812 |
| `c1_write_fast` | 17 | 5341 | 5326 |
| `c2_read_fast` | 17 | 5242 | 5227 |
| `c3_write_much_faster` | 17 | 4849 | 4834 |
| `c4_read_much_faster` | 17 | 4806 | 4791 |

## Assertions and coverage

One run on Synopsys VCS X-2025.06-SP1 (EDA Playground), 2026-12-22, with `+ALL_MODES` and seed 1. All eight tests ran in all five clock modes: 3816 writes, 3741 reads, 0 scoreboard errors, 0 assertion errors, PASS.

| Covergroup | Coverage |
|---|---:|
| Clock mode | 100.0% |
| Write side | 100.0% |
| Write outcome x stored words | 100.0% |
| Read side | 100.0% |
| Read outcome x stored words | 100.0% |
| Events | 100.0% |
| Full/empty x clock mode | 100.0% |

These figures are for the bins listed in the [verification plan](verification_plan.md), after the exclusions explained there. They come from this one run and are not merged with any other.

Number of clock edges that landed in each bin. A dash marks an excluded bin, and each of those had 0 hits.

| Stored words before the edge | 0 | 1 | 2 to 14 | 15 | 16 |
|---|---:|---:|---:|---:|---:|
| write idle | 1513 | 613 | 2454 | 306 | 229 |
| write blocked, full | - | - | 234 | 1141 | 962 |
| write accepted | 492 | 331 | 2609 | 384 | - |
| read idle | 1106 | 542 | 2450 | 441 | 582 |
| read blocked, empty | 1073 | 1207 | 275 | - | - |
| read accepted | - | 477 | 2632 | 248 | 384 |

A write is often blocked with fewer than 16 words stored, and a read with more than 0. That is the flags being late, as the spec allows.

| Event | Count |
|---|---:|
| Reached 16 words | 384 |
| Reached 0 words | 477 |
| Write pointer wrapped | 104 |
| Read pointer wrapped | 104 |
| Two writes in a row | 2171 |
| Two reads in a row | 2095 |
| Write and read at the same instant | 42 |
| Reset with data stored | 15 |

The `cover property` statements in `fifo_assertions.sv` all matched. `wfull` rose 698 times and `rempty` 804 times, more often than the FIFO was really full or empty, for the same reason as above.

## Injected bugs

`scripts/mutants.py`, Verilator, 2026-12-22: 8 of 10 injected bugs were detected. The good design passed all 40 runs in the same session. The two that were missed are a binary pointer crossing and a missing synchronizer flip-flop. See the [bug log](bug_log.md) for each bug and why those two cannot be seen in RTL simulation.

## Checking the checkers

| Deliberate change | Simulator | Result |
|---|---|---|
| One bit flipped in every expected word, first four tests | VCS | FAIL, 50 of 50 reads reported |
| Write pointer Gray code uses `>> 2` instead of `>> 1` | VCS | FAIL, `a_wptr_one_bit` at 340 ns, first scoreboard error at 650 ns |
| Unknown test name passed to `regress.py` | Verilator | FAIL, exit code 1 |
| 0.0001 s time limit passed to `regress.py` | Verilator | TIMEOUT, exit code 1 |
