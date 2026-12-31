"""Purpose: Build, replay, qualify and report the Mini NPU DV suite.
Ports/Parameters: command, configuration, test, seed count and tool paths.
Operation: Work in sim_out/mini_npu, compile only through rtl/rtl.f, record
results atomically and rerun failed simulations with a waveform.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from urllib.error import URLError

from coverage_plan import required_bins, traceability, write_report
from vectors import DIRECTED, TEST_IDS, generate


DV = Path(__file__).resolve().parent
ROOT = DV.parent
RUN_TAG = os.environ.get("MINI_NPU_RUN_TAG", "mini_npu")
if not re.fullmatch(r"[a-zA-Z0-9_-]+", RUN_TAG):
    raise ValueError("MINI_NPU_RUN_TAG must be a single alphanumeric directory name")
OUT = ROOT / "sim_out" / RUN_TAG
FILELIST = ROOT / "rtl" / "rtl.f"
COVERAGE_DB = OUT / "runs.json"
SVA = DV / "npu_sva.sv"
TB = DV / "tb_top.sv"
CONFIGS = ("arr8", "arr16")
COVER_TESTS = frozenset(TEST_IDS) - {"T07", "T08", "T13"}
PASS = re.compile(r"(?m)^(?:#\s*)?ALL TESTS PASSED\s*$")
FAIL = re.compile(r"TEST FINISHED WITH|\bTIMEOUT:|^#?\s*\*\* (?:Error|Fatal):", re.M)
ASSERT = re.compile(r"SVA copy=0 id=A[ 	]*(\d+) attempts=(\d+) pass=(\d+) fail=(\d+)")
COVER = re.compile(r"COVER group=([^\s]+) count=(\d+)")
os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")

SV_FAULT_CASES = {
    1: "T02", 2: "T02", 3: "T02", 4: "T02", 5: "T02", 6: "T01",
    7: "T05", 8: "T05", 9: "T05", 10: "T05", 11: "T01", 12: "T11",
    13: "T03", 14: "T05", 15: "T01", 16: "T06", 17: "T12", 18: "T12",
}
SCORE_FAULT_CASES = {
    "bresp": "T01", "rdata": "T01", "rresp": "T01", "burst": "T05",
    "wstrb": "T05", "compute": "T11", "byte": "T05", "image": "T05",
}


def info(message):
    """Keep batch progress visible without end-user simulator chatter."""
    print(f"[INFO] {message}", flush=True)


def invoke(argv, *, cwd, log, timeout):
    """Capture complete stdout and stderr while maintaining a finite deadline."""
    cwd.mkdir(parents=True, exist_ok=True)
    log.parent.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    # A native MSYS2 Verilator binary needs the Windows spelling of its prefix.
    executable = Path(argv[0])
    if executable.name.startswith("verilator") and executable.suffix == ".exe":
        prefix = executable.parent.parent / "share" / "verilator"
        if prefix.is_dir():
            env.setdefault("VERILATOR_ROOT", str(prefix))
    try:
        with log.open("w", encoding="utf-8") as stream:
            run = subprocess.run(argv, cwd=cwd, stdout=stream, stderr=subprocess.STDOUT,
                                 timeout=timeout, env=env, check=False)
        return run.returncode
    except subprocess.TimeoutExpired:
        with log.open("a", encoding="utf-8") as stream:
            stream.write(f"TIMEOUT: process did not complete in {timeout} seconds\n")
        return 124
    except OSError as error:
        log.write_text(f"Tool launch error: {error}\n", encoding="utf-8")
        return 127


def rtl_compile(argv, *, work, log, timeout):
    """Allow list-relative or repository-relative paths without reading RTL."""
    result = invoke(argv, cwd=work, log=log, timeout=timeout)
    if result == 0 or "-F" not in argv:
        return result
    diagnostics = log.read_text(encoding="utf-8", errors="replace")
    if not re.search(r"failed to open|cannot (?:find|open)|no such file|file not found",
                     diagnostics, re.IGNORECASE):
        return result
    log.replace(work / (log.stem + "-list-relative.log"))
    fallback = list(argv)
    fallback[fallback.index("-F")] = "-f"
    # Only the compiler's path resolution falls back to the repository root.
    # Simulator processes and their outputs always remain in sim_out.
    return invoke(fallback, cwd=ROOT, log=log, timeout=timeout)


def save_state(data):
    """Replace the result manifest atomically after each completed tuple."""
    OUT.mkdir(parents=True, exist_ok=True)
    temporary = COVERAGE_DB.with_suffix(".tmp")
    temporary.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    temporary.replace(COVERAGE_DB)


def load_state():
    """Read the durable run manifest or a fresh report state."""
    if not COVERAGE_DB.exists():
        return {"runs": {}, "selfcheck": {}, "build": {}, "coverage": {}}
    return json.loads(COVERAGE_DB.read_text(encoding="utf-8"))


def map_questa_library(args, work):
    """Use an explicit logical work library from each simulation directory."""
    tool = Path(args.vlog)
    vmap = str(tool.with_name("vmap" + tool.suffix)) if tool.parent != Path(".") else "vmap"
    ini = work / "modelsim.ini"
    if not ini.is_file() and invoke([vmap, "-c"], cwd=work, log=work / "vmap-copy.log", timeout=30):
        return False
    return invoke([vmap, "-ini", str(ini), "work", str(work / "work")],
                  cwd=work, log=work / "vmap.log", timeout=30) == 0


def build_questa(args, state, *, lint=False, dv_only=False):
    """Compile in a private library. The DUT source list is never parsed here."""
    label = "questa_dv_lint" if dv_only else "questa_lint" if lint else "questa_compile"
    work = OUT / label
    if not dv_only and not FILELIST.is_file():
        state["build"][label] = {"status": "BLOCKED", "detail": "rtl/rtl.f is absent"}
        info(f"{label}: rtl/rtl.f is absent")
        return False
    if not (work / "work" / "_info").is_file():
        result = invoke([args.vlib, "work"], cwd=work, log=work / "vlib.log", timeout=30)
        if result:
            state["build"][label] = {"status": "FAIL", "detail": "vlib failed"}
            return False
    if not map_questa_library(args, work):
        state["build"][label] = {"status": "FAIL", "detail": "vmap failed"}
        return False
    command = [args.vlog, "-sv", "-work", str(work / "work"), "-l", str(work / "compile.log")]
    if lint:
        command.append("-lint")
    if not dv_only:
        command.extend(("-F", str(FILELIST)))
    command.extend((str(SVA), str(TB)))
    log = work / "vlog.log"
    result = rtl_compile(command, work=work, log=log, timeout=120)
    output = log.read_text(encoding="utf-8", errors="replace")
    ok = result == 0 and not re.search(r"\*\* (?:Warning|Error|Fatal):", output)
    state["build"][label] = {"status": "PASS" if ok else "FAIL",
                             "detail": str(log.relative_to(ROOT))}
    info(f"{label}: {'PASS' if ok else 'FAIL'}")
    return ok


def lint_all(args, state):
    """Lint the DV files and the DUT in both parameter configurations."""
    dv_ok = build_questa(args, state, lint=True, dv_only=True)
    rtl_ok = build_questa(args, state, lint=True)
    verilator_ok = True
    for cfg in CONFIGS:
        name = f"verilator_lint_{cfg}"
        if not FILELIST.is_file():
            state["build"][name] = {"status": "BLOCKED", "detail": "rtl/rtl.f is absent"}
            verilator_ok = False
            continue
        work = OUT / name
        size = cfg.removeprefix("arr")
        log = work / "lint.log"
        command = [args.verilator, "--lint-only", "-Wall", "--top-module", "npu_top",
                   f"-GARR={size}", f"-GPAR={size}", "--Mdir", str(work / "obj_dir"), "-F", str(FILELIST)]
        ok = rtl_compile(command, work=work, log=log, timeout=120) == 0
        state["build"][name] = {"status": "PASS" if ok else "FAIL", "detail": str(log.relative_to(ROOT))}
        verilator_ok &= ok
    return dv_ok and rtl_ok and verilator_ok


def coverage_rows(log, cfg, *, rtl_only=False):
    """Keep numeric summary rows and optionally require a DUT hierarchy entry."""
    rows = []
    for line in log.read_text(encoding="utf-8", errors="replace").splitlines():
        if "%" in line and (not rtl_only or re.search(r"(?:^|[./ ])dut(?:[./ ]|$)", line)):
            rows.append(f"{cfg} {line.strip()}")
    return rows


def instrument_questa(args):
    """Create one instrumented library shared by CI and the coverage replay."""
    work = OUT / "questa_coverage"
    if not (work / "work" / "_info").exists():
        if invoke([args.vlib, "work"], cwd=work, log=work / "vlib.log", timeout=30):
            return None
    if not map_questa_library(args, work):
        return None
    command = [args.vlog, "-sv", "-work", str(work / "work")]
    # Instrument only the RTL file list. The DV modules still run all checks.
    rtl_command = command + ["+cover", "-l", str(work / "compile.log"), "-F", str(FILELIST)]
    if rtl_compile(rtl_command, work=work, log=work / "vlog.log", timeout=120):
        return None
    if invoke(command + [str(SVA), str(TB)], cwd=work, log=work / "dv_compile.log", timeout=120):
        return None
    return work


def questa_coverage(args, jobs):
    """Summarize DUT-only databases collected during CI or a coverage replay."""
    work = OUT / "questa_coverage"
    if any(not job.get("ucdb") for group in jobs.values() for job in group):
        work = instrument_questa(args)
        if work is None:
            return []
    rows = []
    vcover = str(Path(args.vsim).with_name("vcover")) if Path(args.vsim).parent != Path(".") else "vcover"
    for cfg in CONFIGS:
        inputs = []
        for job in jobs[cfg]:
            if job.get("ucdb"):
                database = ROOT / job["ucdb"]
            else:
                info(f"code coverage Questa {cfg}/{job['test']}/{job['seed']}")
                result = run_one(args, job["test"], cfg, job["seed"], library=work / "work", coverage=True)
                if result["status"] != "PASS" or not result.get("ucdb"):
                    return []
                database = ROOT / result["ucdb"]
            if not database.is_file():
                return []
            inputs.append(str(database))
        # Merge short batches to stay below the Windows process argument limit.
        chunks = []
        for index in range(0, len(inputs), 32):
            name = f"{cfg}-{index}.ucdb"
            if invoke([vcover, "merge", name, *inputs[index:index + 32]],
                      cwd=work, log=work / f"{cfg}-{index}-merge.log", timeout=60):
                return []
            chunks.append(name)
        final = f"{cfg}.ucdb"
        if invoke([vcover, "merge", final, *chunks], cwd=work,
                  log=work / f"{cfg}-merge.log", timeout=120):
            return []
        summary = work / f"{cfg}-summary.log"
        if invoke([vcover, "report", "-summary", final], cwd=work, log=summary, timeout=60):
            return []
        cfg_rows = coverage_rows(summary, cfg)
        if not cfg_rows:
            return []
        rows.extend(cfg_rows)
    return rows


def verilator_coverage(args, jobs):
    """Collect model coverage using the native generated simulator and DUT summary."""
    rows = []
    command_path = Path(args.verilator)
    if command_path.name == "verilator_bin.exe":
        tool = str(command_path.with_name("verilator_coverage_bin.exe"))
    elif command_path.parent != Path("."):
        tool = str(command_path.with_name("verilator_coverage"))
    else:
        tool = "verilator_coverage"
    for cfg in CONFIGS:
        size = cfg.removeprefix("arr")
        work = OUT / "verilator_coverage" / cfg
        cmd = [args.verilator, "--binary", "--timing", "--assert", "--coverage", "-Wno-fatal",
               "--top-module", "tb_top", f"-GCONFIG_DIM={size}", "-CFLAGS", "-O1",
               "--Mdir", str(work / "obj_dir"), "-F", str(FILELIST), str(SVA), str(TB)]
        if rtl_compile(cmd, work=work, log=work / "build.log", timeout=300):
            return []
        binary = work / "obj_dir" / ("Vtb_top.exe" if os.name == "nt" else "Vtb_top")
        inputs = []
        for job in jobs[cfg]:
            test, seed = job["test"], job["seed"]
            info(f"code coverage Verilator {cfg}/{test}/{seed}")
            source_vector = (ROOT / job["detail"]).with_name("program.vec")
            folder = work / test / f"seed-{seed}"
            log = folder / "run.log"
            command = [str(binary), f"+TEST={test}", f"+CFG={cfg}", f"+SEED={seed}",
                       f"+VEC={source_vector}", "+VERILATOR_COVERAGE", "+verilator+coverage+file+coverage.dat"]
            result = invoke(command, cwd=folder, log=log, timeout=180)
            database = folder / "coverage.dat"
            if result or not database.is_file() or not PASS.search(log.read_text(encoding="utf-8", errors="replace")):
                return []
            inputs.append(str(database.relative_to(work)))
        summary = work / "summary.log"
        if invoke([tool, "--report", "hier", "--levels", "3", *inputs],
                  cwd=work, log=summary, timeout=60):
            return []
        cfg_rows = coverage_rows(summary, cfg, rtl_only=True)
        if not cfg_rows:
            return []
        rows.extend(cfg_rows)
    return rows


def coverage_seed(test, seeds):
    """Choose one reproducible code coverage sample for each testpoint."""
    # The max-row stress in T05 seed 1 stays in the functional regression.
    return 2 if test == "T05" and seeds >= 2 else 1


def code_coverage(args, state):
    """Try permitted RTL code coverage engines and preserve summary percentages."""
    status = state["coverage"]
    status.clear()
    if not FILELIST.is_file():
        status.update(status="BLOCKED", detail="rtl/rtl.f is absent; Questa and Verilator RTL coverage unavailable")
        return
    jobs = {}
    for cfg in CONFIGS:
        passed = [item for item in state["runs"].values()
                  if item["cfg"] == cfg and item["status"] == "PASS"]
        jobs[cfg] = []
        for test in TEST_IDS:
            if test not in COVER_TESTS:
                continue
            candidates = [item for item in passed if item["test"] == test]
            if candidates:
                seed = coverage_seed(test, max(item["seed"] for item in candidates))
                jobs[cfg].append(min(candidates, key=lambda item:
                                     (not bool(item.get("ucdb")), item["seed"] != seed, item["seed"])))
    if not all(jobs.values()):
        status.update(status="PENDING", detail="Passing DUT runs in both configurations are required.")
        return
    rows = questa_coverage(args, jobs)
    engine = "Questa"
    if not rows:
        rows = verilator_coverage(args, jobs)
        engine = "Verilator"
    if not rows:
        status.update(status="UNAVAILABLE", detail="Both RTL code coverage collection flows failed. See simulator logs.")
        return
    full = all({item["test"] for item in jobs[cfg]} == COVER_TESTS for cfg in CONFIGS)
    status.update(status="PASS" if full else "PARTIAL",
                  detail=f"{engine} DUT code coverage from {sum(map(len, jobs.values()))} representative test runs",
                  result=rows)


def assertion_counts(output):
    """Normalize Questa's space-padded assertion IDs to plan IDs."""
    return {f"A{int(key):02d}": [int(attempts), int(passes), int(failures)]
            for key, attempts, passes, failures in ASSERT.findall(output)}


