"""x1.py - an experiment, not for a commit: the grouped pass of a sub-query may store up to 1 GB of results
(16 MB in the code). It shows whether the limit of 16 MB is what stops TPC-H Q17 and Q20."""
from patchlib import patch

patch('src/dsql/ExprNodes.h', [
("""	static const FB_SIZE_T MAX_BYTES = 16 * 1024 * 1024;
""", """	static const FB_SIZE_T MAX_BYTES = 16 * 1024 * 1024;
	static const FB_SIZE_T MAX_GROUPED_BYTES = 1024 * 1024 * 1024;
"""),
])

patch('src/dsql/ExprNodes.cpp', [
("""	if (bytes + size > MAX_BYTES)
		return false;
""", """	if (bytes + size > MAX_GROUPED_BYTES)
		return false;
"""),
])
