"""§23 Privileged fast paths. Step 79 only reads: each Tools open reads force dark through the
Shizuku helper, and Live Debug's helper card counts it (DF-012)."""

import pytest

STARTS = "debug_shizuku_helper_starts"
CALLS = "debug_shizuku_helper_calls"
TIMES = "debug_shizuku_helper_times"
OPENS = 3
# Tools shows its force-dark status once the read has ended; beyond the 4 s bind timeout.
PROBE_WAIT_S = 10


def _counts(run, tag: str) -> list[int]:
    return [int(part) for part in run.metric(tag).split(" / ")]


@pytest.mark.scenario("s23_79")
def test_s23_79_helper_card_counts_tools_force_dark_reads(run):
    run.open("live_debug")
    binds, starts = _counts(run, STARTS)
    answered, failed, timed_out = _counts(run, CALLS)
    for _ in range(OPENS):
        run.open("tools")
        run.wait_for(lambda: run.shown("force_dark_status"), PROBE_WAIT_S, "the force-dark read")
    run.open("live_debug")
    binds2, starts2 = _counts(run, STARTS)
    answered2, failed2, timed_out2 = _counts(run, CALLS)
    times = run.metric(TIMES)
    print(f"s23_79: binds/starts {binds}/{starts} -> {binds2}/{starts2}; "
          f"answered/failed/timed out {answered}/{failed}/{timed_out} -> "
          f"{answered2}/{failed2}/{timed_out2}; call time {times}")
    if (binds2, answered2, failed2, timed_out2) == (binds, answered, failed, timed_out):
        pytest.skip("no Shizuku call was made: start Shizuku and authorise Tideo (Debug) in it")
    assert (failed2, timed_out2) == (failed, timed_out), "a force-dark read failed or timed out"
    # The service may call the helper too while this runs, so the reads are a lower bound.
    assert answered2 - answered >= OPENS
    assert binds2 - binds <= 1 and starts2 - starts <= 1, "DE-001: the helper should stay resident"
    assert times.endswith(" ms"), f"no call time after answered calls: {times!r}"