def run_one(args, test, cfg, seed, *, library, self_id=0, score="", coverage=False):
    """Generate one run and require a successful process and exact pass marker."""
    category = ("code_coverage" if coverage else f"self_a{self_id:02d}" if self_id else
                f"self_{score}" if score else "regress")
    directory = OUT / category / cfg / test / f"seed-{seed}"
    directory.mkdir(parents=True, exist_ok=True)
    base = {"test": test, "cfg": cfg, "seed": seed}
    vectors = directory / "program.vec"
    try:
        generate(test, int(cfg.removeprefix("arr")), seed, vectors, ROOT / "sim_out" / "mnist")
    except (OSError, URLError, ValueError) as error:
        return dict(base, status="FAIL", detail=f"vector generation: {error}")

    args_vsim = [args.vsim, "-c", "-ini", (library.parent / "modelsim.ini").as_posix(), "work.tb_top",
                 f"-gCONFIG_DIM={cfg.removeprefix('arr')}",
                 f"+TEST={test}", f"+CFG={cfg}", f"+SEED={seed}", "+VEC=program.vec"]
    if self_id:
        args_vsim.append(f"+SELF={self_id}")
    if score:
        args_vsim.append(f"+SCORE_FAULT={score}")
    if args.verbose:
        args_vsim.append("+VERBOSE")
    if args.wave:
        args_vsim.append("+WAVE")
    script = "onbreak {quit -f -code 0}\nrun -all\nquit -f -code 0\n"
    database = directory / "coverage.ucdb"
    if coverage:
        args_vsim.append("-coverage")
        database.unlink(missing_ok=True)
        script = "coverage save -onexit -instance /tb_top/dut coverage.ucdb\n" + script
    (directory / "run.do").write_text(script, encoding="ascii")
    command = args_vsim + ["-do", "do run.do"]
    log = directory / "run.log"
    result = invoke(command, cwd=directory, log=log, timeout=300 if coverage else 180)
    output = log.read_text(encoding="utf-8", errors="replace")
    ok = result == 0 and PASS.search(output) is not None and FAIL.search(output) is None
    details = {"status": "PASS" if ok else "FAIL", "detail": str(log.relative_to(ROOT)),
               "assert": assertion_counts(output),
               "cover": {key: int(count) for key, count in COVER.findall(output)}}
    if ok and coverage and database.is_file():
        details["ucdb"] = str(database.relative_to(ROOT))
    if not ok and not args.wave:
        # Preserve the initial failure status even if the wave replay happens to pass.
        replay = directory / "replay.log"
        invoke(args_vsim + ["+WAVE", "-do", "do run.do"], cwd=directory, log=replay, timeout=300 if coverage else 180)
        details["replay"] = str(replay.relative_to(ROOT))
    return dict(base, **details)


