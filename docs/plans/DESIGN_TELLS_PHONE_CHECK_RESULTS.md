# Redesign phone check: results

Steps: `DESIGN_TELLS_PHONE_CHECK.md`. Write **P** (pass), **F** (fail) or **S** (skipped). A pass needs no comment.

- **Date:** 2026-12-31
- **Phone and Android version:** OnePlus 13 / Android 17
- **Tideo version:** 1.18.0-debug

| Step | What | Result | Comment |
|---|---|---|---|
| A1 | Dashboard card and labels | P | |
| A2 | Status: dot and word | P | |
| A3 | Menu | P | |
| A4 | Curve & Brightness | P | |
| A5 | Circadian | P | |
| A6 | Reactivity, Super Dimming | P | |
| A7 | Misc and the red error box | F | The red text is not easy enough to read. |
| A8 | Live Debug | P | |
| A9 | Privileged Display: Apply, Discard | P | |
| A10 | Rule editor and rule card | P | |
| A11 | Delete-rule dialog | P | |
| A12 | Both resets ask first | P | |
| A13 | Hand-off, Guide, About, licenses, setup | P | |
| B1 | Light: Dashboard, Menu | P | |
| B2 | Light: sliders | P | |
| B3 | Light: Live Debug, Privileged Display | P | |
| B4 | Light: no purple | F? | Add rule looks kind of blue-ish compared to the other screens, not sure if that constitutes as purple ish |
| C1 | 简体中文: seven screens | S | |
| C2 | 简体中文: rule editor | S | |
| C3 | 繁體中文: seven screens | S | |
| C4 | 繁體中文: rule editor | S | |
| D1 | Largest font | P | Probably harmless, but good to know that despite multiple other entries wrapping lines, these are the most noteworthy: circadian screen, date: 2026-12-31 (live) goes to two lines. Superdimming, PWM label goes to 3 lines. |
| D2 | TalkBack on the Dashboard | S | |
| D3 | Chart sideways | P | |
| E1 | Widget: smallest | P | |
| E2 | Widget: two rows, full width | P | |
| E3 | Widget: three rows, full width | P | |
| E4 | Widget: both themes | P | |
| E5 | Widget: buttons | F | Reset doesn't do anything, this is an existing bug (also present in v1.17.0), worth fixing |

**Anything else you noticed:** the night and day taper graph lines are almost the same color in the dark theme.

**Verdict:** ready to merge / fix first: fix first.

## Recheck of the fixes (DF-057, DF-058), 2026-12-31

Same phone, debug build of `claude/finer-brightness-steps`.

| Step | What | Result | Comment |
|---|---|---|---|
| A7 | Misc and the red error box | P | |
| B4 | Light: no purple | P | |
| E5 | Widget: buttons | P | |
| – | Circadian's taper graph, dark theme | P | |

**Anything else you noticed:** in light theme the icon in the Menu is still the old gold instead of bronze.
