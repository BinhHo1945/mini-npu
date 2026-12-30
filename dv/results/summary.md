# Mini NPU Verification Summary

NPU-SPEC 1.0 applies to arr8 and arr16.

RTL revision: 2c29b41.

| Result | Simulation tuples |
|---|---:|
| PASS | 246 |
| FAIL | 0 |
| BLOCKED | 0 |
| PENDING | 0 |

## Environment and build

| Check | Result | Evidence |
|---|---|---|
| pytest | PASS | 602 passed in 1.08s |
| questa_compile | PASS | sim_out\mini_npu_signoff\questa_compile\vlog.log |
| questa_dv_lint | PASS | sim_out\mini_npu_signoff\questa_dv_lint\vlog.log |
| questa_lint | PASS | sim_out\mini_npu_signoff\questa_lint\vlog.log |
| t04_rejection_coverage | PASS | Both configurations observed the 20 classified rejection bins after their checks passed. |
| t12_reset_store_oracle | PASS | Seed 1 replay passed on both configurations after comparing the completed burst and verifying the unchanged suffix. |
| verilator_lint_arr16 | PASS | sim_out\mini_npu_signoff\verilator_lint_arr16\lint.log |
| verilator_lint_arr8 | PASS | sim_out\mini_npu_signoff\verilator_lint_arr8\lint.log |
| RTL code coverage | PASS | Questa DUT code coverage from 24 representative test runs |

arr8 Branches                      3236      3215        21         1    99.35%

arr8 Conditions                    1368      1350        18         1    98.68%

arr8 Expressions                    224       222         2         1    99.10%

arr8 FSM States                      38        38         0         1   100.00%

arr8 FSM Transitions                 82        63        19         1    76.82%

arr8 Statements                    3788      3786         2         1    99.94%

arr8 Toggles                      67618     63568      4050         1    94.01%

arr8 Total coverage (filtered view): 95.41%

arr16 Branches                      4251      4201        50         1    98.82%

arr16 Conditions                    1448      1402        46         1    96.82%

arr16 Expressions                    228       228         0         1   100.00%

arr16 FSM States                      38        38         0         1   100.00%

arr16 FSM Transitions                 82        63        19         1    76.82%

arr16 Statements                    5066      5057         9         1    99.82%

arr16 Toggles                      99696     94973      4723         1    95.26%

arr16 Total coverage (filtered view): 95.36%

Uncovered RTL code points remain unclassified. The isolation rules allow coverage summaries and port evidence.

## Run matrix

