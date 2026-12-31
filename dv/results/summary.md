# Mini NPU Verification Summary

NPU-SPEC 1.1 applies to arr8 and arr16.

RTL revision: 2c29b41.

| Result | Simulation tuples |
|---|---:|
| PASS | 246 |
| FAIL | 0 |
| BLOCKED | 0 |
| PENDING | 0 |

## Environment and build

| Check | Result | Detail |
|---|---|---|
| pytest | PASS | 616 passed in 0.78s |
| questa_compile | PASS | — |
| questa_dv_lint | PASS | — |
| questa_lint | PASS | — |
| t04_rejection_coverage | PASS | Both configurations observed the 20 classified rejection bins. |
| t12_reset_store_oracle | PASS | Both configurations checked the completed burst and unchanged suffix on reset. |
| verilator_lint_arr16 | PASS | — |
| verilator_lint_arr8 | PASS | — |
| RTL code coverage | PASS | Questa DUT code coverage from 24 representative test runs |

arr8 Branches                      3236      3215        21         1    99.35%

arr8 Conditions                    1368      1350        18         1    98.68%

arr8 Expressions                    224       222         2         1    99.10%

arr8 FSM States                      38        38         0         1   100.00%

arr8 FSM Transitions                 82        63        19         1    76.82%

arr8 Statements                    3788      3786         2         1    99.94%

arr8 Toggles                      67618     63598      4020         1    94.05%

arr8 Total coverage (filtered view): 95.42%

arr16 Branches                      4251      4201        50         1    98.82%

arr16 Conditions                    1448      1402        46         1    96.82%

arr16 Expressions                    228       228         0         1   100.00%

arr16 FSM States                      38        38         0         1   100.00%

arr16 FSM Transitions                 82        63        19         1    76.82%

arr16 Statements                    5066      5057         9         1    99.82%

arr16 Toggles                      99696     94978      4718         1    95.26%

arr16 Total coverage (filtered view): 95.36%

Uncovered RTL code points remain unclassified. Aggregate FSM counts give no transition identities or reachability evidence. The verification plan records the supplemental port-level replay.

## ERR-014 error precedence

| Scenario | Result | Checks at a failing read or write handshake |
|---|---|---|
| Admissible FENCE | PASS | OKAY, retained REJECT and discarded FENCE. |
| Invalid command | PASS | SLVERR and REJECT=2 with room in both queues. |
| Full DMA queue | PASS | SLVERR and REJECT=3 for a valid LOAD. |
| Full compute queue | PASS | SLVERR and REJECT=3 for a valid LN. |
| FENCE with full DMA queue | PASS | SLVERR and REJECT=3 with room in compute. |
| FENCE with full compute queue | PASS | SLVERR and REJECT=3 with room in DMA. |
| Invalid command with both queues full | PASS | SLVERR and REJECT=2 before the full-queue rule. |

## Run matrix

