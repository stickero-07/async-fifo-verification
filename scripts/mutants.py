"""Run every test on each broken FIFO in mutants/, write results/mutation_summary.md."""
import argparse
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime

from regress import COMPILE, DIRECTED, LOGS, MODES, ROOT, SIM, command, simulate

GOOD = "rtl/async_fifo.sv"
TESTS = DIRECTED + ["random_stress"]


def evaluate(design, args):
    name = design.split("/")[-1][:-3]
    failed_tests, assertions, failed_runs, tb_errors = [], set(), 0, 0
    with tempfile.TemporaryDirectory(prefix="fifo_") as build:
        with open(LOGS / f"{name}__compile.log", "w") as log:
            compile_cmd = command(args.compile.replace(GOOD, design), build)
            if subprocess.run(compile_cmd, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT).returncode:
                sys.exit(f"{design} does not compile, see results/logs/{name}__compile.log")
        for test in TESTS:
            for mode in MODES:
                log, result, _ = simulate((test, mode, 1), args, build)
                (LOGS / f"{name}__{test}__{mode}.log").write_text(log)
                if result != "PASS":
                    failed_runs += 1
                    if test not in failed_tests:
                        failed_tests.append(test)
                assertions.update(re.findall(r"^ASSERTION ERROR: (\w+)", log, re.M))
                tb_errors += len(re.findall(r"^ERROR: ", log, re.M))
    print(f"{name}: {failed_runs}/{len(TESTS) * len(MODES)} runs failed", flush=True)
    return name, failed_runs, failed_tests, sorted(assertions), tb_errors


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--jobs", type=int, default=2, help="designs to compile and run at once")
    p.add_argument("--timeout", type=float, default=60, help="seconds per run")
    p.add_argument("--compile", default=COMPILE, help=f"compile command, {GOOD} in it is swapped")
    p.add_argument("--sim", default=SIM)
    args = p.parse_args()

    LOGS.mkdir(parents=True, exist_ok=True)
    mutants = sorted(f"mutants/{f.name}" for f in (ROOT / "mutants").glob("*.sv"))
    print(f"testing the good design and {len(mutants)} mutants, this takes a few minutes...", flush=True)
    with ThreadPoolExecutor(args.jobs) as pool:
        rows = list(pool.map(lambda d: evaluate(d, args), [GOOD] + mutants))

    # If the good design fails, a failing mutant proves nothing
    if rows[0][1]:
        sys.exit("the good design failed, so the mutant results mean nothing")

    detected = sum(r[1] > 0 for r in rows[1:])
    runs = len(TESTS) * len(MODES)
    lines = ["# Mutation summary", "",
             f"- Date: {datetime.now():%Y-%m-%d %H:%M}",
             f"- Each design: {len(TESTS)} tests in {len(MODES)} clock modes, seed 1",
             f"- Detected: {detected} of {len(mutants)}", "",
             "| design | injected bug | detected | failed runs | failing tests | assertions that fired "
             "| scoreboard and test errors |",
             "|---|---|---|---:|---|---|---:|"]
    for (name, failed, tests, assertions, errors), path in zip(rows, [GOOD] + mutants):
        first = (ROOT / path).read_text().splitlines()[0]
        bug = first.removeprefix("// Injected bug: ") if path != GOOD else "none"
        verdict = "-" if path == GOOD else "yes" if failed else "NO"
        lines.append(f"| {name} | {bug} | {verdict} | {failed}/{runs} | {', '.join(tests) or '-'} "
                     f"| {', '.join(assertions) or '-'} | {errors} |")
    (ROOT / "results" / "mutation_summary.md").write_text("\n".join(lines) + "\n")
    print(f"detected {detected} of {len(mutants)}, see results/mutation_summary.md")


if __name__ == "__main__":
    main()
