# Review of the notes 4.95-4.99 (2026-12-06)

- `108_before_2263654598.txt` - the test `108_review_distinct_method_cost.sql` on the build of the head `2263654598`.
- `108_after_fixes.txt` - the same test on the build with the fixes of the note 4.100.

- `tpch_ab/` - the job `rv9` on the stand: TPC-H SF1 on three builds in one job (`00060306b1` before the reviewed
  commits, `2263654598` the tip, `b9eb60f053` the fixes), three rounds. `rv9_table.txt` is the comparison
  (seconds, the median of the round medians), `rv9_cmp.py` makes it from `csv/`, `rv9.cmd` is the job,
  `q05_explain_tip_fixed.txt` is the only plan that changed.

- `plans_sweep/` - the jobs `rv9d1` and `rv9d2` on the stand: the plans of DSB (465 queries), JCC-H (44) and the
  IMDb suites (304) on the same three builds, prepare only. `rv9d_table.txt` is the comparison made by
  `rv9d_cmp.py` from the `*.csv.gz` files: only the query 5 of JCC-H changes.

The report: `../../REVIEW-commits-2026-12-06.md`.
