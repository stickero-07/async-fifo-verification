# Mutation summary

- Date: 2026-12-22 19:22
- Each design: 8 tests in 5 clock modes, seed 1
- Detected: 8 of 10

| design | injected bug | detected | failed runs | failing tests | assertions that fired | scoreboard and test errors |
|---|---|---|---:|---|---|---:|
| async_fifo | none | - | 0/40 | - | - | 0 |
| m01_binary_crossing | binary pointers cross the clock domains and are converted to Gray afterwards | NO | 0/40 | - | - | 0 |
| m02_one_flop_sync | pointer synchronizers have one flip-flop instead of two | NO | 0/40 | - | - | 0 |
| m03_full_one_late | wfull is computed from the current write pointer, so it rises one write late | yes | 21/40 | reset_smoke, fill_and_overflow, full_empty_boundary, pointer_wrap, random_stress | a_empty_needs_read, a_full_needs_write | 6915 |
| m04_empty_one_late | rempty is computed from the current read pointer, so it rises one read late | yes | 31/40 | reset_smoke, fill_and_overflow, drain_and_underflow, full_empty_boundary, pointer_wrap, reset_mid_traffic, random_stress | a_empty_needs_read, a_full_needs_write | 4215 |
| m05_write_ignores_full | writes are accepted while wfull is high | yes | 22/40 | reset_smoke, fill_and_overflow, full_empty_boundary, pointer_wrap, random_stress | a_empty_needs_read, a_full_needs_write, a_wptr_needs_write, a_write_blocked_when_full | 7727 |
| m06_read_ignores_empty | the read pointer advances while rempty is high | yes | 36/40 | reset_smoke, basic_order, fill_and_overflow, drain_and_underflow, full_empty_boundary, pointer_wrap, reset_mid_traffic, random_stress | a_empty_needs_read, a_full_needs_write, a_read_blocked_when_empty, a_rptr_needs_read | 6143 |
| m07_no_wrap_bit | the extra pointer bit is never set, so full and empty look the same | yes | 20/40 | reset_smoke, fill_and_overflow, full_empty_boundary, pointer_wrap, random_stress | a_empty_needs_read | 7286 |
| m08_wrong_gray | write pointer Gray code shifts by 2 instead of 1 | yes | 40/40 | reset_smoke, basic_order, fill_and_overflow, drain_and_underflow, full_empty_boundary, pointer_wrap, reset_mid_traffic, random_stress | a_empty_needs_read, a_full_needs_write, a_wptr_one_bit | 6856 |
| m09_rptr_not_reset | reset does not clear the binary read pointer | yes | 5/40 | reset_mid_traffic | a_empty_after_reset, a_full_needs_write, a_rptr_needs_read, a_rptr_one_bit | 138 |
| m10_wrong_read_address | rdata reads from the next address while rinc is high | yes | 40/40 | reset_smoke, basic_order, fill_and_overflow, drain_and_underflow, full_empty_boundary, pointer_wrap, reset_mid_traffic, random_stress | - | 3758 |