def rtl_revision():
    """Identify the committed RTL independently of documentation-only commits."""
    if not FILELIST.is_file():
        return None
    working = subprocess.run(["git", "status", "--porcelain", "--", "rtl"], cwd=ROOT,
                             capture_output=True, check=True)
    if working.stdout:
        return None
    revision = subprocess.run(["git", "log", "-1", "--format=%H", "--", "rtl"], cwd=ROOT,
                              capture_output=True, text=True, check=True)
    return revision.stdout.strip() or None


def input_signature(revision):
    """Identify the test implementation and committed RTL revision for replay."""
    if revision is None:
        return None
    digest = hashlib.sha256(f"{revision}\n".encode("ascii"))
    for path in (ROOT / "docs" / "SPEC.md", SVA, TB, DV / "vectors.py", DV / "golden.py", DV / "demos.py"):
        digest.update(path.read_bytes())
    return digest.hexdigest()


def record_rtl_revision(state):
    """Record the campaign RTL revision and clear evidence for a different RTL."""
    revision = rtl_revision()
    previous_revision = state.get("rtl_revision")
    if previous_revision and (revision is None or not revision.startswith(previous_revision)):
        for key in ("runs", "selfcheck", "coverage"):
            state[key].clear()
    if revision:
        state["rtl_revision"] = revision[:7]
    else:
        state.pop("rtl_revision", None)
    return revision


