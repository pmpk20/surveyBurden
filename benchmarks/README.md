# Performance work towards 0.4.0

Baseline: pushed 0.3.1, commit `995b04fbf1a4385dfa8dbdbcc304c5554471a23f`.
Candidate: `perf/v040-speed`. Measurements: 8 December 2026, Windows, R 4.5.0.

The candidate removes repeated work without reducing the state limit, changing
sampling, adding approximations or changing scoring. Caches are local to a call.

## Changes

* Route memoisation ignores stored fields after their last possible use in the
  remaining flow, including uses nested in groups and randomisers.
* Joint-state enumeration evaluates a condition once per distinct assignment of
  the gates it actually reads, then gathers its truth values across the grid.
  Hidden triggers still settle to unanswered before dependants are evaluated.
* Display-logic Boolean expressions are prepared once when parsed. Literal
  evaluators and AND-before-OR precedence are retained.
* Equivalent routes reuse their conditional distributions and diagnostics,
  preserving each route's unconditional base burden. Function-valued loop
  weights bypass this cache.
* Live block metadata is assembled into one tibble, rather than one per block.

## Measured full-report results

Three alternating baseline/candidate measurements per version. QSF reading,
package loading and R startup are outside the timed calls. Wall times vary
with machine load; CPU time gives a second check on the direction and size.

| Workload | Baseline median elapsed | Candidate median elapsed | Speedup | Baseline / candidate median CPU |
|---|---:|---:|---:|---:|
| Private complex instrument, default state limit | 16.50 s | 7.95 s | 2.1x | 8.08 / 5.30 s |
| Swiss Mobility Panel W4, default state limit | 3.70 s | 1.89 s | 2.0x | 2.61 / 1.39 s |
| Swiss Mobility Panel W4, 100,000 state limit and JSS choice-task declaration | 65.20 s | 3.06 s | 21.3x | 43.53 / 1.92 s |

The separately warmed five-round synthetic routing benchmark gave medians of
16.84 s versus 0.25 s (67.4x); CPU medians were 7.95 s versus 0.16 s (49.7x).
This is a deliberately routing-heavy case, not a typical-survey estimate.

Every timed high-limit result was checked against the baseline report with
`all.equal(..., tolerance = 0)`. Default-limit report comparisons also passed
for the private instruments and the four bundled examples. The full source
test suite, including all 16 private-paper assertions, passed. Private data,
raw report objects and local timing logs remain outside the repository.

The built package passed `R CMD check --no-manual --run-donttest`: zero
errors, warnings or notes, including vignette rebuilds. Its installed test
suite passed 1,468 assertions with no failures, warnings or skips; the
separate source run also passed all 16 private-paper assertions. Every R
source file in the checked archive matched this candidate byte for byte.

These results establish a greater-than-tenfold improvement for a demanding
full-report workload. Gains depend on the survey and calculation; ordinary
reports, sampled traversals and respondent reconstruction need separate
measurements. There is no package-wide tenfold claim.

A small follow-up on SMP (two calls per version, response CSV preloaded)
found little change in respondent reconstruction: median CPU 7.61 s versus
7.52 s. The sampled traversal check (1,000 draws per route) had median CPU
5.33 s versus 3.98 s, but wall times were too variable to establish a gain
(7.54 s versus 12.69 s). Do not infer a traversal elapsed-time improvement
from this run. All these outputs also matched the baseline at zero tolerance.

## Reproduce

From this worktree, run `Rscript --vanilla benchmarks/speed.R`. This compares
the pinned baseline with the candidate in the same R process, warms both,
alternates their order over five rounds and checks report equivalence after
every call. The default input is a synthetic instrument with twelve independent
metadata-only branches followed by the bundled linear survey. It deliberately
exercises the routing bottleneck and is not representative of every survey.

To use a local QSF, set `SURVEYBURDEN_BENCH_QSF` to its path. Optionally set
`SURVEYBURDEN_BENCH_STATES` (default 10000). Measurements are written to the
git-ignored `misc/performance/reproducible-benchmark.csv`. The harness does not
write survey text or responses. It requires the source checkout, git and
pkgload, and is excluded from the package archive.

## Next steps

Profile each remaining workload separately. For ordinary reports, further
reuse of parsing, reachability and diagnostics is the next candidate. For
large distributions, measure convolution and allocation after the caches have
removed repeated calls. For sampled traversals and respondent reconstruction,
measure state-key construction, per-question predicates and output assembly
before selecting a second implementation. Retain the same output comparisons
and paper assertions for every change.
