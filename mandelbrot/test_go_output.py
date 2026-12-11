"""Check a release Go benchmark executable passed as the first argument."""

import hashlib
import os
import subprocess
import sys
from pathlib import Path

program = str(Path(sys.argv[1]).resolve())
env = {**os.environ, "BENCH_CPU": "1", "GOMAXPROCS": "1"}
canonical = subprocess.check_output([program, "200"], env=env)
assert canonical == Path(__file__).with_name("expected.bin").read_bytes()
large = subprocess.check_output([program, "4000"], env=env)
# Independent scalar binary64 PBM at the published size, with contraction off.
assert hashlib.sha256(large).hexdigest() == (
    "d7c903ec07c9bbbb7747b58cd1f174d7ba88b61ad172fb306288bd0fe9140a07"
)