def matrix(args, state, *, single=False, collect_coverage=False):
    """Run or mark every requested DUT/configuration/seed tuple."""
    jobs = [(args.test, args.cfg, args.seed)] if single else [
        (test, cfg, seed)
        for seed in range(1, args.seeds + 1)
        for cfg in CONFIGS for test in TEST_IDS
        if seed == 1 or test not in DIRECTED
    ]
    revision = record_rtl_revision(state)
    if not single:
        state.pop("pending_reason", None)
        state["planned_seeds"] = args.seeds
        save_state(state)
    ready = build_questa(args, state)
    instrumented = instrument_questa(args) if ready and collect_coverage else None
    if instrumented is not None:
        probe = [args.vsim, "-c", "-ini", (instrumented / "modelsim.ini").as_posix(),
                 "-coverage", "work.tb_top", "-do", "quit -f -code 0"]
        log = instrumented / "probe.log"
        if invoke(probe, cwd=instrumented, log=log, timeout=40) or FAIL.search(
                log.read_text(encoding="utf-8", errors="replace")):
            instrumented = None
    outcomes = []
    signature = input_signature(revision) if ready else None
    reuse = not single and os.environ.get("MINI_NPU_RESUME") == "1" and signature is not None
    if reuse:
        failed_tests = {item["test"] for item in state["runs"].values() if item["status"] == "FAIL"}
        jobs.sort(key=lambda job: job[2] != 1 or job[0] not in failed_tests)
    for test, cfg, seed in jobs:
        key = f"{cfg}/{test}/{seed}"
        previous = state["runs"].get(key, {})
        if reuse and previous.get("status") == "PASS" and previous.get("signature") == signature:
            log = ROOT / previous["detail"]
            if log.is_file():
                output = log.read_text(encoding="utf-8", errors="replace")
            else:
                output = ""
            if PASS.search(output) and not FAIL.search(output):
                previous["assert"] = assertion_counts(output)
                info(f"{key} verified pass retained")
                outcomes.append(True)
                continue
        if ready:
            info(f"{key}")
            covered = instrumented is not None and test in COVER_TESTS and seed == coverage_seed(test, args.seeds)
            library = (instrumented if covered else OUT / "questa_compile") / "work"
            outcome = run_one(args, test, cfg, seed, library=library, coverage=covered)
        else:
            outcome = {"test": test, "cfg": cfg, "seed": seed, "status": "BLOCKED",
                       "detail": state["build"]["questa_compile"]["detail"]}
        outcome["signature"] = signature
        state["runs"][key] = outcome
        outcomes.append(outcome["status"] == "PASS")
        if ready:
            save_state(state)
    info(f"{sum(outcomes)}/{len(outcomes)} simulation tuples passed")
    return all(outcomes)


