# Per-call deadline for the tests that run the gate or the session bundle as a subprocess
#
# The deadline only stops a hung call from stalling the suite. It isn't the latency check:
# `preflight prove --budget` measures latency on its own. A fixed 10 or 15 seconds failed
# on a loaded host where each gate call starts several Python processes, so the base is
# generous and grows with the load average per CPU. An environment override, in seconds,
# is named in tests/README.md
import os


def gate_deadline(base=120.0):
    override = os.environ.get("PREFLIGHT_TEST_TIMEOUT")
    if override:
        return float(override)
    try:
        per_cpu = os.getloadavg()[0] / (os.cpu_count() or 1)
    except OSError:
        per_cpu = 0.0
    return base * max(1.0, per_cpu)
