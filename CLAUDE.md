# CLAUDE.md — Asynchronous FIFO Verification Project

> **Read this file fully before replying or writing code.**
> This is the source of truth for project scope, technical spec, milestones, and collaboration style.

---

## 0. How to start (first session)

When you first receive this file:

1. **Do not write project code yet.**
2. **Check the environment.** If you have shell access, detect available tools; otherwise ask the student:
   - Which SystemVerilog simulator is available and what version? (Questa, VCS, Xcelium, Riviera-PRO, Verilator, other)
   - Is Python 3 available?
   - Is Git initialized / is this a public GitHub repo?
3. **Restate the project in 5 bullets** so the student can confirm you understood the scope.
4. **List any assumptions or decisions that need confirmation** (see Section 10).
5. **Propose the first small increment (Milestone M0 only)** and wait for the student's go-ahead.

Suggested starter prompt from the student:

> Read CLAUDE.md fully. Do not write code yet. Summarize the project in 5 bullets, list decisions you need me to confirm, and propose the M0 tasks. Then wait for my confirmation.

---

## 1. Collaboration contract (important)

The student is a 2nd-year student and the **author of record**. You are a mentor and pair programmer, not an autopilot.

- **Work one milestone at a time.** Do not generate the whole repository in one pass, even if asked to "just build it".
- **Small increments:** state the goal → propose a 3–6 bullet plan → make a small change → give the exact command to run → ask the student to paste the output → debug together.
- **Never fabricate results.** Do not invent simulation logs, coverage numbers, bug counts, waveform findings, commits, or "it passes" claims. If you cannot run the simulator, mark work as **unverified** and ask the student to run it.
- **Do not write fake evidence** (screenshots, logs, commit history, benchmark claims).
- **Keep scope frozen.** Do not add UVM, RAL, DPI-C, formal verification, AXI/PCIe, cache coherence, synthesis, or extra agents unless the student explicitly changes scope.
- **Student ownership:**
  - Do not commit to Git unless the student asks. The student should own commit history and commit messages.
  - Leave the final README/results wording and final diagrams to the student; you may review and suggest corrections.
  - At each milestone checkpoint, ask the student to explain one concept or implement one small piece without help, then review it.
- **Style:** plain, simple, consistent SystemVerilog. Comments only where the reason is non-obvious. No over-commenting, no marketing language in repo files, no emojis in code/docs.
- **No inflated README language.** Avoid phrases such as "comprehensive", "robust", "seamless", "industry-ready", "production-grade", "leverage", "delve". Describe what was actually built and measured.
- **Update docs with facts only.** Use `<TBD>` placeholders until real results exist.
- **If blocked by tool limits** (for example, lack of SVA or covergroup support), stop and explain options before silently simplifying checks.

---

## 2. Project summary

**Project:** Self-checking SystemVerilog verification of a parameterized dual-clock asynchronous FIFO.

**Purpose:** A bounded intermediate VLSI design-verification project that teaches verification fundamentals without UVM: independent clock domains, Gray-code pointers, reference-model scoreboarding, SVA, functional coverage, seeded regression, and bug injection.

**Why this project:** It is small enough for a 2nd-year student to fully understand, but less common than UART/SPI/APB/AXI4-Lite projects. It produces concrete, explainable evidence of verification skill.

**Resume goal (fill in actual numbers only at the end):**

> Built a self-checking SystemVerilog verification environment for a parameterized dual-clock asynchronous FIFO with independent clock generators, queue-based reference model, SVA checks, and functional coverage across multiple clock ratios; ran a seeded regression and detected X/Y injected RTL bugs.

**Non-goals for this version:**

- UVM, RAL, DPI-C, UVM register model
- Formal verification / SymbiYosys
- Gate-level simulation, synthesis, static timing analysis
- Metastability/MTBF analysis or structural CDC signoff
- AXI, PCIe, Ethernet, RISC-V, CPU verification
- Multiple DUTs or multiple unrelated protocols

---

## 3. Learning objectives

