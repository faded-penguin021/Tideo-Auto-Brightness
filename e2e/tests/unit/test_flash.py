"""§19 flash visibility (#161): the overlay and toast parsers, the flash store's gates and its
UI restorer. The toast shape matched the owner's phone (DE-064); the overlay's is still AOSP's."""

from __future__ import annotations

from types import SimpleNamespace

import pytest

from tideo_e2e import harness, state, tideo
from tideo_e2e.device import DEBUG_PKG, admit_shell
from tideo_e2e.harness import Run, UndeclaredEffect
from tideo_e2e.recovery import RecoveryError
from tideo_e2e.scenarios import Scenario
from tideo_e2e.tideo import FLASH, FLASH_OPTIONS, scenario_ui
from tideo_e2e.ui import UiDenied

from .test_state import prefs_blob

OTHER = "com.other.app"


def _window(n: int, title: str, package: str, ty: str, exiting: bool = False) -> str:
    return (f"  Window #{n} Window{{{n:x}a u0 {title}{' EXITING' if exiting else ''}}}:\n"
            f"    mDisplayId=0 rootTaskId=1 mSession=Session{{1 2:u0a3}}\n"
            f"    mOwnerUid=10345 showForAllUsers=false package={package} appop=NONE\n"
            f"    mAttrs={{(0,0)(wrapxwrap) gr=BOTTOM CENTER_HORIZONTAL ty={ty} "
            f"fmt=TRANSLUCENT\n")


HEADER = "WINDOW MANAGER WINDOWS (dumpsys window windows)\n"


def test_overlay_is_the_packages_own_accessibility_overlay():
    dump = HEADER + _window(1, f"{DEBUG_PKG}/.Main", DEBUG_PKG, "BASE_APPLICATION") \
        + _window(2, DEBUG_PKG, DEBUG_PKG, "ACCESSIBILITY_OVERLAY")
    assert state.overlay_in_dump(dump, DEBUG_PKG)


@pytest.mark.parametrize("windows", [
    [(1, f"{DEBUG_PKG}/.Main", DEBUG_PKG, "BASE_APPLICATION", False)],    # the activity only
    [(1, OTHER, OTHER, "ACCESSIBILITY_OVERLAY", False)],                   # another app's
    [(1, DEBUG_PKG, DEBUG_PKG, "ACCESSIBILITY_OVERLAY", True)],            # removed, animating
    [(1, DEBUG_PKG, f"{DEBUG_PKG}.extra", "ACCESSIBILITY_OVERLAY", False)],  # a longer name
])
def test_overlay_absent(windows):
    assert not state.overlay_in_dump(HEADER + "".join(_window(*w) for w in windows), DEBUG_PKG)


def test_overlay_block_ends_at_the_next_section():
    # The last window's block must not borrow a later section's fields.
    dump = (HEADER + _window(1, OTHER, OTHER, "ACCESSIBILITY_OVERLAY")
            .replace(f"package={OTHER}", "package=x") + "  mFocusedApp=x\n"
            f"  package={DEBUG_PKG}\n")
    assert not state.overlay_in_dump(dump, DEBUG_PKG)


def _toasts(*pkgs: str) -> str:
    rows = "".join(f"    TextToastRecord{{{i:x}f 4{i}:{p}/u0a345 isSystemToast=false "
                   f"token=t text=x duration=0}}\n" for i, p in enumerate(pkgs))
    return f"Current Notification Manager state:\n  Toast Queue:\n{rows}  mZenMode=0\n"


def test_toast_is_a_queued_record_of_the_package():
    assert state.toast_in_dump(_toasts(OTHER, DEBUG_PKG), DEBUG_PKG)
    assert not state.toast_in_dump(_toasts(OTHER), DEBUG_PKG)
    assert not state.toast_in_dump("  mZenMode=0\n", DEBUG_PKG)
    # A record outside the queue's section is not a queued toast.
    later = _toasts(OTHER) + f"  TextToastRecord{{1 2:{DEBUG_PKG}/u0a1}}\n"
    assert not state.toast_in_dump(later, DEBUG_PKG)


def test_flash_store_reads_through_the_preference_parser():
    assert state.PREF_STORES["flash_prefs"] == "files/datastore/flash_prefs.preferences_pb"
    assert admit_shell(f"run-as {DEBUG_PKG} cat {state.FLASH_STORE}").name == "private_cat"
    assert state.preferences(prefs_blob(flash_visibility="INSIDE_TIDEO")) == {
        "flash_visibility": "INSIDE_TIDEO"}
    assert state.PREF_DEFAULTS[FLASH] == "EVERYWHERE"


# ── gates: refused before anything is sent ──


class Refuser:
    def __getattr__(self, name):
        raise AssertionError(f"reached {name} before the refusal")


