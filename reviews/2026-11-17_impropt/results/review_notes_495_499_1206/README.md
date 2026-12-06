# Review of the notes 4.95-4.99 (2026-12-06)

- `108_before_2263654598.txt` - the test `108_review_distinct_method_cost.sql` on the build of the head `2263654598`.
- `108_after_fixes.txt` - the same test on the build with the fixes of the note 4.100.

- `tpch_ab/` - the job `rv9` on the stand: TPC-H SF1 on three builds in one job (`00060306b1` before the reviewed
  commits, `2263654598` the tip, `b9eb60f053` the fixes), three rounds. `rv9_table.txt` is the comparison
  (seconds, the median of the round medians), `rv9_cmp.py` makes it from `csv/`, `rv9.cmd` is the job,
  `q05_explain_tip_fixed.txt` is the only plan that changed.

The report: `../../REVIEW-commits-2026-12-06.md`.