By the end, the student should be able to explain and demonstrate:

- Why Gray code is used across clock domains and why binary pointers cannot be passed directly
- How pointers are synchronized and why `full`/`empty` flags are conservative
- How to track accepted transactions (`wr_en && !full`, `rd_en && !empty`) instead of assuming every request is accepted
- How to build a self-checking testbench with driver, monitor, shadow queue, scoreboard, and watchdogs
- How to avoid simulation races between two clock domains in the testbench
- How to write meaningful concurrent SVA properties (`$past`, `$stable`, `$onehot0`, `disable iff`, `cover property`)
- How to define and close functional coverage bins
- How to run seeded regressions and triage failures
- How to evaluate a testbench using deliberate RTL bug injection

---

## 4. DUT specification

### 4.1 Top-level interface

```systemverilog
module async_fifo #(
  parameter int DATA_WIDTH = 8,
  parameter int ADDR_WIDTH = 4   // depth = 2**ADDR_WIDTH = 16; require ADDR_WIDTH >= 2
) (
  input  logic                  wclk,
  input  logic                  rclk,
  input  logic                  rst_n,   // active-low; asynchronous assertion
  input  logic                  winc,
  input  logic [DATA_WIDTH-1:0] wdata,
  output logic                  wfull,
  input  logic                  rinc,
  output logic [DATA_WIDTH-1:0] rdata,
  output logic                  rempty
);
```

Default configuration for regression: `DATA_WIDTH = 8`, `ADDR_WIDTH = 4` (16 entries).
At least one alternate parameter configuration should be compiled/smoke-tested if practical (e.g., `DATA_WIDTH = 16`, `ADDR_WIDTH = 3`); full regression is on the default configuration.

### 4.2 Reference architecture

Use the classic Clifford Cummings asynchronous FIFO architecture:

- Pointers are `ADDR_WIDTH + 1` bits wide: the extra MSB distinguishes full from empty across wraparound.
- Write-domain pointer: `wptr_bin` (binary) and `wptr_gray` (Gray = binary XOR binary-shifted-right-by-1).
- Read-domain pointer: `rptr_bin` and `rptr_gray`.
- Synchronize `rptr_gray` into the write clock domain through two flip-flops; synchronize `wptr_gray` into the read clock domain through two flip-flops.
- Write domain computes registered `wfull` from the next write Gray pointer and the synchronized read Gray pointer. In the Cummings scheme, full is detected when the next write Gray pointer equals the synchronized read Gray pointer with the top two bits inverted.
- Read domain computes registered `rempty` from the next read Gray pointer and the synchronized write Gray pointer. In the Cummings scheme, empty is detected when they are equal.
- Memory is a register array of `2**ADDR_WIDTH` words; it does not need to be reset.
- Use **first-word fall-through (FWFT)** read behavior: `rdata` is a combinational read of the memory at the current read address. When `rempty == 0`, `rdata` presents the oldest unread word **before** the accepting read clock edge.
- Add a two-flop reset synchronizer per clock domain so the single active-low `rst_n` asserts asynchronously and releases synchronously in each domain.

**Required internal signal names** (used by white-box assertions; they do not need to be ports):

- `wptr_bin`, `wptr_gray` — current registered write pointers
- `rptr_bin`, `rptr_gray` — current registered read pointers
- `wq2_rptr` — read Gray pointer after two-flop synchronization into `wclk`
- `rq2_wptr` — write Gray pointer after two-flop synchronization into `rclk`

Keep the RTL compact and readable. Do not add features beyond this spec.

### 4.3 Behavioral contract

| Condition | Required behavior |
|---|---|
| `rst_n == 0` | Both domains asynchronously reset. `wfull = 0`, `rempty = 1`, pointers = 0. No write/read is accepted. |
| Write accepted | At `posedge wclk` when `winc && !wfull`, `wdata` is stored and write pointer advances. |
| Write while full | `winc && wfull`: request is ignored; pointer, memory, and FIFO contents do not change. |
| Read accepted | At `posedge rclk` when `rinc && !rempty`, the oldest word is consumed; monitor samples `rdata` at that accepting edge. |
| Read while empty | `rinc && rempty`: request is ignored; pointer and FIFO contents do not change. `rdata` is don't-care and must not be checked. |
| After reset release | TB waits at least 3 cycles of both clocks before driving traffic. `wfull = 0`, `rempty = 1`. |
| Reset during traffic | FIFO is flushed. Any queued data is discarded and must never reappear after reset. |

