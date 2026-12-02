#!/usr/bin/env bash
# Repo-local ladder guard — the output-redaction hook stays declared in both adapters (DE-068).
#
# Both adapters declare a PostToolUse hook that runs scripts/redact-tool-output.sh on every tool
# result. The hook fails open by design, so a tree whose hook was deleted, narrowed to a few tools
# or pointed elsewhere behaves exactly like a tree whose output held no credential: no ladder run
# and no self-test can tell them apart. This reads each adapter with a real parser (json, tomllib)
# and fails unless the script is named by exactly one hook entry, under PostToolUse, in a group
# holding only the all-tools matcher and its hooks, and that entry equals the one below key for key
# (so `async`, `once`, `if` or a changed timeout fails too); a deliberate change edits this file.
#
# Fail-closed, never WARN: it pins the shipped wiring exactly. Some states it rejects would still
# filter output (an equivalent matcher spelling, a comment added to the command), but telling those
# apart needs the host's rules for every key, and a pinned file costs only an edit here.
#
# What it does NOT catch:
#   * whether the host loads the file or fires the hook — Codex was not observed to load
#     .codex/config.toml at all (docs/HARNESS_LOCAL.md), and only a real tool call shows firing;
#   * settings outside the tree: ~/.claude, .claude/settings.local.json and managed policy can
#     disable hooks, and ~/.codex/config.toml can too;
#   * other keys in the same files that could switch hooks off or starve them: a Codex
#     `[features]` flag, or a Claude `env` that hides python3 from the hook;
#   * a missing python3 at hook time, which the hook survives silently (the banner reports it);
#   * what the script does — `redact-tool-output.sh --self-test` in the ladder covers that.
set -uo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 1

if ! command -v python3 >/dev/null 2>&1; then
	printf 'python3 is not on PATH, so the adapter files cannot be parsed — this guard checked nothing\n' >&2
	exit 1
fi

out=$(
	python3 -B - <<'PY' 2>&1
import json
import sys

try:
    import tomllib
except ImportError:
    print("python3 lacks tomllib (needs 3.11+), so .codex/config.toml cannot be read — this guard checked nothing")
    sys.exit(1)

SCRIPT = "scripts/redact-tool-output.sh"
ADAPTERS = [
    # path, loader, all-tools matcher, the exact hook entry
    (".claude/settings.json", json.loads, "*", {
        "type": "command",
        "shell": "bash",
        "command": 'bash "${CLAUDE_PROJECT_DIR}"/scripts/redact-tool-output.sh',
    }),
    (".codex/config.toml", tomllib.loads, ".*", {
        "type": "command",
        "command": 'root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0; '
                   'exec bash "$root/scripts/redact-tool-output.sh"',
        "timeout": 40,
        "statusMessage": "Redacting tool output",
    }),
]
fails = []


def as_list(value):
    return value if isinstance(value, list) else []


def entries(hooks):
    """Yield (event, group, entry) for every hook entry naming the script."""
    if not isinstance(hooks, dict):
        return
    for event, groups in hooks.items():
        for group in as_list(groups):
            if not isinstance(group, dict):
                continue
            for entry in as_list(group.get("hooks")):
                if isinstance(entry, dict) and SCRIPT in str(entry.get("command", "")):
                    yield event, group, entry


for path, load, matcher, expected in ADAPTERS:
    try:
        with open(path, encoding="utf-8") as f:
            data = load(f.read())
    except (OSError, ValueError) as e:
        fails.append(f"{path}: cannot be read or parsed ({e}), so its redaction hook is unverified")
        continue
    if not isinstance(data, dict):
        fails.append(f"{path}: the top level is not an object, so its redaction hook is unverified")
        continue
    if path.endswith(".json") and data.get("disableAllHooks"):
        fails.append(f"{path}: disableAllHooks is set, so no hook runs, the redaction hook included")
    found = list(entries(data.get("hooks")))
    if not found:
        fails.append(f"{path}: no hook runs {SCRIPT}, so tool output reaches the model unfiltered")
        continue
    if len(found) > 1:
        fails.append(f"{path}: {len(found)} hook entries run {SCRIPT}; exactly one is expected")
        continue
    event, group, entry = found[0]
    if event != "PostToolUse":
        fails.append(f"{path}: {SCRIPT} is wired under {event}, not PostToolUse, so it never sees a tool result")
    if group.get("matcher") != matcher:
        fails.append(f"{path}: the redaction hook's matcher is {group.get('matcher')!r}, not the all-tools {matcher!r}, so every tool it does not name goes unfiltered")
    if set(group) != {"matcher", "hooks"}:
        fails.append(f"{path}: the redaction hook's group carries keys {sorted(group)}, not just matcher and hooks")
    if entry != expected:
        fails.append(f"{path}: the redaction hook entry is {entry!r}, not the expected {expected!r}; if the change is deliberate, update this guard in the same commit")

if fails:
    print("\n".join(fails))
    sys.exit(1)
print(f"{SCRIPT} declared once, on PostToolUse for every tool, in " + " and ".join(a[0] for a in ADAPTERS))
PY
)
rc=$?
if [ "$rc" -ne 0 ]; then
	printf 'redaction-wiring check failed:\n%s\n' "$out" >&2
	exit 1
fi
printf '%s\n' "$out"