def selfcheck(args, state):
    """Qualify all assertion groups and distinct scoreboard comparison sites."""
    ready = build_questa(args, state)
    jobs = [(f"A{key:02d}", test, key, "") for key, test in SV_FAULT_CASES.items()]
    jobs.extend((kind, test, 0, kind) for kind, test in SCORE_FAULT_CASES.items())
    signature = input_signature(rtl_revision()) if ready else None
    reuse = os.environ.get("MINI_NPU_RESUME") == "1" and signature is not None
    results = []
    for name, test, self_id, score in jobs:
        previous = state["selfcheck"].get(name, {})
        if reuse and previous.get("status") == "PASS" and previous.get("signature") == signature:
            log = ROOT / previous["detail"]
            if log.is_file() and PASS.search(log.read_text(encoding="utf-8", errors="replace")):
                info(f"selfcheck {name} verified pass retained")
                results.append(True)
                continue
        if ready:
            info(f"selfcheck {name} using {test}")
            outcome = run_one(args, test, "arr8", 2 if test == "T05" else 1,
                              library=OUT / "questa_compile" / "work",
                              self_id=self_id, score=score)
        else:
            outcome = {"test": test, "cfg": "arr8", "seed": 1, "status": "BLOCKED",
                       "detail": state["build"]["questa_compile"]["detail"]}
        outcome["signature"] = signature
        state["selfcheck"][name] = outcome
        save_state(state)
        results.append(outcome["status"] == "PASS")
    return all(results)


