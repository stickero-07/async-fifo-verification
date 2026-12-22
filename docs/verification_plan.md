# Verification Plan

The scoreboard checks data and order. The assertions check rules on every clock edge. Coverage shows which situations the tests reached.

## Features, tests and checks

| Feature | Tests | Checked by |
|---|---|---|
| Reset sets the flags and empties the FIFO | `reset_smoke`, `reset_mid_traffic` | flag checks, `a_not_full_after_reset`, `a_empty_after_reset`, `a_wfull_known`, `a_rempty_known` |
| Words come out in the order they went in | all | scoreboard |
| No write is accepted when 16 words are stored | `fill_and_overflow`, `full_empty_boundary`, `random_stress` | scoreboard, `a_write_blocked_when_full` |
| No read is accepted when nothing is stored | `drain_and_underflow`, `full_empty_boundary`, `random_stress` | scoreboard, `a_read_blocked_when_empty` |
| Pointers move only on accepted transfers | all | `a_wptr_needs_write`, `a_rptr_needs_read` |
| Gray pointers change one bit at a time | all, mainly `pointer_wrap` | `a_wptr_one_bit`, `a_rptr_one_bit` |
| wfull rises only after a write, rempty only after a read | all | `a_full_needs_write`, `a_empty_needs_read` |
| Flags drop again once there is space or data | all | wait limits and the watchdog |

No check compares the flags with the exact word count. The flags are allowed to be late (see [spec.md](spec.md)).

## Clock modes

| Mode | wclk | rclk |
|---|---:|---:|
| `c0_equal_offset` | 10 ns | 10 ns, 3 ns offset |
| `c1_write_fast` | 10 ns | 14 ns |
| `c2_read_fast` | 14 ns | 10 ns |
| `c3_write_much_faster` | 10 ns | 37 ns |
| `c4_read_much_faster` | 37 ns | 10 ns |

## Coverage

Collected on Synopsys VCS with `+ALL_MODES`, which runs every test in all five clock modes in one simulation.

- Clock mode: one bin per mode
- Write side, on each wclk edge: idle, blocked or accepted, crossed with the stored words (0, 1, 2 to 14, 15, 16)
- Read side, on each rclk edge: the same
- Events: reached full, reached empty, each pointer wrapped, two writes in a row, two reads in a row, a write and a read at the same instant, reset with data stored
- Reached full and reached empty, crossed with the clock mode

### Excluded bins

| Bin | Why it is excluded |
|---|---|
| write accepted, 16 stored | Must never happen. The scoreboard reports it as an error. |
| read accepted, 0 stored | Must never happen. The scoreboard reports it as an error. |
| write blocked, 0 or 1 stored | wfull drops by the third wclk edge after a read. In the best case, `c4`, that is 111 ns, enough for about 12 reads, so at least 4 words are left. |
| read blocked, 15 or 16 stored | The same limit the other way round, in `c3`: about 12 writes fit before rempty drops. |

The last two depend on the clock ratios above. A larger ratio could reach them.

Coverage from separate runs is not merged.