| Configuration | Test | Seed | Result |
|---|---|---:|---|
| arr16 | T01 | 1 | PASS |
| arr16 | T02 | 1 | PASS |
| arr16 | T02 | 2 | PASS |
| arr16 | T02 | 3 | PASS |
| arr16 | T02 | 4 | PASS |
| arr16 | T02 | 5 | PASS |
| arr16 | T02 | 6 | PASS |
| arr16 | T02 | 7 | PASS |
| arr16 | T02 | 8 | PASS |
| arr16 | T02 | 9 | PASS |
| arr16 | T02 | 10 | PASS |
| arr16 | T03 | 1 | PASS |
| arr16 | T03 | 2 | PASS |
| arr16 | T03 | 3 | PASS |
| arr16 | T03 | 4 | PASS |
| arr16 | T03 | 5 | PASS |
| arr16 | T03 | 6 | PASS |
| arr16 | T03 | 7 | PASS |
| arr16 | T03 | 8 | PASS |
| arr16 | T03 | 9 | PASS |
| arr16 | T03 | 10 | PASS |
| arr16 | T04 | 1 | PASS |
| arr16 | T04 | 2 | PASS |
| arr16 | T04 | 3 | PASS |
| arr16 | T04 | 4 | PASS |
| arr16 | T04 | 5 | PASS |
| arr16 | T04 | 6 | PASS |
| arr16 | T04 | 7 | PASS |
| arr16 | T04 | 8 | PASS |
| arr16 | T04 | 9 | PASS |
| arr16 | T04 | 10 | PASS |
| arr16 | T05 | 1 | PASS |
| arr16 | T05 | 2 | PASS |
| arr16 | T05 | 3 | PASS |
| arr16 | T05 | 4 | PASS |
| arr16 | T05 | 5 | PASS |
| arr16 | T05 | 6 | PASS |
| arr16 | T05 | 7 | PASS |
| arr16 | T05 | 8 | PASS |
| arr16 | T05 | 9 | PASS |
| arr16 | T05 | 10 | PASS |
| arr16 | T06 | 1 | PASS |
| arr16 | T06 | 2 | PASS |
| arr16 | T06 | 3 | PASS |
| arr16 | T06 | 4 | PASS |
| arr16 | T06 | 5 | PASS |
| arr16 | T06 | 6 | PASS |
| arr16 | T06 | 7 | PASS |
| arr16 | T06 | 8 | PASS |
| arr16 | T06 | 9 | PASS |
| arr16 | T06 | 10 | PASS |
| arr16 | T07 | 1 | PASS |
| arr16 | T07 | 2 | PASS |
| arr16 | T07 | 3 | PASS |
| arr16 | T07 | 4 | PASS |
| arr16 | T07 | 5 | PASS |
| arr16 | T07 | 6 | PASS |
| arr16 | T07 | 7 | PASS |
| arr16 | T07 | 8 | PASS |
| arr16 | T07 | 9 | PASS |
| arr16 | T07 | 10 | PASS |
| arr16 | T08 | 1 | PASS |
| arr16 | T08 | 2 | PASS |
| arr16 | T08 | 3 | PASS |
| arr16 | T08 | 4 | PASS |
| arr16 | T08 | 5 | PASS |
| arr16 | T08 | 6 | PASS |
| arr16 | T08 | 7 | PASS |
| arr16 | T08 | 8 | PASS |
| arr16 | T08 | 9 | PASS |
| arr16 | T08 | 10 | PASS |
| arr16 | T09 | 1 | PASS |
| arr16 | T09 | 2 | PASS |
| arr16 | T09 | 3 | PASS |
| arr16 | T09 | 4 | PASS |
| arr16 | T09 | 5 | PASS |
| arr16 | T09 | 6 | PASS |
| arr16 | T09 | 7 | PASS |
| arr16 | T09 | 8 | PASS |
| arr16 | T09 | 9 | PASS |
| arr16 | T09 | 10 | PASS |
| arr16 | T10 | 1 | PASS |
| arr16 | T10 | 2 | PASS |
| arr16 | T10 | 3 | PASS |
| arr16 | T10 | 4 | PASS |
| arr16 | T10 | 5 | PASS |
| arr16 | T10 | 6 | PASS |
| arr16 | T10 | 7 | PASS |
| arr16 | T10 | 8 | PASS |
| arr16 | T10 | 9 | PASS |
| arr16 | T10 | 10 | PASS |
| arr16 | T11 | 1 | PASS |
| arr16 | T11 | 2 | PASS |
| arr16 | T11 | 3 | PASS |
| arr16 | T11 | 4 | PASS |
| arr16 | T11 | 5 | PASS |
| arr16 | T11 | 6 | PASS |
| arr16 | T11 | 7 | PASS |
| arr16 | T11 | 8 | PASS |
| arr16 | T11 | 9 | PASS |
| arr16 | T11 | 10 | PASS |
| arr16 | T12 | 1 | PASS |
| arr16 | T12 | 2 | PASS |
| arr16 | T12 | 3 | PASS |
| arr16 | T12 | 4 | PASS |
| arr16 | T12 | 5 | PASS |
| arr16 | T12 | 6 | PASS |
| arr16 | T12 | 7 | PASS |
| arr16 | T12 | 8 | PASS |
| arr16 | T12 | 9 | PASS |
| arr16 | T12 | 10 | PASS |
| arr16 | T13 | 1 | PASS |
| arr16 | T13 | 2 | PASS |
| arr16 | T13 | 3 | PASS |
| arr16 | T13 | 4 | PASS |
| arr16 | T13 | 5 | PASS |
| arr16 | T13 | 6 | PASS |
| arr16 | T13 | 7 | PASS |
| arr16 | T13 | 8 | PASS |
| arr16 | T13 | 9 | PASS |
| arr16 | T13 | 10 | PASS |
| arr16 | T14 | 1 | PASS |
| arr16 | T15 | 1 | PASS |
| arr8 | T01 | 1 | PASS |
| arr8 | T02 | 1 | PASS |
| arr8 | T02 | 2 | PASS |
| arr8 | T02 | 3 | PASS |
| arr8 | T02 | 4 | PASS |
| arr8 | T02 | 5 | PASS |
| arr8 | T02 | 6 | PASS |
| arr8 | T02 | 7 | PASS |
| arr8 | T02 | 8 | PASS |
| arr8 | T02 | 9 | PASS |
| arr8 | T02 | 10 | PASS |
| arr8 | T03 | 1 | PASS |
| arr8 | T03 | 2 | PASS |
| arr8 | T03 | 3 | PASS |
| arr8 | T03 | 4 | PASS |
| arr8 | T03 | 5 | PASS |
| arr8 | T03 | 6 | PASS |
| arr8 | T03 | 7 | PASS |
| arr8 | T03 | 8 | PASS |
| arr8 | T03 | 9 | PASS |
| arr8 | T03 | 10 | PASS |
| arr8 | T04 | 1 | PASS |
| arr8 | T04 | 2 | PASS |
| arr8 | T04 | 3 | PASS |
| arr8 | T04 | 4 | PASS |
| arr8 | T04 | 5 | PASS |
| arr8 | T04 | 6 | PASS |
| arr8 | T04 | 7 | PASS |
| arr8 | T04 | 8 | PASS |
| arr8 | T04 | 9 | PASS |
| arr8 | T04 | 10 | PASS |
| arr8 | T05 | 1 | PASS |
| arr8 | T05 | 2 | PASS |
| arr8 | T05 | 3 | PASS |
| arr8 | T05 | 4 | PASS |
| arr8 | T05 | 5 | PASS |
| arr8 | T05 | 6 | PASS |
| arr8 | T05 | 7 | PASS |
| arr8 | T05 | 8 | PASS |
| arr8 | T05 | 9 | PASS |
| arr8 | T05 | 10 | PASS |
| arr8 | T06 | 1 | PASS |
| arr8 | T06 | 2 | PASS |
| arr8 | T06 | 3 | PASS |
| arr8 | T06 | 4 | PASS |
| arr8 | T06 | 5 | PASS |
| arr8 | T06 | 6 | PASS |
| arr8 | T06 | 7 | PASS |
| arr8 | T06 | 8 | PASS |
| arr8 | T06 | 9 | PASS |
| arr8 | T06 | 10 | PASS |
| arr8 | T07 | 1 | PASS |
| arr8 | T07 | 2 | PASS |
| arr8 | T07 | 3 | PASS |
| arr8 | T07 | 4 | PASS |
| arr8 | T07 | 5 | PASS |
| arr8 | T07 | 6 | PASS |
| arr8 | T07 | 7 | PASS |
| arr8 | T07 | 8 | PASS |
| arr8 | T07 | 9 | PASS |
| arr8 | T07 | 10 | PASS |
| arr8 | T08 | 1 | PASS |
| arr8 | T08 | 2 | PASS |
| arr8 | T08 | 3 | PASS |
| arr8 | T08 | 4 | PASS |
| arr8 | T08 | 5 | PASS |
| arr8 | T08 | 6 | PASS |
| arr8 | T08 | 7 | PASS |
| arr8 | T08 | 8 | PASS |
| arr8 | T08 | 9 | PASS |
| arr8 | T08 | 10 | PASS |
| arr8 | T09 | 1 | PASS |
| arr8 | T09 | 2 | PASS |
| arr8 | T09 | 3 | PASS |
| arr8 | T09 | 4 | PASS |
| arr8 | T09 | 5 | PASS |
| arr8 | T09 | 6 | PASS |
| arr8 | T09 | 7 | PASS |
| arr8 | T09 | 8 | PASS |
| arr8 | T09 | 9 | PASS |
| arr8 | T09 | 10 | PASS |
| arr8 | T10 | 1 | PASS |
| arr8 | T10 | 2 | PASS |
| arr8 | T10 | 3 | PASS |
| arr8 | T10 | 4 | PASS |
| arr8 | T10 | 5 | PASS |
| arr8 | T10 | 6 | PASS |
| arr8 | T10 | 7 | PASS |
| arr8 | T10 | 8 | PASS |
| arr8 | T10 | 9 | PASS |
| arr8 | T10 | 10 | PASS |
| arr8 | T11 | 1 | PASS |
| arr8 | T11 | 2 | PASS |
| arr8 | T11 | 3 | PASS |
| arr8 | T11 | 4 | PASS |
| arr8 | T11 | 5 | PASS |
| arr8 | T11 | 6 | PASS |
| arr8 | T11 | 7 | PASS |
| arr8 | T11 | 8 | PASS |
| arr8 | T11 | 9 | PASS |
| arr8 | T11 | 10 | PASS |
| arr8 | T12 | 1 | PASS |
| arr8 | T12 | 2 | PASS |
| arr8 | T12 | 3 | PASS |
| arr8 | T12 | 4 | PASS |
| arr8 | T12 | 5 | PASS |
| arr8 | T12 | 6 | PASS |
| arr8 | T12 | 7 | PASS |
| arr8 | T12 | 8 | PASS |
| arr8 | T12 | 9 | PASS |
| arr8 | T12 | 10 | PASS |
| arr8 | T13 | 1 | PASS |
| arr8 | T13 | 2 | PASS |
| arr8 | T13 | 3 | PASS |
| arr8 | T13 | 4 | PASS |
| arr8 | T13 | 5 | PASS |
| arr8 | T13 | 6 | PASS |
| arr8 | T13 | 7 | PASS |
| arr8 | T13 | 8 | PASS |
| arr8 | T13 | 9 | PASS |
| arr8 | T13 | 10 | PASS |
| arr8 | T14 | 1 | PASS |
| arr8 | T15 | 1 | PASS |