### 4.4 Flag semantics — critical

`wfull` and `rempty` are **registered and conservative** because the pointers cross through two-flop synchronizers:

- `rempty` may remain high for a few `rclk` cycles after a write, even though data is already in the FIFO.
- `wfull` may remain high for a few `wclk` cycles after a read, even though space exists.
- The flags must never be unsafe: the DUT must never accept a write when the FIFO truly holds `DEPTH` words, and must never accept a read when the FIFO is truly empty.
- **Do not assert exact cycle-by-cycle equivalences** such as `wfull == (occupancy == DEPTH)` or `rempty == (occupancy == 0)` in the testbench. Those are false under synchronizer latency.
- Check safety via accepted-transaction tracking in the scoreboard, and check liveness with bounded drain/wait tasks and timeouts.

### 4.5 Reset assumptions

- Single shared active-low `rst_n`.
- The testbench asserts reset asynchronously and holds it low for at least 3 cycles of both clocks.
- After deassertion, the testbench waits at least 4 cycles of both clocks before starting traffic.
- The RTL includes reset synchronizers per clock domain, so no special deassertion timing is required from the TB.
- Splitting resets per domain is out of scope for v1.

---

## 5. Verification environment

### 5.1 Approach and tools

- **Language:** SystemVerilog (IEEE 1800-2017), plain verification environment, **no UVM**.
- **Simulator:** whichever available simulator supports SVA and covergroups properly (detect at M0). Prefer Questa/VCS/Xcelium/Riviera-PRO through college lab or EDA Playground. If only Verilator is available, confirm which assertion/coverage features work before promising them; do not silently drop checks.
- **Testbench structure:** module/interface based with tasks and queues. Simple classes are optional (e.g., a transaction/coverage helper); do not introduce heavy OOP.
- **Timing:** `timeunit 1ns; timeprecision 1ps;`.
- **Seeds and test selection:** plusargs such as `+TEST=<name> +SEED=<n> +WPER_NS=<real> +RPER_NS=<real> +RPHASE_NS=<real> +WAVES`.
- **Regression:** Python 3 standard-library script; must run on Windows and Linux. No machine-specific absolute paths.

### 5.2 Proposed repository layout

```
async-fifo-verification/
├── CLAUDE.md                      # this file
├── README.md                      # concise project overview and how to run (student-finalized)
├── docs/
│   ├── spec.md                    # DUT spec and assumptions
│   ├── verification_plan.md       # features → tests → coverage → assertions
│   ├── results.md                 # actual measured results (no placeholders once done)
│   └── bug_log.md                 # real debug stories + injection table
├── rtl/
│   └── async_fifo.sv
├── tb/
│   ├── fifo_assertions.sv         # SVA checker module
│   ├── fifo_coverage.sv           # covergroups / coverage counters
│   └── tb_top.sv                  # DUT, clocks, reset, drivers, monitors, scoreboard, tests
├── scripts/
│   └── regress.py                 # compile/run/parse/summarize regression
├── mutants/                       # bug-injected RTL copies or patches (never active by default)
├── results/                       # generated summaries; logs can be gitignored
└── .gitignore
```

Claude may adjust exact file splitting with student agreement, but keep the project small and navigable.

### 5.3 Clock configurations

