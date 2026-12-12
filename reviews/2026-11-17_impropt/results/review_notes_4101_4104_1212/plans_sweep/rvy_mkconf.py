"""rvy_mkconf.py - makes the four configs of the jobs rvy from firebird_tg_par.conf (the settings of tpchgap8):
off (as it is), te (TableExpressionJoinByCost), sj (SpecialJoinOrderByCost), all (both)."""
src = open("E:/fbdata/firebird_tg_par.conf", encoding="utf-8", errors="replace").read()
assert "SubQueryConversion = true" in src
assert "TableExpressionJoinByCost" not in src and "SpecialJoinOrderByCost" not in src
TE = "TableExpressionJoinByCost = true"
SJ = "SpecialJoinOrderByCost = true"
for name, lines in (("off", []), ("te", [TE]), ("sj", [SJ]), ("all", [TE, SJ])):
    text = src.rstrip("\r\n") + "\n" + "".join(l + "\n" for l in lines)
    open("E:/fbdata/firebird_rvy_%s.conf" % name, "w", encoding="utf-8", newline="").write(text)
print("rvy configs made")