| Configuration | Test | Seed | Result | Evidence |
|---|---|---:|---|---|
| arr16 | T01 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T01\seed-1\run.log |
| arr16 | T02 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T02\seed-1\run.log |
| arr16 | T02 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-2\run.log |
| arr16 | T02 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-3\run.log |
| arr16 | T02 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-4\run.log |
| arr16 | T02 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-5\run.log |
| arr16 | T02 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-6\run.log |
| arr16 | T02 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-7\run.log |
| arr16 | T02 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-8\run.log |
| arr16 | T02 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-9\run.log |
| arr16 | T02 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T02\seed-10\run.log |
| arr16 | T03 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T03\seed-1\run.log |
| arr16 | T03 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-2\run.log |
| arr16 | T03 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-3\run.log |
| arr16 | T03 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-4\run.log |
| arr16 | T03 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-5\run.log |
| arr16 | T03 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-6\run.log |
| arr16 | T03 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-7\run.log |
| arr16 | T03 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-8\run.log |
| arr16 | T03 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-9\run.log |
| arr16 | T03 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T03\seed-10\run.log |
| arr16 | T04 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T04\seed-1\run.log |
| arr16 | T04 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-2\run.log |
| arr16 | T04 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-3\run.log |
| arr16 | T04 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-4\run.log |
| arr16 | T04 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-5\run.log |
| arr16 | T04 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-6\run.log |
| arr16 | T04 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-7\run.log |
| arr16 | T04 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-8\run.log |
| arr16 | T04 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-9\run.log |
| arr16 | T04 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T04\seed-10\run.log |
| arr16 | T05 | 1 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-1\run.log |
| arr16 | T05 | 2 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T05\seed-2\run.log |
| arr16 | T05 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-3\run.log |
| arr16 | T05 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-4\run.log |
| arr16 | T05 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-5\run.log |
| arr16 | T05 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-6\run.log |
| arr16 | T05 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-7\run.log |
| arr16 | T05 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-8\run.log |
| arr16 | T05 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-9\run.log |
| arr16 | T05 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T05\seed-10\run.log |
| arr16 | T06 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T06\seed-1\run.log |
| arr16 | T06 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-2\run.log |
| arr16 | T06 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-3\run.log |
| arr16 | T06 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-4\run.log |
| arr16 | T06 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-5\run.log |
| arr16 | T06 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-6\run.log |
| arr16 | T06 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-7\run.log |
| arr16 | T06 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-8\run.log |
| arr16 | T06 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-9\run.log |
| arr16 | T06 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T06\seed-10\run.log |
| arr16 | T07 | 1 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-1\run.log |
| arr16 | T07 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-2\run.log |
| arr16 | T07 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-3\run.log |
| arr16 | T07 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-4\run.log |
| arr16 | T07 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-5\run.log |
| arr16 | T07 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-6\run.log |
| arr16 | T07 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-7\run.log |
| arr16 | T07 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-8\run.log |
| arr16 | T07 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-9\run.log |
| arr16 | T07 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T07\seed-10\run.log |
| arr16 | T08 | 1 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-1\run.log |
| arr16 | T08 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-2\run.log |
| arr16 | T08 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-3\run.log |
| arr16 | T08 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-4\run.log |
| arr16 | T08 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-5\run.log |
| arr16 | T08 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-6\run.log |
| arr16 | T08 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-7\run.log |
| arr16 | T08 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-8\run.log |
| arr16 | T08 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-9\run.log |
| arr16 | T08 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T08\seed-10\run.log |
| arr16 | T09 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T09\seed-1\run.log |
| arr16 | T09 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-2\run.log |
| arr16 | T09 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-3\run.log |
| arr16 | T09 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-4\run.log |
| arr16 | T09 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-5\run.log |
| arr16 | T09 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-6\run.log |
| arr16 | T09 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-7\run.log |
| arr16 | T09 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-8\run.log |
| arr16 | T09 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-9\run.log |
| arr16 | T09 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T09\seed-10\run.log |
| arr16 | T10 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T10\seed-1\run.log |
| arr16 | T10 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-2\run.log |
| arr16 | T10 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-3\run.log |
| arr16 | T10 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-4\run.log |
| arr16 | T10 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-5\run.log |
| arr16 | T10 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-6\run.log |
| arr16 | T10 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-7\run.log |
| arr16 | T10 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-8\run.log |
| arr16 | T10 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-9\run.log |
| arr16 | T10 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T10\seed-10\run.log |
| arr16 | T11 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T11\seed-1\run.log |
| arr16 | T11 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-2\run.log |
| arr16 | T11 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-3\run.log |
| arr16 | T11 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-4\run.log |
| arr16 | T11 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-5\run.log |
| arr16 | T11 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-6\run.log |
| arr16 | T11 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-7\run.log |
| arr16 | T11 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-8\run.log |
| arr16 | T11 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-9\run.log |
| arr16 | T11 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T11\seed-10\run.log |
| arr16 | T12 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T12\seed-1\run.log |
| arr16 | T12 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-2\run.log |
| arr16 | T12 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-3\run.log |
| arr16 | T12 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-4\run.log |
| arr16 | T12 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-5\run.log |
| arr16 | T12 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-6\run.log |
| arr16 | T12 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-7\run.log |
| arr16 | T12 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-8\run.log |
| arr16 | T12 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-9\run.log |
| arr16 | T12 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T12\seed-10\run.log |
| arr16 | T13 | 1 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-1\run.log |
| arr16 | T13 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-2\run.log |
| arr16 | T13 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-3\run.log |
| arr16 | T13 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-4\run.log |
| arr16 | T13 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-5\run.log |
| arr16 | T13 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-6\run.log |
| arr16 | T13 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-7\run.log |
| arr16 | T13 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-8\run.log |
| arr16 | T13 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-9\run.log |
| arr16 | T13 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr16\T13\seed-10\run.log |
| arr16 | T14 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T14\seed-1\run.log |
| arr16 | T15 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr16\T15\seed-1\run.log |
| arr8 | T01 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T01\seed-1\run.log |
| arr8 | T02 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T02\seed-1\run.log |
| arr8 | T02 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-2\run.log |
| arr8 | T02 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-3\run.log |
| arr8 | T02 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-4\run.log |
| arr8 | T02 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-5\run.log |
| arr8 | T02 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-6\run.log |
| arr8 | T02 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-7\run.log |
| arr8 | T02 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-8\run.log |
| arr8 | T02 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-9\run.log |
| arr8 | T02 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T02\seed-10\run.log |
| arr8 | T03 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T03\seed-1\run.log |
| arr8 | T03 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-2\run.log |
| arr8 | T03 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-3\run.log |
| arr8 | T03 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-4\run.log |
| arr8 | T03 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-5\run.log |
| arr8 | T03 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-6\run.log |
| arr8 | T03 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-7\run.log |
| arr8 | T03 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-8\run.log |
| arr8 | T03 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-9\run.log |
| arr8 | T03 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T03\seed-10\run.log |
| arr8 | T04 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T04\seed-1\run.log |
| arr8 | T04 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-2\run.log |
| arr8 | T04 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-3\run.log |
| arr8 | T04 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-4\run.log |
| arr8 | T04 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-5\run.log |
| arr8 | T04 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-6\run.log |
| arr8 | T04 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-7\run.log |
| arr8 | T04 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-8\run.log |
| arr8 | T04 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-9\run.log |
| arr8 | T04 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T04\seed-10\run.log |
| arr8 | T05 | 1 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-1\run.log |
| arr8 | T05 | 2 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T05\seed-2\run.log |
| arr8 | T05 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-3\run.log |
| arr8 | T05 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-4\run.log |
| arr8 | T05 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-5\run.log |
| arr8 | T05 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-6\run.log |
| arr8 | T05 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-7\run.log |
| arr8 | T05 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-8\run.log |
| arr8 | T05 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-9\run.log |
| arr8 | T05 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T05\seed-10\run.log |
| arr8 | T06 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T06\seed-1\run.log |
| arr8 | T06 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-2\run.log |
| arr8 | T06 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-3\run.log |
| arr8 | T06 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-4\run.log |
| arr8 | T06 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-5\run.log |
| arr8 | T06 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-6\run.log |
| arr8 | T06 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-7\run.log |
| arr8 | T06 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-8\run.log |
| arr8 | T06 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-9\run.log |
| arr8 | T06 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T06\seed-10\run.log |
| arr8 | T07 | 1 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-1\run.log |
| arr8 | T07 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-2\run.log |
| arr8 | T07 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-3\run.log |
| arr8 | T07 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-4\run.log |
| arr8 | T07 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-5\run.log |
| arr8 | T07 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-6\run.log |
| arr8 | T07 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-7\run.log |
| arr8 | T07 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-8\run.log |
| arr8 | T07 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-9\run.log |
| arr8 | T07 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T07\seed-10\run.log |
| arr8 | T08 | 1 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-1\run.log |
| arr8 | T08 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-2\run.log |
| arr8 | T08 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-3\run.log |
| arr8 | T08 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-4\run.log |
| arr8 | T08 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-5\run.log |
| arr8 | T08 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-6\run.log |
| arr8 | T08 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-7\run.log |
| arr8 | T08 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-8\run.log |
| arr8 | T08 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-9\run.log |
| arr8 | T08 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T08\seed-10\run.log |
| arr8 | T09 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T09\seed-1\run.log |
| arr8 | T09 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-2\run.log |
| arr8 | T09 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-3\run.log |
| arr8 | T09 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-4\run.log |
| arr8 | T09 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-5\run.log |
| arr8 | T09 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-6\run.log |
| arr8 | T09 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-7\run.log |
| arr8 | T09 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-8\run.log |
| arr8 | T09 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-9\run.log |
| arr8 | T09 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T09\seed-10\run.log |
| arr8 | T10 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T10\seed-1\run.log |
| arr8 | T10 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-2\run.log |
| arr8 | T10 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-3\run.log |
| arr8 | T10 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-4\run.log |
| arr8 | T10 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-5\run.log |
| arr8 | T10 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-6\run.log |
| arr8 | T10 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-7\run.log |
| arr8 | T10 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-8\run.log |
| arr8 | T10 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-9\run.log |
| arr8 | T10 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T10\seed-10\run.log |
| arr8 | T11 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T11\seed-1\run.log |
| arr8 | T11 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-2\run.log |
| arr8 | T11 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-3\run.log |
| arr8 | T11 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-4\run.log |
| arr8 | T11 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-5\run.log |
| arr8 | T11 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-6\run.log |
| arr8 | T11 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-7\run.log |
| arr8 | T11 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-8\run.log |
| arr8 | T11 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-9\run.log |
| arr8 | T11 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T11\seed-10\run.log |
| arr8 | T12 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T12\seed-1\run.log |
| arr8 | T12 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-2\run.log |
| arr8 | T12 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-3\run.log |
| arr8 | T12 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-4\run.log |
| arr8 | T12 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-5\run.log |
| arr8 | T12 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-6\run.log |
| arr8 | T12 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-7\run.log |
| arr8 | T12 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-8\run.log |
| arr8 | T12 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-9\run.log |
| arr8 | T12 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T12\seed-10\run.log |
| arr8 | T13 | 1 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-1\run.log |
| arr8 | T13 | 2 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-2\run.log |
| arr8 | T13 | 3 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-3\run.log |
| arr8 | T13 | 4 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-4\run.log |
| arr8 | T13 | 5 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-5\run.log |
| arr8 | T13 | 6 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-6\run.log |
| arr8 | T13 | 7 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-7\run.log |
| arr8 | T13 | 8 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-8\run.log |
| arr8 | T13 | 9 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-9\run.log |
| arr8 | T13 | 10 | PASS | sim_out\mini_npu_signoff\regress\arr8\T13\seed-10\run.log |
| arr8 | T14 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T14\seed-1\run.log |
| arr8 | T15 | 1 | PASS | sim_out\mini_npu_signoff\code_coverage\arr8\T15\seed-1\run.log |

