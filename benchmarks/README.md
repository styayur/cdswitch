# Coding Efficiency Benchmark v1

This is a paired, operator-run evaluation. No provider access is needed for preparation or aggregation. No real measurements are bundled. Never publish transcripts, credentials, machine paths, generated patches or paid responses.

1. Use PowerShell 7.4+ and a clean checkout. Run `./benchmarks/Invoke-Ceb.ps1 Prepare D:/CEB/pair1 -Agent Codex -Policy Adaptive`. Keep the returned plan outside the workspaces. It gives the prompt and identifiers for each independent task. The script creates 14 isolated directories with identical UTF-8 input, including 6,000 ledger rows. Use a fresh root per pair, agent and policy.
2. Randomize arm order within task. Open only the case directory in a disposable account with no access to the parent, rubric or other cases. Start a fresh native or routed session in that workspace. Use the same client build, tool permissions, limits, prompt and time budget. Record the actual provider and model against request IDs privately. Include all retries, failures, escalations and elapsed time in the original arm. Record cold and warm cache trials separately.
3. A reviewer blinded to the arm checks every criterion in [tasks.json](tasks.json). Test untrusted code only in a disposable sandbox. Require all criteria, timely completion and no unauthorized edits for success. Record failed runs too. Metrics are reviewer observations, never inferred from process exit or transcript compression.
4. Place a JSON object next to each workspace, e.g. `Native-repair.metrics.json`. Copy `agent`, `arm`, `task`, `source` and `suite` from the printed plan. Include these additional fields.

| Field | Definition |
| --- | --- |
| model, provider | Sanitized identifiers, with any escalation path in private evidence |
| inputTokens, outputTokens, cacheReadTokens, cacheWriteTokens | Uncached input, output, cache reads and writes, normalized into distinct counters using provider usage |
| costUsd, costKind | Total invoiced cost (Actual) or documented rate-card estimate (Estimated), including cache and retry charges |
| seconds, retries, escalations | Total wall time and counts within the fixed budget |
| testsPassed, testsTotal, success | Passed rubric items, total rubric items and boolean outcome |
| evidenceSha256 | Digest of the privately retained redacted request and rubric evidence |

5. Run `./benchmarks/Invoke-Ceb.ps1 Report D:/CEB/pair1 -Agent Codex -Policy Adaptive`. The report rejects incomplete pairs and mixed billing methods. It divides total cost including failures by successful tasks. Zero successes yields null. Unknown cost is missing evidence. Never substitute zero for an unknown subscription cost.
6. Manually inspect measurements before publishing only the sanitized fields above. Keep the fixed method, client versions, rate date, trial count, order and limitations with the results. Repeat several pairs to assess variability. The small Python fixture tests a narrow workload. Cache conditions, human grading and provider nondeterminism limit extrapolation. The script validates structure and identities, not the truth of attested usage or evidence hashes.

**Current data** — zero measured pairs. The synthetic Pester aggregation test has no economic interpretation.
