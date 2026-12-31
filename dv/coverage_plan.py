"""Purpose: Validate plan traceability and merge manual coverage into sign-off.
Ports/Parameters: repository root, regression manifest and mandatory bin set.
Operation: Derive test and requirement IDs from Markdown, validate them in
both directions and preserve every unresolved bin and blocked test in the report.
"""

from collections import Counter
from pathlib import Path
import re

from vectors import DIRECTED, TEST_IDS


# Require both failing response channels for every SPEC 1.1 admission case.
ERR014_SCENARIOS = {
    "admitted": ("Admissible FENCE", "OKAY, retained REJECT and discarded FENCE."),
    "invalid": ("Invalid command", "SLVERR and REJECT=2 with room in both queues."),
    "dma_full": ("Full DMA queue", "SLVERR and REJECT=3 for a valid LOAD."),
    "compute_full": ("Full compute queue", "SLVERR and REJECT=3 for a valid LN."),
    "fence_dma_full": ("FENCE with full DMA queue", "SLVERR and REJECT=3 with room in compute."),
    "fence_compute_full": ("FENCE with full compute queue", "SLVERR and REJECT=3 with room in DMA."),
    "invalid_full": ("Invalid command with both queues full", "SLVERR and REJECT=2 before the full-queue rule."),
}


def required_bins():
    """Enumerate required values and applicable crosses by configuration."""
    groups = {
        "G01": {"host_read", "host_write", "every_offset", "partial_strobes", "push_retention",
                *(f"{access}_offset.{offset:02x}" for access in ("read", "write") for offset in range(256)),
                *(f"wstrb.{strobes:x}" for strobes in range(16))},
        "G02": {"aw_first", "w_first", "aw_w_together", "read_before_write", "first_post_reset",
                *(f"{channel}_stall.{count}" for channel in ("b", "r") for count in (0, 1, 2))},
        "G03": {"idle_checked", "paired_fence", "simultaneous_retire",
                *(f"{queue}_level.{level}" for queue in ("compute", "dma") for level in range(17)),
                *(f"fence_busy.{value}" for value in range(4))},
        "G04": {"compute_issue", "adjacent_compute", "dma_next_issue", "done_snapshot",
                *(f"timed_op.{op}" for op in range(3, 9))},
        "G05": {"observed_burst", "byte_compare", "ideal_timing", "4kb_split", "16_beat_split", "max_rows",
                *(f"burst_beats.{beats}" for beats in range(1, 17)),
                *(f"offset.{start}.{(start + 7) % 8}" for start in range(8)),
                *(f"memory.{mem}.{op}" for op, memories in
                  [(1, (0, 1, 2, 4, 5, 6)), (2, (3, 4, 7))] for mem in memories),
                *(f"{stride}.{kind}" for stride in ("ext_stride", "int_stride")
                  for kind in ("zero", "overlap", "adjacent", "gap")),
                *(f"stall.{channel}" for channel in ("aw", "ar", "w", "r", "b"))},
        "G06": {"read_error", "write_error", "rejected", "first_error_wins", "error_compute_issue",
                "same_edge_push", "ctrl_clear_noop", "recover", "both_full", "invalid_full", "error_invalid",
                "exokay_read", "exokay_write",
                *(f"err014.{scenario}.{direction}"
                  for scenario in ERR014_SCENARIOS for direction in ("read", "write")),
                *(f"reason.{reason}" for reason in (1, 2, 3)),
                *(f"response.{direction}.{code}.{position}"
                  for direction in ("read", "write") for code in (2, 3) for position in ("first", "middle", "last")),
                *(f"read_beat.{position}" for position in ("first", "middle", "last")),
                *(f"reserved_opcode.{op}" for op in range(9, 16)),
                *(f"invalid.{name}" for name in ("dma_direction", "dma_zero_rows", "dma_zero_records",
                  "dma_record_overflow", "dma_external_overflow", "gemm_m", "gemm_k", "gemm_n",
                  "vu_s", "linear_kb", "linear_src_span", "linear_w_span", "attn_alias"))},
        "G07": {"serial_equivalence", "read_only_share", "fence_release",
                *(f"overlap.{direction}.{op}" for direction in (1, 2) for op in range(3, 9))},
        "G08": {"a1", "masked_guard", "inverted_clamp", "signed_tie", "saturation_low", "saturation_high",
                *(f"{dim}.{value}" for dim, values in
                  (("m", (1, 15, 16, 17, 63, 64)), ("k", (1, 783, 784)), ("n", (1, 63, 64))) for value in values)},
        "G09": {"a2", "dst_tail", "column_layout",
                *(f"kb.{value}" for value in range(1, 5)),
                *(f"alias.{value}" for value in range(4))},
        "G10": {"a3", "a4", "a5", "causal.0", "causal.1", "stats_tail", "q_alias",
                "tile_max.rise", "tile_max.same", "tile_max.fall",
                *(f"exp.{value}" for value in range(545)), "exp.65535"},
        "G11": {"a6", "a7", "a8", "ln_variance.zero", "ln_variance.nonzero", "ln_exact_root",
                "ln_floor_root", "gelu_poly.neg", "gelu_poly.zero", "gelu_poly.pos",
                "alias.add", "alias.ln", "alias.gelu", *(f"gelu_x.{value}" for value in range(-128, 128))},
        "G12": {"reset", "idle_retention", "recovery", "live_host_b", "live_host_r", "live_error",
                "live_host_aw", "live_host_w", "live_fence",
                *(f"dma.{phase}" for phase in ("ar_stall", "r_data", "r_wait", "aw_stall", "w_stall", "b_wait")),
                *(f"live_compute.{op}" for op in range(3, 9))},
        "G13": {*(f"opcode.{op}" for op in range(9)),
                *(f"transition.{before}.{after}" for before in range(9) for after in range(9)),
                *(f"input.{op}.{kind}" for op in range(3, 9) for kind in ("zero", "neg", "pos", "min", "max")),
                *(f"output.{op}.{kind}" for op in range(3, 9) for kind in ("zero", "neg", "pos"))},
        "G14": {f"step.{step}" for step in range(1, 16)},
        "G15": {f"step.{step}" for step in range(1, 19)},
        "G16": {"questa_lint", "questa_compile", "verilator_lint", "code_coverage"},
    }
    return {group: {f"{group}.{item}" for item in values} for group, values in groups.items()}


