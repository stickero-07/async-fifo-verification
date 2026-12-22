"""Compile once, run the test suite, write results/regression_summary.md."""
import argparse
import re
import shlex
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOGS = ROOT / "results" / "logs"

# name: (wclk period, rclk period, rclk phase) in ns
MODES = {
    "c0_equal_offset": (10, 10, 3),
    "c1_write_fast": (10, 14, 0),
    "c2_read_fast": (14, 10, 0),
    "c3_write_much_faster": (10, 37, 0),
    "c4_read_much_faster": (37, 10, 0),
}
DIRECTED = ["reset_smoke", "basic_order", "fill_and_overflow", "drain_and_underflow",
            "full_empty_boundary", "pointer_wrap", "reset_mid_traffic"]

# {build} becomes a temporary folder, because make cannot build under a path with spaces
COMPILE = ("verilator --binary --timing --assert -Wno-fatal -Wno-lint --top-module tb_top "
           "-MAKEFLAGS OPT_FAST=-O0 -Mdir {build} +incdir+tb rtl/async_fifo.sv tb/tb_top.sv")
SIM = "{build}/Vtb_top"


def build_runs(args):
    if args.tests:
        return [(t, m, s) for t in args.tests for m in MODES for s in range(1, args.seeds + 1)]
    if args.suite == "smoke":
        return [("reset_smoke", "c1_write_fast", 1)]
    runs = []
    if args.suite in ("directed", "full"):
        runs += [(t, m, 1) for t in DIRECTED for m in MODES]
    if args.suite in ("random", "full"):
        runs += [("random_stress", m, s) for m in MODES for s in range(1, args.seeds + 1)]
    return runs


def command(template, build):
    return [part.replace("{build}", build) for part in shlex.split(template)]


def simulate(run, args, build):
    test, mode, seed = run
    wper, rper, rphase = MODES[mode]
    cmd = command(args.sim, build) + [f"+TEST={test}", f"+SEED={seed}", f"+WPER_NS={wper}",
                                          f"+RPER_NS={rper}", f"+RPHASE_NS={rphase}"]
    start = time.monotonic()
    try:
        done = subprocess.run(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, errors="replace", timeout=args.timeout)
        log = done.stdout
        passed = done.returncode == 0 and re.search(r"^RESULT: PASS\s*$", log, re.M)
        result = "PASS" if passed else "FAIL"
    except subprocess.TimeoutExpired as e:
        log = (e.stdout or b"").decode(errors="replace") if not isinstance(e.stdout, str) else e.stdout
        result = "TIMEOUT"
    return log, result, time.monotonic() - start


def run_one(run, args, build):
    test, mode, seed = run
    log, result, seconds = simulate(run, args, build)
    (LOGS / f"{test}__{mode}__s{seed}.log").write_text(log)

    summary = re.search(r"^SUMMARY .*$", log, re.M)
    fields = dict(re.findall(r"(\w+)=(\S+)", summary.group())) if summary else {}
    row = [test, mode, seed, result] + [fields.get(k, "n/a") for k in
                                        ("writes", "reads", "errors", "assert_errors")]
    return row + [f"{seconds:.2f}"]


def write_summary(rows, args, name):
    failed = sum(r[3] != "PASS" for r in rows)
    lines = ["# Regression summary", "",
             f"- Date: {datetime.now():%Y-%m-%d %H:%M}",
             f"- Compile: `{args.compile}`",
             f"- Runs: {len(rows)}, passed: {len(rows) - failed}, failed: {failed}", "",
             "| test | clock mode | seed | result | writes | reads | scoreboard errors "
             "| assertion errors | runtime (s) |",
             "|---|---|---:|---|---:|---:|---:|---:|---:|"]
    lines += ["| " + " | ".join(map(str, r)) + " |" for r in rows]
    (ROOT / "results" / name).write_text("\n".join(lines) + "\n")
    return failed


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--suite", choices=["smoke", "directed", "random", "full"], default="full")
    p.add_argument("--tests", nargs="+", help="run only these tests, in all clock modes")
    p.add_argument("--seeds", type=int, default=10)
    p.add_argument("--jobs", type=int, default=1)
    p.add_argument("--timeout", type=float, default=60, help="seconds per run")
    p.add_argument("--data-width", type=int, default=8)
    p.add_argument("--addr-width", type=int, default=4, help="depth is 2 to this power")
    p.add_argument("--compile", default=COMPILE, help="compile command, run from the repo root; {build} is a temporary folder")
    p.add_argument("--sim", default=SIM, help="simulator command, plusargs are added to it")
    args = p.parse_args()
    if args.seeds < 1 or args.jobs < 1:
        p.error("--seeds and --jobs must be at least 1")

    # Other sizes get their own summary file, so the main one is not overwritten
    name = "regression_summary.md"
    if (args.data_width, args.addr_width) != (8, 4):
        args.compile += f" -GDW={args.data_width} -GAW={args.addr_width}"
        name = f"regression_summary_dw{args.data_width}_aw{args.addr_width}.md"

    LOGS.mkdir(parents=True, exist_ok=True)
    rows = []
    with tempfile.TemporaryDirectory(prefix="fifo_") as build:
        print("compiling...", flush=True)
        with open(LOGS / "compile.log", "w") as log:
            try:
                code = subprocess.run(command(args.compile, build), cwd=ROOT, stdout=log,
                                      stderr=subprocess.STDOUT).returncode
            except FileNotFoundError as e:
                sys.exit(f"compiler not found: {e.filename}")
        if code != 0:
            sys.exit("compile failed, see results/logs/compile.log")

        with ThreadPoolExecutor(args.jobs) as pool:
            for row in pool.map(lambda r: run_one(r, args, build), build_runs(args)):
                rows.append(row)
                print(f"{row[3]:8}{row[0]} {row[1]} seed={row[2]}", flush=True)
    failed = write_summary(rows, args, name)
    print(f"{len(rows) - failed}/{len(rows)} passed, see results/{name}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
