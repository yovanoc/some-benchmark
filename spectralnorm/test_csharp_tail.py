#!/usr/bin/env python3
"""Check the built C# SSE reference against independent scalar results."""
import os
import subprocess
import sys

for n, expected in ((1, b"1.000000000\n"), (2, b"1.183350177\n"),
                    (5, b"1.261217616\n"), (7, b"1.268413432\n")):
    result = subprocess.run(["dotnet", sys.argv[1], str(n)], capture_output=True,
                            check=True, timeout=30, env={**os.environ, "LC_ALL": "C"})
    assert result.stdout == expected and not result.stderr, result