def table_ids(text, prefix):
    """Return identifiers defined in the first column of a Markdown table."""
    return set(re.findall(rf"^\| ({prefix}\d{{2}}) \|", text, re.M))


def traceability(root, tests):
    """Ensure each spec requirement, test, assertion and group is represented."""
    plan = (root / "docs" / "VERIFICATION_PLAN.md").read_text(encoding="utf-8")
    spec = (root / "docs" / "SPEC.md").read_text(encoding="utf-8")
    requirement_pattern = r"^\| ((?:REG|MEM|QUE|DMA|NUM|TIM|ERR|RST|OBS|CON)-\d{3}) \|"
    required = set(re.findall(requirement_pattern, spec, re.M))
    rows = {}
    duplicates = set()
    for line in plan.splitlines():
        if re.match(requirement_pattern, line):
            code, test, sva, group, _ = [value.strip() for value in line.strip("|").split("|")]
            if code in rows:
                duplicates.add(code)
            rows[code] = (test, sva, group)
    plan_tests, plan_sva, plan_groups = [table_ids(plan, prefix) for prefix in ("T", "A", "G")]
    signoff_groups = set(required_bins())
    sv = (root / "dv" / "npu_sva.sv").read_text(encoding="utf-8")
    bench = (root / "dv" / "tb_top.sv").read_text(encoding="utf-8")
    dv_sources = re.sub(r"/\*.*?\*/|//[^\n]*", "", sv + "\n" + bench, flags=re.S)
    dv_sources = re.sub(r'"[^"\n]*"', '""', dv_sources)
    forbidden = re.findall(
        r"\b(?:covergroup|coverpoint|randcase|randsequence|randomize|program|uvm_pkg)\b|DPI-C",
        dv_sources,
    )
    implemented_sva = set(re.findall(r"^\s*(A\d{2})(?:_\w+)?: assert property", sv, re.M))
    failures = []
    if forbidden or len(re.findall(r"\bnpu_top\s*#\(", dv_sources)) != 1 or re.search(r"\bdut\s*\.", dv_sources):
        failures.append("CON-003 or one-DUT port-only architecture check failed")
    if required != set(rows) or duplicates:
        failures.append(f"missing={required - rows.keys()} extra={rows.keys() - required} duplicates={duplicates}")
    if plan_tests != set(tests):
        failures.append(f"plan/runner test mismatch {plan_tests ^ set(tests)}")
    if plan_sva != implemented_sva:
        failures.append(f"plan/implementation SVA mismatch {plan_sva ^ implemented_sva}")
    if plan_groups != signoff_groups:
        failures.append(f"plan/sign-off coverage mismatch {plan_groups ^ signoff_groups}")
    for code, (test, sva, group) in rows.items():
        if (set(test.split(", ")) - plan_tests - {"BUILD"} or
                set(sva.split(", ")) - plan_sva - {"—"} or group not in signoff_groups):
            failures.append(f"{code}: unknown test, assertion or coverage group")
    for message in failures:
        print(f"[FAIL] Traceability {message}")
    if not failures:
        print(f"[PASS] Traceability {len(required)} requirements, {len(plan_tests)} tests, "
              f"{len(plan_sva)} assertion groups, {len(plan_groups)} sign-off coverage groups")
    return not failures


