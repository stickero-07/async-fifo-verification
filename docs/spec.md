# Async FIFO Spec

## Parameters

- DATA_WIDTH = 8, ADDR_WIDTH = 4, depth = 2**ADDR_WIDTH = 16; require ADDR_WIDTH >= 2

## Interface

- wclk: write clock. Everything on the write side happens on its rising edge.
- rclk: read clock. Independent of wclk; any frequency or phase.
- rst_n: one shared reset, active low.
- winc / wdata / wfull: the writer raises winc with a word on wdata. The word is stored at a rising wclk edge only if wfull = 0. If wfull = 1 the request is ignored.
- rinc / rdata / rempty: when rempty = 0, rdata already shows the oldest word. Raising rinc removes that word at the next rising rclk edge. If rempty = 1 the request is ignored and rdata means nothing.

## Structure

```
   wclk domain                                    rclk domain

 winc,wdata --> [write pointer] --> memory --> rdata
                      |            16 x 8         [read pointer] <-- rinc
                      |                                  |
                      +-- wptr_gray --> [FF][FF] --> rq2_wptr --> rempty
                                                         |
   wfull <-- wq2_rptr <-- [FF][FF] <-- rptr_gray --------+
```

- Pointers are ADDR_WIDTH + 1 = 5 bits. The low 4 bits are the memory address; the top bit flips on each trip around the memory, which separates full from empty.
- Pointers cross domains in Gray code, `gray = (bin >> 1) ^ bin`. Only one bit changes per step, so a pointer sampled mid-change reads as the old or the new value, never something unrelated.
- Empty: next rptr_gray equals rq2_wptr.
- Full: next wptr_gray equals wq2_rptr with its top two bits inverted.

## Flag behavior

wfull and rempty are registered, and each side sees the other side's pointer late, after two flip-flops.

- wfull goes high at the edge that accepts the 16th unread word. After a read it can stay high for a few wclk cycles even though there is space.
- rempty goes high at the edge that takes the last word. After a write it can stay high for a few rclk cycles even though data is there.
- The delay only makes the flags cautious. A write is never accepted with 16 words stored, and a read is never accepted with none.
- Tests must not expect the flags to match the exact word count on every cycle.

## Reset

- rst_n going low takes effect at once, without a clock edge: pointers = 0, wfull = 0, rempty = 1.
- rst_n going high is passed through two flip-flops in each domain, so each side leaves reset on its own clock.
- Those two cycles matter: wfull is already 0 while the write side is still in reset, so a write then would be lost. Hold rst_n low for at least 3 cycles of both clocks, and wait at least 4 cycles of both clocks after release before sending traffic.
- Memory is not cleared, but anything stored before a reset can no longer be read.

## Reference

Clifford E. Cummings, "Simulation and Synthesis Techniques for Asynchronous FIFO Design," SNUG 2002.