| Mode | `wclk` period | `rclk` period | Phase offset (rclk) | Purpose |
|---|---:|---:|---:|---|
| `c0_equal_offset` | 10 ns | 10 ns | 3 ns | Equal frequency, non-coincident edges |
| `c1_write_fast` | 10 ns | 14 ns | 0 ns | Write side faster |
| `c2_read_fast` | 14 ns | 10 ns | 0 ns | Read side faster |
| `c3_write_much_faster` | 10 ns | 37 ns | 0 ns | FIFO tends to fill; long empty flags |
| `c4_read_much_faster` | 37 ns | 10 ns | 0 ns | FIFO tends to empty; long full flags |

Clock periods/phases must be configurable at runtime through plusargs or equivalent, without recompiling for each mode.

### 5.4 Testbench components

- **Clock/reset generator:** two independent clocks from plusarg-controlled real half-periods; initial phase offset for `rclk`; reset task.
- **Drivers:** drive on the **negedge** of the respective clock and hold through the next accepting posedge. Never drive with blocking assignments exactly at posedge.
  - `write_word(data)`: hold `winc`/`wdata` until a write is accepted, then deassert on the next negedge.
  - `write_once(data)`: one-cycle write attempt (used when intentionally driving `winc` while full).
  - `read_word(data)`: hold `rinc` until a read is accepted, capture `rdata` at that edge, then deassert on next negedge.
  - `read_once(data)`: one-cycle read attempt (used when intentionally reading while empty).
- **Write monitor:** at `posedge wclk`, sample pre-edge `winc`, `wfull`, `wdata`. If `winc && !wfull`, it is an accepted write.
- **Read monitor:** at `posedge rclk`, sample pre-edge `rinc`, `rempty`, `rdata`. If `rinc && !rempty`, it is an accepted read.
- **Shadow queue / scoreboard:** single source of truth for expected FIFO contents, protected by a semaphore or routed to one scoreboard process through mailboxes/events. **Do not let write-side and read-side monitor processes mutate the queue without protection**, because both clocks can have edges at the same simulation time.
  - On accepted write: if queue size >= DEPTH, report overflow error; push `wdata`.
  - On accepted read: if queue size == 0, report underflow error; pop expected word and compare with sampled `rdata` using `!==`. Report time, expected, actual, and queue level on mismatch.
  - On reset: clear queue after the reset event is observed, and record whether reset occurred while queue was non-empty.
  - After each test: drain and wait for `rempty == 1` and queue empty with a timeout (in `rclk` cycles). On timeout, fail with queue level and flags.
  - Track accepted write/read counts and scoreboard error count.
- **Watchdog:** global simulation timeout; prints clear failure and exits nonzero if exceeded.
- **Coverage collector:** covergroups (see Section 5.7) sampled on clock events/accepted events, plus simple counters for events such as pointer wrap and reset-while-nonempty.
- **Assertions:** instantiate `fifo_assertions` in `tb_top` and connect DUT ports plus internal `wptr_bin`, `wptr_gray`, `rptr_bin`, `rptr_gray` (white-box checks). Use a checker-local enable signal after reset so `$past`/`$stable` checks do not false-fail in the first cycles after reset.

### 5.5 Race and sampling rules

- Driving inputs on negedge and sampling outputs on posedge is the preferred simple scheme.
- Monitors must sample the pre-edge values that the DUT logic sees at the clock edge. If using clocking blocks, sample with `#1step` input skew; if not, rely on negedge drive and active-region pre-NBA sampling and verify behavior on the actual simulator.
- Protect the shared shadow queue/occupancy with a semaphore (`get`/`put`) or a single scoreboard process. Same-timestep write/read edges are expected in `c0_equal_offset` and coincident edges in other modes.
- Do not peek at DUT internals to compute expected data; expected data comes only from accepted writes observed at the interface. Internal signals are only for white-box assertions.

### 5.6 Test plan

Each directed test runs across all five clock modes unless noted. `random_stress` runs across all five clock modes × multiple seeds.