def markdown(value):
    """Escape text fields for Markdown tables."""
    return str(value).replace("|", "\\|").replace("\n", " ")


def case_evidence(runs, test, required, success):
    """Require the stated test's passing-run evidence on both configurations."""
    pending = []
    for cfg in ("arr8", "arr16"):
        matching = [row for row in runs.values() if row["cfg"] == cfg and row["test"] == test]
        if any(row["status"] == "FAIL" for row in matching):
            return "FAIL", f"{cfg} {test} has a failing run."
        hits = {name for row in matching if row["status"] == "PASS"
                for name, count in row.get("cover", {}).items() if count > 0}
        if not required <= hits:
            pending.append(cfg)
    if pending:
        return "PENDING", f"Passing {test} coverage evidence is missing for {', '.join(pending)}."
    return "PASS", success


def write_report(root: Path, state: dict, bins: dict) -> bool:
    """Write an auditable report and return the functional sign-off gate."""
    runs = dict(state["runs"])
    seeds = state.get("planned_seeds", 10)
    for cfg in ("arr8", "arr16"):
        for test in TEST_IDS:
            for seed in range(1, 2 if test in DIRECTED else seeds + 1):
                runs.setdefault(f"{cfg}/{test}/{seed}", {
                    "cfg": cfg, "test": test, "seed": seed, "status": "PENDING",
                    "detail": state.get("pending_reason", "No completed result for the requested matrix"),
                })
    results = Counter(item["status"] for item in runs.values())
    lines = ["# Mini NPU Verification Summary", "",
             "NPU-SPEC 1.1 applies to arr8 and arr16.", ""]
    if state.get("rtl_revision"):
        lines.extend([f"RTL revision: {state['rtl_revision']}.", ""])
    if results["PENDING"] and state.get("pending_reason"):
        lines.extend([state["pending_reason"] + ".", ""])
    lines.extend(["| Result | Simulation tuples |", "|---|---:|"])
    for status in ("PASS", "FAIL", "BLOCKED", "PENDING"):
        lines.append(f"| {status} | {results[status]} |")
    lines.extend(["", "## Environment and build", "", "| Check | Result | Detail |", "|---|---|---|"])
    rejection_bins = {name for name in bins["G06"]
                      if name.startswith(("G06.invalid.", "G06.reserved_opcode."))}
    t04 = case_evidence(runs, "T04", rejection_bins,
                           f"Both configurations observed the {len(rejection_bins)} classified rejection bins.")
    t12 = case_evidence(runs, "T12", {"G12.dma.b_wait"},
                           "Both configurations checked the completed burst and unchanged suffix on reset.")
    evidence = {"t04_rejection_coverage": t04, "t12_reset_store_oracle": t12}
    for name in sorted(state["build"].keys() | evidence.keys()):
        if name in evidence:
            status, detail = evidence[name]
        else:
            item = state["build"][name]
            status = item["status"]
            detail = "—" if item["detail"].endswith(".log") else item["detail"]
        lines.append(f"| {name} | {status} | {markdown(detail)} |")
    code_coverage = state.get("coverage", {})
    lines.append(f"| RTL code coverage | {code_coverage.get('status', 'PENDING')} | "
                 f"{markdown(code_coverage.get('detail', 'No RTL code coverage result'))} |")
    for item in code_coverage.get("result", ()):
        lines.extend(["", markdown(item)])
    if code_coverage.get("result"):
        lines.extend(["", "Uncovered RTL code points remain unclassified. "
                      "Aggregate FSM counts give no transition identities or reachability evidence. "
                      "The verification plan records the supplemental port-level replay."])
    lines.extend(["", "## ERR-014 error precedence", "",
                  "| Scenario | Result | Checks at a failing read or write handshake |", "|---|---|---|"])
    err014_results = []
    for scenario, (label, expected) in ERR014_SCENARIOS.items():
        status, detail = case_evidence(
            runs, "T06", {f"G06.err014.{scenario}.{direction}" for direction in ("read", "write")}, expected,
        )
        err014_results.append(status)
        lines.append(f"| {label} | {status} | {detail} |")

    lines.extend(["", "## Run matrix", "", "| Configuration | Test | Seed | Result |", "|---|---|---:|---|"])
    for item in sorted(runs.values(), key=lambda item: (item["cfg"], item["test"], item["seed"])):
        lines.append(f"| {item['cfg']} | {item['test']} | {item['seed']} | {item['status']} |")

    # Sum assertion diagnostics from all ordinary runs. Exclude deliberately corrupted copies.
    lines.extend(["", "## Assertion results", "", "| ID | Attempts | Passed | Failed |",
                  "|---|---:|---:|---:|"])
    vacuous = []
    for number in range(1, 19):
        name = f"A{number:02d}"
        counts = [item.get("assert", {}).get(name, [0, 0, 0]) for item in runs.values()]
        attempts, passes, fails = [sum(count[index] for count in counts) for index in range(3)]
        lines.append(f"| {name} | {attempts} | {passes} | {fails} |")
        if attempts == 0:
            vacuous.append(name)
    lines.extend(["", f"Assertions with zero observed antecedents include {', '.join(vacuous) if vacuous else 'none'}.",
                  "", "## Checker qualification", "", "| Check | Test | Result |", "|---|---|---|"])
    for name, item in sorted(state["selfcheck"].items()):
        lines.append(f"| {name} | {item['test']} | {item['status']} |")

    # Merge manually observed functional bins only from passing runs.
    coverage = {cfg: set() for cfg in ("arr8", "arr16")}
    for item in runs.values():
        if item["status"] == "PASS":
            coverage[item["cfg"]].update(key for key, value in item.get("cover", {}).items() if value > 0)
    for cfg, observed in coverage.items():
        for tool, key in (("questa_lint", "questa_lint"), ("questa_compile", "questa_compile"),
                          ("verilator_lint", f"verilator_lint_{cfg}")):
            if state["build"].get(key, {}).get("status") == "PASS":
                observed.add(f"G16.{tool}")
        if code_coverage.get("status") == "PASS":
            observed.add("G16.code_coverage")
    lines.extend(["", "## Functional coverage", "", "| Configuration | Group | Hit | Required | Result |",
                  "|---|---|---:|---:|---|"])
    holes = []
    all_hits = all_bins = 0
    for cfg, observed in coverage.items():
        for group, expected in sorted(bins.items()):
            missing = expected - observed
            hit = len(expected & observed)
            all_hits += hit
            all_bins += len(expected)
            lines.append(f"| {cfg} | {group} | {hit} | {len(expected)} | {'OPEN' if missing else 'PASS'} |")
            if missing:
                if results["PENDING"]:
                    reason = "Regression in progress"
                else:
                    reason = "No passing DUT run" if results["PASS"] == 0 else "No observation in a passing run"
                if group == "G16":
                    reason = "Build or tool coverage evidence is pending"
                holes.append(f"- {cfg} {group} ({reason}): " + ", ".join(sorted(v.split(".", 1)[1] for v in missing)))
    lines.extend(["", f"The regression hit {all_hits}/{all_bins} mandatory configuration bins.",
                  "", "### Uncovered bins", ""])
    lines.extend(holes or ["All required functional bins were observed."])

    # Report local bug metadata without reproducing report contents.
    lines.extend(["", "## Bug status", "", "| Bug | Status |", "|---|---|"])
    bug_reports = sorted((root / "bug_reports").glob("BUG-*.md"))
    if not bug_reports:
        lines.append("| None recorded | — |")
    for path in bug_reports:
        content = path.read_text(encoding="utf-8", errors="replace")
        match = re.search(r"(?im)^\s*(?:\*\*)?status(?:\*\*)?:\s*(\w+)", content)
        lines.append(f"| {path.name} | {match.group(1) if match else 'open'} |")
    lines.extend(["", "## Known limitations", "",
                  "- See the verification plan for undefined behavior, the port-only observability limits, "
                  "and RTL code coverage findings.",
                  "- DUT regressions, checker fault detection and numeric coverage require an elaborated npu_top.",
                  "- Code coverage must come from an RTL simulation using the authorized file list."])
    checker_ids = {f"A{number:02d}" for number in range(1, 19)} | {
        "bresp", "rdata", "rresp", "burst", "wstrb", "compute", "byte", "image",
    }
    checked = {name for name, item in state["selfcheck"].items() if item["status"] == "PASS"}
    complete = (not holes and not vacuous and not results["FAIL"] and not results["BLOCKED"]
                and not results["PENDING"] and checker_ids <= checked
                and all(status == "PASS" for status in (t04[0], t12[0], *err014_results)))
    lines.extend(["", f"Sign-off is {'PASS' if complete else 'PENDING'}.", ""])
    target = root / "dv" / "results" / "summary.md"
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text("\n".join(lines), encoding="utf-8")
    print(f"[INFO] Report {target} ({all_hits}/{all_bins} mandatory bins)")
    return complete
