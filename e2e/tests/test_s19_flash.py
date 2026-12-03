"""§19 flash visibility (#161): where a flash shows under On, Off (outside Tideo) and Off
(everywhere), and whether Live Debug's overlay status follows Android's setting.

The trigger is s13_44a's: at Log level 8 with Automation control off, ControlReceiver drops any
verb with a flash (DB-035). Inside Tideo a flash is the pill, or the overlay while the owner has
its service on (AabFlash.show: overlay first). Each absence is paired in its test with a control
under On using the same trigger, as s13_42 pairs quiet and control, so a broken trigger fails.
"""

import pytest

from tideo_e2e.tideo import DEBUG, FLASH

from .steps import automation

ON, INSIDE, OFF = "EVERYWHERE", "INSIDE_TIDEO", "OFF"
FLASH_TEXT = "Control command ignored"  # strings.xml flash_control_gate_off
WINDOW_S = 3  # longer than the 2.5 s flash
TOAST_PARTIAL = ("the overlay is unbound and no toast record names Tideo: the plain-toast oracle "
                 "(state.toast_in_dump) matches the owner's phone but not this one (DE-064)")


def _ready(run) -> bool:
    """Log level 8, set by the owner; Automation control off, journaled. Returns whether the
    overlay service is bound: Live Debug's Flashes card reads Enabled."""
    if run.pref(DEBUG) != "8":
        pytest.skip("set Live Debug → Log level to 8 — Context Automation by hand first: its "
                    "menu is a pop-up window the UI boundary cannot tap")
    automation(run, False)
    run.open("live_debug")
    return run.metric("global_flash_status") == "Enabled"


def _visibility(run, value: str) -> None:
    run.open("live_debug")
    if run.pref(FLASH) != value:
        run.expect_pref(FLASH, value)
        run.tap({ON: "flash_visibility_everywhere", INSIDE: "flash_visibility_inside",
                 OFF: "flash_visibility_off"}[value])
        run.wait_for(lambda: run.pref(FLASH) == value, 5, f"flash visibility {value} stored")


def _inside_seen(run) -> bool:
    return FLASH_TEXT in (run.read_if_shown("aab_flash") or "") or run.overlay_shown()


def _outside_seen(run) -> bool:
    return run.overlay_shown() or run.toast_shown()


def _inside(run, shown: bool, what: str) -> None:
    """Live Debug in front, one dropped verb: a flash within the window, or none throughout."""
    run.open("live_debug")
    run.broadcast("REAPPLY", observe=False)
    if shown:
        run.wait_for(lambda: _inside_seen(run), WINDOW_S, f"a flash inside Tideo under {what}")
    else:  # nor a toast, which a broken gate would fall through to
        assert run.stays(lambda: not (_inside_seen(run) or run.toast_shown()), WINDOW_S), \
            f"a flash inside Tideo under {what}"


def _outside(run) -> bool:
    """Home, one dropped verb: whether a flash showed over the launcher within the window."""
    run.home()
    run.broadcast("REAPPLY", observe=False)
    return not run.stays(lambda: not _outside_seen(run), WINDOW_S)


def _outside_control(run, bound: bool) -> bool:
    """Under On a flash shows over the launcher: the overlay when bound, else a toast. False
    only when that toast cannot be read here (partial); a missing overlay fails."""
    _visibility(run, ON)
    seen = _outside(run)
    assert seen or not bound, "no overlay over the launcher under On, with the service bound"
    return seen


@pytest.mark.scenario("s19_62")
def test_s19_62_on_shows_inside_and_over_other_apps(run):
    bound = _ready(run)
    _visibility(run, ON)
    _inside(run, True, "On")
    if not _outside_control(run, bound):
        pytest.skip(TOAST_PARTIAL)


@pytest.mark.scenario("s19_63")
def test_s19_63_off_outside_tideo_keeps_the_inside_flash(run):
    bound = _ready(run)
    observable = _outside_control(run, bound)
    _visibility(run, INSIDE)
    _inside(run, True, "Off (outside Tideo)")
    if not observable:
        pytest.skip(TOAST_PARTIAL)
    assert not _outside(run), "a flash over the launcher"


@pytest.mark.scenario("s19_64")
def test_s19_64_off_everywhere_is_silent(run):
    bound = _ready(run)
    _visibility(run, ON)
    _inside(run, True, "On")
    observable = _outside_control(run, bound)
    _visibility(run, OFF)
    assert run.shown("flash_visibility_debug_muted"), "Log level 8 under Off, without the note"
    _inside(run, False, "Off (everywhere)")
    if not observable:
        pytest.skip(TOAST_PARTIAL)
    assert not _outside(run), "a flash over the launcher"


@pytest.mark.scenario("s19_65")
def test_s19_65_overlay_status_follows_the_setting(run):
    # The owner switches the service; the suite runs once with it off and once with it on.
    run.open("live_debug")
    listed = run.a11y_form() != "absent"
    status = run.metric("global_flash_status")
    if not listed:
        assert status == "Off", f"Flashes card reads {status!r} with the service not listed"
        return
    assert status in ("Enabled", "Listed but not running"), \
        f"Flashes card reads {status!r} with the service listed"
    if status != "Enabled":  # uiautomator2's UiAutomation unbinds accessibility services
        pytest.skip("the service is listed but unbound while the harness drives the UI; the "
                    "owner confirms Enabled by eye once the run ends (DE-064)")