| Test | What it must exercise / check |
|---|---|
| `reset_smoke` | After reset: `wfull=0`, `rempty=1`, no X on flags after release. One write and one read. Read-while-empty and write-while-full attempts are ignored. |
| `basic_order` | Write several known words, read them back in order, check scoreboard and flags. |
| `fill_and_overflow` | Write until `wfull` asserts. Verify exactly DEPTH writes are accepted before full and no more. Drive extra writes while full and verify they are ignored. Read all words back in order. Verify `wfull` eventually deasserts and no data was corrupted. |
| `drain_and_underflow` | Write N words (N ≤ DEPTH), read until `rempty` asserts, verify order/data. Drive extra reads while empty and verify they are ignored. Verify no extra or stale reads are accepted. |
| `full_empty_boundary` | Toggle around full and empty: simultaneous write+read attempts when full, when empty, and when nearly full/nearly empty. Check data integrity and that flags only move in safe directions. |
| `pointer_wrap` | Perform enough accepted writes and reads to wrap both pointers at least twice (e.g., ≥ 4 × DEPTH accepted operations each, subject to flow control). Check ordering/data and that wrapper behavior is correct. |
| `random_stress` | Concurrent random write and read stimulus with configurable probabilities/idle gaps. Include phases that bias toward filling, draining, and balanced traffic. Drain at end and check scoreboard, counts, and timeout. Must pass across all five clock modes and all regression seeds. |
| `reset_mid_traffic` | Fill FIFO partially, assert reset mid-traffic, clear scoreboard, hold reset for ≥ 3 cycles of both clocks, release, wait ≥ 4 cycles of both clocks. Verify `wfull=0`, `rempty=1`, old data never reappears, and fresh writes/reads work. |

### 5.7 SVA / checker requirements

Write focused concurrent assertions in `fifo_assertions.sv`, clocked on the appropriate domain, disabled during reset (`disable iff (!rst_n)` plus post-reset enable gating). Required checks (names may vary; keep them meaningful):

**Write domain (`@(posedge wclk)`):**
1. After reset release: `wfull` is 0.
2. Write attempt while full: `(winc && wfull) |=> $stable(wptr_gray)` (and binary pointer stable). Use the next-cycle sampled value form appropriate for the tool.
3. Write pointer advances only on accepted write: if `wptr_gray` changes, the previous edge had `winc && !wfull`.
4. Gray pointer one-bit change: when `wptr_gray` changes, exactly one bit differs from its previous value (`$onehot(wptr_gray ^ $past(wptr_gray))` or `$countones(...) == 1`).
5. `wfull` rises only after an accepted write (no spurious full assertion): `$rose(wfull) |-> $past(winc && !wfull)`.
6. Outputs are known after reset: `!$isunknown(wfull)`.

**Read domain (`@(posedge rclk)`):**
1. After reset release: `rempty` is 1.
2. Read attempt while empty: `(rinc && rempty) |=> $stable(rptr_gray)` (and binary pointer stable).
3. Read pointer advances only on accepted read: if `rptr_gray` changes, the previous edge had `rinc && !rempty`.
4. Gray pointer one-bit change for `rptr_gray`.
5. `rempty` rises only after an accepted read: `$rose(rempty) |-> $past(rinc && !rempty)`.
6. Outputs are known after reset: `!$isunknown(rempty)`.

**Cover properties (at least these):**
- FIFO reaches full
- FIFO reaches empty after being non-empty
- Write pointer wraps
- Read pointer wraps
- Two consecutive accepted writes
- Two consecutive accepted reads
- Simultaneous accepted write and read (cover via a checker/scoreboard flag if cross-clock `cover property` is awkward)

Important: do not write assertions that assume `wfull`/`rempty` reflect exact occupancy every cycle. They are synchronized and may remain conservative. The scoreboard, not flag-equality assertions, is the primary data-integrity check.

### 5.8 Functional coverage

Use covergroups if the simulator supports them properly; otherwise discuss a manual-counter fallback with the student first. Coverage is sampled from monitored/accepted behavior (not by peeking at DUT internals for pass/fail). Required coverage model:

