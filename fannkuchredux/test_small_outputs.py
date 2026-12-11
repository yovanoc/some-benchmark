import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent


class SmallOutputs(unittest.TestCase):
    def check_cases(self, command, cpus=1):
        for n, result in [(1, b"0\nPfannkuchen(1) = 0\n"),
                          (7, (ROOT / "expected.txt").read_bytes())]:
            with self.subTest(n=n, cpus=cpus):
                output = subprocess.check_output([*command, str(n)],
                                                 env={**os.environ, "BENCH_CPU": str(cpus),
                                                      "DOTNET_PROCESSOR_COUNT": str(cpus)})
                self.assertEqual(output, result)

    def test_python(self):
        self.check_cases([sys.executable, "-I", ROOT / "reference-python/fannkuchredux-python-4.py"])

    @unittest.skipUnless(shutil.which("go"), "Go toolchain unavailable")
    def test_go(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe = Path(tmp) / "fannkuch"
            subprocess.run(["go", "build", "-o", exe, ROOT / "reference-go/fannkuchredux-go-3.go"], check=True)
            self.check_cases([exe])

    @unittest.skipUnless(os.environ.get("FANNKUCH_CSHARP_DLL"), "set FANNKUCH_CSHARP_DLL to the built x86 SIMD reference")
    def test_csharp(self):
        for cpus in (1, 4):
            self.check_cases(["dotnet", os.environ["FANNKUCH_CSHARP_DLL"]], cpus)


if __name__ == "__main__":
    unittest.main()