## Assertion results

| ID | Attempts | Passed | Failed |
|---|---:|---:|---:|
| A01 | 12780352 | 12780352 | 0 |
| A02 | 12779746 | 12779746 | 0 |
| A03 | 12780352 | 12780352 | 0 |
| A04 | 12779746 | 12779746 | 0 |
| A05 | 140761 | 140761 | 0 |
| A06 | 6334581 | 6334581 | 0 |
| A07 | 103201 | 103201 | 0 |
| A08 | 386814 | 386814 | 0 |
| A09 | 2477952 | 2477952 | 0 |
| A10 | 1018206 | 1018206 | 0 |
| A11 | 5889190 | 5889190 | 0 |
| A12 | 12780352 | 12780352 | 0 |
| A13 | 3626 | 3626 | 0 |
| A14 | 4707173 | 4707173 | 0 |
| A15 | 12780352 | 12780352 | 0 |
| A16 | 12780352 | 12780352 | 0 |
| A17 | 1614 | 1614 | 0 |
| A18 | 1614 | 1614 | 0 |

Assertions with zero observed antecedents include none.

## Checker qualification

| Check | Test | Result |
|---|---|---|
| A01 | T02 | PASS |
| A02 | T02 | PASS |
| A03 | T02 | PASS |
| A04 | T02 | PASS |
| A05 | T02 | PASS |
| A06 | T01 | PASS |
| A07 | T05 | PASS |
| A08 | T05 | PASS |
| A09 | T05 | PASS |
| A10 | T05 | PASS |
| A11 | T01 | PASS |
| A12 | T11 | PASS |
| A13 | T03 | PASS |
| A14 | T05 | PASS |
| A15 | T01 | PASS |
| A16 | T06 | PASS |
| A17 | T12 | PASS |
| A18 | T12 | PASS |
| bresp | T01 | PASS |
| burst | T05 | PASS |
| byte | T05 | PASS |
| compute | T11 | PASS |
| image | T05 | PASS |
| rdata | T01 | PASS |
| rresp | T01 | PASS |
| wstrb | T05 | PASS |