- **Clock mode:** one bin for each of the five modes; sampled at test start.
- **Write-side behavior** (sampled each `posedge wclk` out of reset, or on events as documented):
  - outcome: `idle` (`!winc`), `blocked_full` (`winc && wfull`), `accepted` (`winc && !wfull`)
  - occupancy bucket before the edge: `0`, `1`, `2..DEPTH-2`, `DEPTH-1`, `DEPTH` (derived from the scoreboard, under the queue lock)
  - cross: write outcome × occupancy bucket
- **Read-side behavior** (sampled each `posedge rclk` out of reset):
  - outcome: `idle` (`!rinc`), `blocked_empty` (`rinc && rempty`), `accepted` (`rinc && !rempty`)
  - occupancy bucket before the edge: `0`, `1`, `2..DEPTH-2`, `DEPTH-1`, `DEPTH`
  - cross: read outcome × occupancy bucket
- **Event bins / counters:**
  - FIFO reached full and reached empty
  - Write pointer wrap and read pointer wrap
  - Back-to-back accepted writes and back-to-back accepted reads
  - Reset asserted while occupancy > 0
  - Both `c3_write_much_faster` and `c4_read_much_faster` full/empty stress scenarios hit

Rules:
- Any unreachable/ignored bins must be justified in `docs/results.md`; do not hide holes with broad `ignore_bins`.
- Report actual coverage with the simulator/tool version and how it was collected. If merging across seeds/runs requires simulator-specific coverage databases, say so; otherwise report per-run coverage or run a coverage-focused configuration and label it accurately.
- Target: close all defined functional bins that are meaningful after documented exclusions. Never claim "100% coverage" without stating the coverage model, tool scope, and exclusions.

### 5.9 Regression

`scripts/regress.py` must:

- Use only the Python standard library.
- Take simulator command/template as configuration (CLI flag or env var), not hardcoded paths.
- Compile once if the simulator flow allows it; run each test via plusargs.
- Support at least `--suite smoke|directed|random|full`, `--seeds`, optional `--jobs`, and a timeout per run.
- Run:
  - All directed tests across all 5 clock modes.
  - `random_stress` across all 5 clock modes × 10 seeds (default), configurable.
- Parse each log's final `RESULT: PASS` / `RESULT: FAIL` and error counts.
- Return nonzero exit code on any failure/timeout.
- Write `results/regression_summary.md` (and optionally CSV) with columns: test, clock mode, seed, result, accepted writes, accepted reads, scoreboard errors, assertion errors, runtime.
- Store raw logs under `results/logs/` and add generated logs/sim binaries to `.gitignore`.

Each simulation must print a machine-parseable summary before exiting, including at least: test name, clock mode, seed, accepted write count, accepted read count, scoreboard errors, assertion error count, functional coverage summary (or a note that coverage is tool-collected), and `RESULT: PASS` or `RESULT: FAIL`.

### 5.10 Bug injection (mutation-style evaluation)

After the clean RTL passes the regression, create 8–10 deliberate RTL bugs (one at a time) in separate copies/patches under `mutants/` or by applying/reverting locally. Never leave a mutant active in `rtl/async_fifo.sv`.

Candidate mutations:

| ID | Injected bug | Likely detector |
|---|---|---|
| M1 | Synchronize binary pointer instead of Gray pointer | Gray one-bit assertion, data mismatch |
| M2 | Drop one synchronizer stage | May be undetected in zero-delay RTL simulation; document honestly |
| M3 | Full compare off-by-one / missing wrap-bit check | `fill_and_overflow`, scoreboard overflow |
| M4 | Empty compare off-by-one | `drain_and_underflow`, data mismatch/underflow |
| M5 | Accept writes while full (ignore `wfull`) | Scoreboard overflow/data corruption |
| M6 | Advance read pointer while empty (ignore `rempty`) | Scoreboard underflow/data mismatch |
| M7 | Pointer width missing wrap bit | Fill/empty or pointer-wrap failure |
| M8 | Wrong Gray conversion (e.g., shift by 2 or wrong XOR) | Gray assertion/data corruption |
| M9 | Reset does not clear one side's pointer or flag | Reset tests, stale data, flag error |
| M10 | `rdata` reads from wrong address or memory write uses wrong address | Data mismatch |