## Assertion results

| ID | Attempts | Passed | Failed |
|---|---:|---:|---:|
| A01 | 11342112 | 11342112 | 0 |
| A02 | 11341506 | 11341506 | 0 |
| A03 | 11342112 | 11342112 | 0 |
| A04 | 11341506 | 11341506 | 0 |
| A05 | 140761 | 140761 | 0 |
| A06 | 5615461 | 5615461 | 0 |
| A07 | 103201 | 103201 | 0 |
| A08 | 377214 | 377214 | 0 |
| A09 | 2457552 | 2457552 | 0 |
| A10 | 873726 | 873726 | 0 |
| A11 | 5206230 | 5206230 | 0 |
| A12 | 11342112 | 11342112 | 0 |
| A13 | 3626 | 3626 | 0 |
| A14 | 4343513 | 4343513 | 0 |
| A15 | 11342112 | 11342112 | 0 |
| A16 | 11342112 | 11342112 | 0 |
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
| arr8 | G06 | 51 | 51 | PASS |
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
| arr16 | G06 | 51 | 51 | PASS |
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

The regression hit 3526/3526 mandatory configuration bins.

### Uncovered bins

All required functional bins were observed.

## Bug status

| Bug | Status |
|---|---|
| None recorded | — |

## Known limitations

- See the verification plan for undefined behavior, the port-only observability limits, and the open precedence question for ERR-014.
- DUT regressions, checker fault detection and numeric coverage require an elaborated npu_top.
- Code coverage must come from an RTL simulation using the authorized file list.

Sign-off is PASS.
