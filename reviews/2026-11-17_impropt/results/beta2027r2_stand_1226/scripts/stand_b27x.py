"""b27x.py - b27 with arms made from the name: o?/m? as before; x<letters of DUSI>[-<key><value>]...: the 5 old options,
the named new ones, and extra settings: w = LoopJoinWorstCaseWeight, p = OptimizerPageMissCost, b = JoinOrderDPBudget,
h = JoinOrderHashEdges (0/1), c = AggregateJoinCounting (0/1)."""
from b27 import *
import b27, re
NEW = dict(D="JoinOrderDP", U="UseIntegrityConstraints", S="IndexSkipScan", I="IndexOnlyScan")
KEY = dict(w="LoopJoinWorstCaseWeight", p="OptimizerPageMissCost", b="JoinOrderDPBudget", h="JoinOrderHashEdges", c="AggregateJoinCounting")
class Arms(dict):
    def __missing__(self, a):
        if a.startswith("r_"):      # the research engine (folder betaR) with all options, its settings come from FB_... variables
            self[a] = ("betaR", self["xDUSI"][1], 3457); return self[a]
        m = re.fullmatch(r"x([DUSI]*)((?:-[wpbhc]\d+)*)", a)
        if not m: raise KeyError(a)
        t = open(os.path.join(BASE, "beta_old.conf"), encoding="utf-8").read().replace("\r", "").rstrip("\n") + "\n"
        for k in m.group(1): t += NEW[k] + " = true\n"
        for x in m.group(2).split("-")[1:]: t += "%s = %s\n" % (KEY[x[0]], x[1:] if x[0] in "wpb" else ("true" if x[1:] == "1" else "false"))
        open(os.path.join(BASE, "arm_%s.conf" % a), "w").write(t)
        self[a] = ("beta", "arm_%s.conf" % a, 3457); return self[a]
b27.ARMS = Arms(b27.ARMS)
for k in "DUSI":
    for p in "om": b27.ARMS[p + k] = ("beta", "beta_%s%s.conf" % (p, k), 3457)
