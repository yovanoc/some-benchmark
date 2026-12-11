import hashlib
import os
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).parent
PROGRAM = ROOT / "reference-python" / "mandelbrot-python-7.py"


class PythonOutput(unittest.TestCase):
    def image(self, n):
        return subprocess.check_output([sys.executable, "-I", str(PROGRAM), str(n)],
                                       env={**os.environ, "BENCH_CPU": "1"})

    def test_canonical_pbm(self):
        self.assertEqual(self.image(200), (ROOT / "expected.bin").read_bytes())

    def test_partial_byte(self):
        # Full PBM from an independent scalar calculation, including row padding.
        self.assertEqual(hashlib.sha256(self.image(201)).hexdigest(),
                         "83ba2a02ade6adadd2a0cb68896e90d3b0932fdc50f046062085ea871aa4f538")


if __name__ == "__main__":
    unittest.main()