def qualify_golden(state):
    """Run exact arithmetic qualification and retain the summary for sign-off."""
    log = OUT / "pytest.log"
    result = invoke([sys.executable, "-m", "pytest", "-q", str(DV / "test_golden.py")],
                    cwd=OUT, log=log, timeout=120)
    summary = log.read_text(encoding="utf-8", errors="replace").splitlines()
    info(summary[-1] if summary else "pytest produced no output")
    state["build"]["pytest"] = {"status": "PASS" if result == 0 else "FAIL",
                                 "detail": summary[-1] if summary else "see sim_out/mini_npu/pytest.log"}
    return result == 0


def main():
    """Execute one make target and preserve evidence even when a prerequisite fails."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vlib", default="vlib")
    parser.add_argument("--vlog", default="vlog")
    parser.add_argument("--vsim", default="vsim")
    parser.add_argument("--verilator", default="verilator")
    parser.add_argument("action", choices=("compile", "run", "regress", "selfcheck", "lint",
                                           "traceability", "cov", "report", "ci", "clean"))
    parser.add_argument("--cfg", choices=CONFIGS, default="arr8")
    parser.add_argument("--test", choices=TEST_IDS, default="T01")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--seeds", type=int, default=10)
    parser.add_argument("--wave", action="store_true")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    if args.seeds < 1 or not 0 <= args.seed < 2**31:
        parser.error("seed count must be positive and seed must fit a signed 32-bit plusarg")
    if args.action == "clean":
        # Only remove this tool's fixed staging directory and never the MNIST cache.
        if OUT.is_symlink() or OUT.resolve() != OUT:
            parser.error("unsafe simulation output path")
        if OUT.exists():
            shutil.rmtree(OUT)
        return 0

    state = load_state()
    ok = True
    if args.action == "ci":
        record_rtl_revision(state)
        checks = [qualify_golden(state), lint_all(args, state)]
        qualify_first = os.environ.get("MINI_NPU_RESUME") == "1" and all(
            f"{cfg}/{test}/1" in state["runs"] for cfg in CONFIGS for test in TEST_IDS
        )
        if qualify_first:
            checks.append(selfcheck(args, state))
        checks.append(matrix(args, state, collect_coverage=True))
        if not qualify_first:
            checks.append(selfcheck(args, state))
        checks.append(traceability(ROOT, TEST_IDS))
        code_coverage(args, state)
        save_state(state)
        coverage_ok = write_report(ROOT, state, required_bins())
        ok = all(checks) and coverage_ok
    elif args.action == "compile":
        ok = build_questa(args, state)
    elif args.action in ("run", "regress"):
        ok = matrix(args, state, single=args.action == "run")
    elif args.action == "lint":
        ok = lint_all(args, state)
    elif args.action == "selfcheck":
        ok = selfcheck(args, state)
    elif args.action == "traceability":
        ok = traceability(ROOT, TEST_IDS)
    else:
        if args.action == "cov":
            code_coverage(args, state)
        coverage_ok = write_report(ROOT, state, required_bins())
        ok = args.action == "report" or coverage_ok
    save_state(state)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