## Functional coverage

| Configuration | Group | Hit | Required | Result |
|---|---|---:|---:|---|
| arr8 | G01 | 533 | 533 | PASS |
| arr8 | G02 | 11 | 11 | PASS |
| arr8 | G03 | 41 | 41 | PASS |
| arr8 | G04 | 10 | 10 | PASS |
| arr8 | G05 | 52 | 52 | PASS |
| arr8 | G06 | 65 | 65 | PASS |
| arr8 | G07 | 15 | 15 | PASS |
| arr8 | G08 | 18 | 18 | PASS |
| arr8 | G09 | 11 | 11 | PASS |
| arr8 | G10 | 556 | 556 | PASS |
| arr8 | G11 | 269 | 269 | PASS |
| arr8 | G12 | 21 | 21 | PASS |
| arr8 | G13 | 138 | 138 | PASS |
| arr8 | G14 | 15 | 15 | PASS |
| arr8 | G15 | 18 | 18 | PASS |
| arr8 | G16 | 4 | 4 | PASS |
| arr16 | G01 | 533 | 533 | PASS |
| arr16 | G02 | 11 | 11 | PASS |
| arr16 | G03 | 41 | 41 | PASS |
| arr16 | G04 | 10 | 10 | PASS |
| arr16 | G05 | 52 | 52 | PASS |
| arr16 | G06 | 65 | 65 | PASS |
| arr16 | G07 | 15 | 15 | PASS |
| arr16 | G08 | 18 | 18 | PASS |
| arr16 | G09 | 11 | 11 | PASS |
| arr16 | G10 | 556 | 556 | PASS |
| arr16 | G11 | 269 | 269 | PASS |
| arr16 | G12 | 21 | 21 | PASS |
| arr16 | G13 | 138 | 138 | PASS |
| arr16 | G14 | 15 | 15 | PASS |
| arr16 | G15 | 18 | 18 | PASS |
| arr16 | G16 | 4 | 4 | PASS |

The regression hit 3554/3554 mandatory configuration bins.

### Uncovered bins

All required functional bins were observed.

## Bug status

| Bug | Status |
|---|---|
| None recorded | — |

## Known limitations

- See the verification plan for undefined behavior, the port-only observability limits, and RTL code coverage findings.
- DUT regressions, checker fault detection and numeric coverage require an elaborated npu_top.
- Code coverage must come from an RTL simulation using the authorized file list.

Sign-off is PASS.
