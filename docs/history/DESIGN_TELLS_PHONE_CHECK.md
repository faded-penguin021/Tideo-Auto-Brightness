# Redesign: phone check

The redesign plan's Unit 10. Write results in `DESIGN_TELLS_PHONE_CHECK_RESULTS.md`; the step numbers match.

**Build:** Tideo 1.18.0-debug. Its accent colour is **blue where the release is teal**, on purpose. Judge layout, gold and
red here, and the teal later in the release (Owner queue).

**Pass** means that everything under "It passes when" is true. If a step half passes, call it a fail and say which part.

**Not a fail:** some English text in the Chinese app (still being translated), and, at the largest font only: cut top-bar
titles or sunrise times, the Menu's "Tideo" losing its last letter, chart axis titles over the numbers, and field labels
touching the control above.

**Before you start:** service on, elevated access granted, Android in dark theme at normal font size, app language English.

## A. Dark theme, English

| Step | Do | It passes when |
|---|---|---|
| A1 | Open the Dashboard. | The big brightness card has no coloured stripe on its left. Labels such as "Perceived brightness" and "Ambient light" are in normal case, not capitals. There is no "Quick actions" heading. |
| A2 | Look at the status at the top of that card, then switch the service off and on. | It is a small coloured dot and a grey word, without a capsule around it. The word changes to Off and back to Active. Switch the service on again before you go on. |
| A3 | Open the Menu. | Nothing is written under "Tideo", and "Profiles & Contexts" has no heading of its own above the card. |
| A4 | Open Curve & Brightness. | There is a gap between the top bar and the first row. Chart labels do not overlap. |
| A5 | Open Circadian. | "Now" does not cover "Sunrise", "Noon" or another label. Each settings group has its title first, then a small line "Affects the … graph". |
| A6 | Open Reactivity, then Super Dimming. | Same group layout as A5, and all fields line up at the left. On Super Dimming, "PWM (flicker) handling" still has a line that sets it apart. |
| A7 | Open Misc. Set Min wait higher than Max wait, and leave without applying. | The sliders have no row of dots. The red error box is easy to read. Leaving asks "Discard changes?". |
| A8 | Open Live Debug. | The title is at the left. The radio buttons are easy to hit without touching the one next to them. Panic Sensitivity still has its dots. |
| A9 | Open Privileged Display and flip one switch. Press back, then Keep editing, then Discard. | Apply and Discard sit at the bottom without scrolling. Back asks first. Discard puts the switch back. The chosen colour-correction chip stands out from the others. |
| A10 | Profiles & Contexts → Contexts → Add rule. Turn on Time & day and Battery; choose two days, Sunrise as From, "Only while plugged in" and From 20 %. Save it. | Each trigger has its own card. Chosen days are clearly filled. The plugged-in switch is at the right of its text. The rule's card says "Sunrise" and shows both "plugged in" and "Battery 20-100%". |
| A11 | Delete that rule. | It asks first, and the dialog's text and buttons are easy to read. |
| A12 | Profiles & Contexts → Load. Tap "Restore factory profiles", then Cancel. Tap "Reset settings to defaults", then Cancel. | Both ask first. Cancel changes nothing and returns to the list. |
| A13 | Open Hand-off Behavior, User Guide, About, its Open-source licenses, and Menu → Recheck Permissions. | Nothing touches the top bar, overlaps or is cut off. On the setup screen all buttons fit. |

## B. Light theme, English

Switch Android to light theme.

| Step | Do | It passes when |
|---|---|---|
| B1 | Open the Dashboard and the Menu. | Values that are gold in dark theme are bronze here, and easy to read. |
| B2 | Open Curve & Brightness, Circadian, Reactivity, Super Dimming and Misc. | The unused part of each slider is grey, not gold. Nothing overlaps. |
| B3 | Open Live Debug and Privileged Display. | The coloured titles and values are easy to read. Chosen chips stand out. |
| B4 | Open Contexts → Add rule, then Menu → Recheck Permissions. | No card, dialog or menu looks purple. |

## C. Chinese

Dark theme again. Misc → App language. You don't need to read it: look for overlaps, cuts and leftover English.

| Step | Do | It passes when |
|---|---|---|
| C1 | 简体中文: open the Dashboard, Menu, Curve, Circadian, Reactivity, Super Dimming and Live Debug. | Nothing overlaps or is cut off. |
| C2 | 简体中文: Contexts → Add rule, Time & day. | Day names and the sunrise button are Chinese. No "SUNRISE" in capitals. |
| C3 | 繁體中文: the same seven screens. | As C1. |
| C4 | 繁體中文: the same rule editor. | As C2. |

## D. Largest font, TalkBack, sideways

Back to English.

| Step | Do | It passes when |
|---|---|---|
| D1 | Set Android's largest font size. Open the seven screens of C1. | The Dashboard's status word is fully visible. Nothing overlaps or is cut off beyond the list at the top. |
| D2 | Set the font back to normal. Switch on TalkBack and swipe through the Dashboard. | It reads each label as written, together with its value. It says the status. Nothing is read as "unlabelled". |
| D3 | Switch TalkBack off. Open Circadian and turn the phone sideways. | The chart fits. Buttons and sliders are centred and do not run the full width. |

## E. Home-screen widget

| Step | Do | It passes when |
|---|---|---|
| E1 | Make it as small as it goes. | The number, the status and the on/off button are whole. |
| E2 | Two rows high, full width. | The on/off button and Reset are both there, and whole. |
| E3 | Three rows high, full width. | Also lux, profile, context and the name, nothing cut. |
| E4 | Switch between dark and light theme. | The card follows the theme and everything stays easy to read. |
| E5 | Tap the on/off button twice. Then move Android's brightness slider, wait for "Paused", and tap Reset. | The status follows each tap. Reset brings back "Active" and the automatic brightness. |

## Afterwards

Put the theme, font size, language and TalkBack back. Send the results file, or paste it in the chat.