For each mutant record in `docs/bug_log.md`: ID, exact change, tests run, which test/assertion caught it (or "not detected by simulation"), observed symptom, and any explanation (e.g., missing synchronizer only matters structurally/metastability, not in zero-delay RTL simulation). This honest "not detected" analysis is valuable.

---

## 6. Milestones and acceptance criteria

### M0 — Environment, scaffold, and spec

- Detect simulator/version, Python, Git; write down exact compile/run commands.
- Create directory structure, `.gitignore`, and a short `docs/spec.md`.
- Confirm tool support for SVA and covergroups (or agree on fallback).
- **Acceptance:** a trivial SystemVerilog compile/run works; student confirms spec and reset/flag assumptions.

### M1 — RTL and smoke testbench

- Implement `rtl/async_fifo.sv` to spec.
- Minimal `tb/tb_top.sv`: clocks, reset, one write, one read, waveform dump option.
- **Acceptance:** waveform observed; student can explain pointer width, Gray conversion, synchronizers, full/empty comparison, and reset synchronizer.

### M2 — Self-checking testbench and directed tests

- Add drivers, monitors, semaphore-protected shadow queue/scoreboard, watchdog.
- Implement `reset_smoke`, `basic_order`, `fill_and_overflow`, `drain_and_underflow`.
- Run across at least two clock modes.
- **Acceptance:** all four tests pass on good RTL; logs show accepted counts and zero scoreboard errors; a deliberate temporary TB error is caught (or equivalent sanity check of scoreboard).

### M3 — Random stress, wrap, reset, and regression

- Add `random_stress`, `pointer_wrap`, `full_empty_boundary`, `reset_mid_traffic`.
- Implement `scripts/regress.py` and run directed suite + random suite (5 modes × 10 seeds).
- **Acceptance:** full regression passes on good RTL; summary table generated; timeout/exit-code behavior tested intentionally.

### M4 — Assertions and functional coverage

- Add `tb/fifo_assertions.sv` and `tb/fifo_coverage.sv`.
- Run all tests; close meaningful coverage holes with directed tests.
- **Acceptance:** assertions compile/pass with no false failures from flag pessimism; coverage table produced with actual numbers and documented exclusions; student can explain each assertion's purpose.

### M5 — Bug injection

- Create 8–10 mutants, run relevant tests, record detection results honestly.
- **Acceptance:** `docs/bug_log.md` has actual results including any undetected mutants with explanations; main RTL is clean.

### M6 — Documentation, evidence, and interview readiness

- Finalize README and docs using only real outputs; 2 debug stories; limitations; resume bullet with actual numbers.
- Student can draw the architecture, explain Gray/full/empty, and walk through the hardest bug without notes.
- **Acceptance:** Definition of Done below is fully satisfied.

---

## 7. Definition of Done

- [ ] RTL matches spec; default and one alternate parameter configuration compile.
- [ ] Built plain SystemVerilog testbench with clocks, reset, drivers, monitors, guarded shadow queue/scoreboard, watchdog.
- [ ] All 8 tests implemented and passing across all 5 clock modes; `random_stress` passes 10 seeds × 5 modes.
- [ ] `scripts/regress.py` reproduces results, reports failures/timeouts correctly, and generates `results/regression_summary.md`.
- [ ] SVA checker and coverage collector implemented; coverage results documented with tool/version and exclusions.
- [ ] 8–10 injected bugs evaluated in `docs/bug_log.md`, with honest detection results; main RTL unchanged.
- [ ] README/docs written from real evidence: spec, plan, architecture, how to run, results, 2 debug stories, limitations.
- [ ] No fake metrics, generated logs, polished-but-unrun claims, or marketing language.
- [ ] Student can explain every core mechanism and reproduce a failing seed/assertion on demand.

---

## 8. Evidence and presentation rules (avoiding an AI-generated feel)