def _run(*effects) -> Run:
    return Run(Scenario("sx", "auto", tuple(effects)), Refuser(), Refuser(), Refuser(),
               Refuser(), harness.Profile(4095), sleep=lambda _s: None)


def test_home_needs_ui_nav():
    with pytest.raises(UndeclaredEffect):
        _run("broadcast").home()


def test_flash_preference_needs_flash_prefs():
    with pytest.raises(UndeclaredEffect):
        _run("prefs_ui", "privileged_apply").expect_pref(FLASH, "OFF")
    with pytest.raises(UndeclaredEffect):  # and the flag gives no other preference
        _run("flash_prefs").expect_pref("aab_settings/detectOverrides", "true")


@pytest.mark.parametrize("row", FLASH_OPTIONS.values())
def test_flash_rows_need_the_preference_journaled(row):
    r = _run("flash_prefs")
    r.journal = SimpleNamespace(pending=lambda kind=None: [])
    with pytest.raises(UndeclaredEffect, match="unjournaled"):
        r.tap(row)


def test_flash_rows_are_only_in_a_flash_prefs_allowlist():
    for row in FLASH_OPTIONS.values():
        with pytest.raises(UiDenied):
            scenario_ui(("prefs_ui", "ui_nav"))[row]  # noqa: B018
        scenario_ui(("flash_prefs",))[row]  # noqa: B018
        tideo.PORT_UI[row]  # noqa: B018 - recovery's restorer taps it


# ── the restorer ──


def test_restorer_taps_the_stored_values_row():
    taps, screens = [], []
    port = SimpleNamespace(open_screen=screens.append, sleep=lambda _s: None,
                           ui=SimpleNamespace(click=taps.append))
    tideo.PREF_RESTORERS[FLASH](port, "INSIDE_TIDEO")
    assert (screens, taps) == (["live_debug"], ["flash_visibility_inside"])


def test_restorer_refuses_an_unknown_value_before_the_ui():
    with pytest.raises(RecoveryError):
        tideo.PREF_RESTORERS[FLASH](Refuser(), "SOMETIMES")


# ── Neon review of Unit 3: shape variants a presence reader must not miss ──


@pytest.mark.parametrize("dump", [
    _window(1, DEBUG_PKG, DEBUG_PKG, "TYPE_ACCESSIBILITY_OVERLAY"),
    _window(1, DEBUG_PKG, DEBUG_PKG, "2032"),
    _window(1, DEBUG_PKG, f"{DEBUG_PKG},", "ACCESSIBILITY_OVERLAY"),
    _window(1, DEBUG_PKG, DEBUG_PKG, "ACCESSIBILITY_OVERLAY").replace("\n", "\r\n"),
    # Headings at column 0 and the body at two spaces.
    "".join(line[2:] + "\n" for line in
            _window(1, DEBUG_PKG, DEBUG_PKG, "ACCESSIBILITY_OVERLAY").splitlines()),
])
def test_overlay_variants_are_seen(dump):
    assert state.overlay_in_dump(HEADER + dump, DEBUG_PKG)


@pytest.mark.parametrize("dump", [
    f"  Toast Queue:\n    OplusToastRecord{{1f 40:{DEBUG_PKG}/u0a345 x}}\n",
    f"  Toast Queue:\n    TextToastRecord{{0x1F 40:{DEBUG_PKG}/u0a345 x}}\n",
    f"  Toast Queue: 1\n    TextToastRecord{{1f 40:{DEBUG_PKG}/u0a345 x}}\n",
    f"Toast Queue:\n  TextToastRecord{{1f 40:{DEBUG_PKG}/u0a345 x}}\nmZenMode=0\n",
    f"  Toast Queue:\r\n    TextToastRecord{{1f 40:{DEBUG_PKG}/u0a345 x}}\r\n",
])
def test_toast_variants_are_seen(dump):
    assert state.toast_in_dump(dump, DEBUG_PKG)


def test_flash_footprint_journals_what_a_service_restart_writes():
    from tideo_e2e.effects import EVERY_TIDEO_KEY, footprint
    assert footprint(["flash_prefs"]).settings == EVERY_TIDEO_KEY


def test_preflight_digests_the_flash_store():
    from tideo_e2e import preflight
    assert state.FLASH_STORE in preflight._PRIVATE_DIGESTS


def test_static_check_gates_the_flash_preference_on_flash_prefs():
    import ast

    from .test_harness import _needs
    fn = ast.parse("def t(run):\n    run.expect_pref(FLASH, 'OFF')\n"
                   "    run.expect_pref('aab_settings/detectOverrides', 'true')\n").body[0]
    assert _needs(fn, {}) == [{"flash_prefs"}, {"prefs_ui", "privileged_apply"}]