1. **Build over time with small commits.** Commit messages should be plain and authored by the student.
2. **Keep the README human and specific.** Short paragraphs, actual commands, actual results, one or two honest debugging stories. No giant feature matrices or buzzword lists.
3. **Include a "Limitations / not covered" section**, e.g.:
   - RTL simulation checks functional behavior across clock ratios; it does not model metastability, MTBF, jitter, or analog CDC effects.
   - No structural CDC/RDC signoff, formal proof, gate-level simulation, or synthesis.
   - Single shared reset; per-domain resets not verified in this version.
   - Functional coverage collected in this simulator; cross-seed merge limitations noted if applicable.
4. **Use real artifacts only:** logs, coverage tables, waveform screenshots (taken by the student), and bug table. Numbers in the README must match files in `results/`.
5. **Cite sources actually used** (Cummings paper; any SystemVerilog references) and state what is original.
6. **Keep comments purposeful.** Do not comment every line. Do not include generic AI-style docstrings everywhere.
7. **Do not overclaim:** no "fully verified", "100% coverage", "production-ready", or "CDC signoff". Say exactly what was run: tests, clock modes, seeds, accepted transactions, mutants detected.
8. **Student explains it.** If the student cannot explain a block or assertion, simplify or revisit it before shipping.

---

## 9. Final deliverables and resume framing

### README skeleton

- Project title and 2–3 sentence summary
- Scope and non-goals
- Architecture (student-drawn block diagram)
- Verification strategy in brief (scoreboard, SVA, coverage, regression, bug injection)
- How to run (simulator prerequisites, compile command, regression command, waves)
- Results (regression table, coverage table, injected-bug detection summary)
- Debug stories (2 real issues: symptom → investigation → root cause → fix/test)
- Limitations / what is not covered
- References

### Resume bullet (fill actual numbers only after regression)

> Built a self-checking SystemVerilog verification environment for a parameterized dual-clock asynchronous FIFO with independent clock generators, queue-based reference model, [N] SVA checks, and functional coverage across [5] clock ratios; ran [N]-seed regression and detected [X/Y] injected RTL bugs.

### Interview questions to be ready for

- Why Gray code? Why not synchronize binary pointers directly?
- Derive the full and empty conditions; why are top two bits inverted for full?
- Why is `full`/`empty` conservative? Give a concrete scenario where `full` stays high after a read.
- Why can't the scoreboard push/pop without protection when both clocks edge together?
- Why does `rdata` not need a register in the FWFT scheme? When is it valid?
- What happens on a write while full / read while empty? How does the TB verify it?
- Which assertion catches a Gray-code bug? Which test catches an off-by-one full flag?
- What does the testbench *not* verify (metastability/MTBF, CDC signoff, gate-level)?
- Show a failing seed and walk through the waveform/debug.

---

## 10. Decisions to confirm at kickoff

Ask the student to confirm or adjust these before M0/M1 coding:

1. Simulator and version available. Does it support concurrent SVA and covergroups?
2. OS and shell; Python version for `scripts/regress.py`.
3. Public GitHub repository name (suggested: `async-fifo-verification`).
4. Confirm single shared `rst_n` with internal reset synchronizers, default `DATA_WIDTH=8`, `ADDR_WIDTH=4`.
5. Confirm no UVM/formal in this version; plain SystemVerilog only.
6. Current comfort level with: synchronous FIFO, SV queues, `fork/join`, SVA, covergroups. Adjust pacing if any are new.

---

## 11. References

- Clifford E. Cummings, "Simulation and Synthesis Techniques for Asynchronous FIFO Design," SNUG 2002: http://www.sunburst-design.com/papers/CummingsSNUG2002SJ_FIFO1.pdf
- UVMArena async FIFO project outline (scope inspiration only; do not copy): https://uvmarena.com/projects/
- IEEE 1800-2017 SystemVerilog reference (SVA and coverage syntax): use simulator docs/tool help for day-to-day syntax.
- ChipVerify SystemVerilog tutorial: https://www.chipverify.com/systemverilog/systemverilog-tutorial
- Verification Guide SystemVerilog: https://verificationguide.com/systemverilog/
