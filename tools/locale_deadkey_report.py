#!/usr/bin/env python3
"""Read-only dead-key report for the QFXAddonManager_Locale dictionaries.

Maintained addon Lua (excluding the Locale dictionaries themselves and
vendored libraries) plus maintained tools/tests Lua are searched.  Lua comments
are skipped.  A dictionary entry is live only when its key appears as a Lua
string literal or is produced by one of the explicit dynamic localization
rules below.  The report never rewrites dictionaries or creates files.
"""
from collections import defaultdict
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOCALE_DIR = ROOT / "QFXAddonManager" / "Toolbox" / "Locale"
CHATBAR_DIR = ROOT / "QFXAddonManager_Toolbox_ChatBar" / "ChatBar"
PLAYER_STATS = ROOT / "QFXAddonManager_Toolbox_Combat" / "HudTools" / "PlayerStats.lua"
PLAYER_DEATH_ALERT = ROOT / "QFXAddonManager_Toolbox_Daily" / "Optional" / "PlayerDeathAlert.lua"

ENTRY = re.compile(r'^\s*\[(?:"((?:[^"\\]|\\.)*)"|\'((?:[^\'\\]|\\.)*)\')\]\s*=\s*"((?:[^"\\]|\\.)*)"\s*,\s*$')
WHISPER_HELPER_CALL = re.compile(
    r'(?<![\w.])(?:M\.L|L)\(\s*(["\'])([A-Z][A-Z0-9_]*)\1\s*\)'
)


def unescape(s: str) -> str:
    return s.replace('\\"', '"').replace("\\\\", "\\").replace("\\n", "\n")


def _iter_strings(text: str):
    """Yield (content, one-based start line) for Lua string literals, skipping comments."""
    i, n, line = 0, len(text), 1
    while i < n:
        c = text[i]
        if c == "-" and text[i:i + 2] == "--":
            j = i + 2
            if text[j:j + 1] == "[":
                k = j + 1
                while k < n and text[k] == "=":
                    k += 1
                if text[k:k + 1] == "[":
                    close = "]" + "=" * (k - j - 1) + "]"
                    end = text.find(close, k + 1)
                    stop = n if end == -1 else end + len(close)
                    line += text.count("\n", i, stop)
                    i = stop
                    continue
            end = text.find("\n", i)
            i = n if end == -1 else end
            continue
        if c == '"' or c == "'":
            quote, start_line = c, line
            j = i + 1
            buf = []
            while j < n:
                ch = text[j]
                if ch == "\\" and j + 1 < n:
                    pair = text[j:j + 2]
                    line += pair.count("\n")
                    buf.append(pair)
                    j += 2
                    continue
                if ch == quote:
                    break
                if ch == "\n":
                    line += 1
                buf.append(ch)
                j += 1
            yield "".join(buf), start_line
            i = j + 1
            continue
        if c == "[":
            k = i + 1
            while k < n and text[k] == "=":
                k += 1
            if text[k:k + 1] == "[":
                close = "]" + "=" * (k - i - 1) + "]"
                end = text.find(close, k + 1)
                if end != -1:
                    stop = end + len(close)
                    yield text[k + 1:end], line
                    line += text.count("\n", i, stop)
                    i = stop
                    continue
        if c == "\n":
            line += 1
        i += 1


def tokenize_lua(text: str):
    """Yield ('string', content) tokens for compatibility with the localization audit."""
    for content, _ in _iter_strings(text):
        yield "string", content


def _source_files():
    files = []
    for base in sorted(ROOT.glob("QFXAddonManager*")):
        if not base.is_dir():
            continue
        for path in base.rglob("*.lua"):
            relative = path.relative_to(ROOT)
            vendored = (
                relative.parts[0] == "QFXAddonManager_Libraries_GlowFallback"
                or {"Toolbox", "Core", "Libs"}.issubset(relative.parts)
            )
            if path.parent == LOCALE_DIR or vendored:
                continue
            files.append(path)
    # Maintained tool scripts and tests, including the toolbox feature suites.
    # API snapshots, copied release sources and generated runtime data under
    # tools subdirectories are not maintained callers and stay out of scope.
    files.extend(sorted((ROOT / "tools").glob("*.lua")))
    files.extend(sorted((ROOT / "tools" / "toolbox_tests").rglob("*.lua")))
    files.extend(
        path for path in sorted((ROOT / "tests").rglob("*.lua"))
        # This regression suite enumerates retired keys as absence assertions;
        # those strings are expected removals, not maintained call sites.
        if path.name != "test_cleanup_contract.lua"
    )
    return files


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8-sig", errors="replace")


def _line_of(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def _dynamic_whisper(sites):
    keys = set()
    for name in ("Core.lua", "UI.lua", "Module.lua"):
        path = CHATBAR_DIR / name
        text = _read(path)
        helper = re.search(r'local function L\(key\)', text)
        if not helper:
            continue
        for match in WHISPER_HELPER_CALL.finditer(text):
            if match.start() < helper.end():
                continue
            key = "WHISPER_HISTORY_" + unescape(match.group(2))
            keys.add(key)
            sites[key].append((path.relative_to(ROOT).as_posix(), _line_of(text, match.start())))
    return sorted(keys)


def _dynamic_strata(sites):
    text = _read(PLAYER_DEATH_ALERT)
    table = re.search(r"local STRATA_ORDER = \{(.*?)\n\}", text, re.S)
    callsite = re.search(r'ui\.L\(\s*"Strata: "\s*\.\.\s*strata\s*\)', text)
    if not table or not callsite:
        return []
    keys = []
    line = _line_of(text, callsite.start())
    for value in re.findall(r'"([A-Z_]+)"', table.group(1)):
        key = "Strata: " + value
        keys.append(key)
        sites[key].append((PLAYER_DEATH_ALERT.relative_to(ROOT).as_posix(), line))
    return keys


def _dynamic_player_display(sites):
    text = _read(PLAYER_STATS)
    labels = re.search(r"local STAT_LABELS = \{(.*?)\n\}", text, re.S)
    callsite = re.search(r'ui\.L\(\(STAT_LABELS\[statKey\] or statKey\)\s*\.\.\s*" Display"\)', text)
    if not labels or not callsite:
        return []
    keys = []
    line = _line_of(text, callsite.start())
    for label in re.findall(r'^\s*\w+\s*=\s*"([^"]+)"', labels.group(1), re.M):
        key = label + " Display"
        keys.append(key)
        sites[key].append((PLAYER_STATS.relative_to(ROOT).as_posix(), line))
    return keys


def collect_references():
    """Return literal sites, dynamic whitelist sites and inspected source paths."""
    literal_sites = defaultdict(list)
    dynamic_sites = defaultdict(list)
    dynamic_groups = {}
    files = _source_files()
    for path in files:
        relative = path.relative_to(ROOT).as_posix()
        for content, line in _iter_strings(_read(path)):
            literal_sites[unescape(content)].append((relative, line))
    dynamic_groups["WHISPER_HISTORY_*"] = {
        "site": "QFXAddonManager_Toolbox_ChatBar/ChatBar/{Core,UI,Module}.lua",
        "rule": 'local L(key) prefixes ns.L("WHISPER_HISTORY_" .. key); full ui.L keys remain literal',
        "keys": _dynamic_whisper(dynamic_sites),
    }
    dynamic_groups["Strata:*"] = {
        "site": PLAYER_DEATH_ALERT.relative_to(ROOT).as_posix(),
        "rule": 'STRATA_ORDER entries passed to ui.L("Strata: " .. strata)',
        "keys": _dynamic_strata(dynamic_sites),
    }
    dynamic_groups["PlayerStats display labels"] = {
        "site": PLAYER_STATS.relative_to(ROOT).as_posix(),
        "rule": 'STAT_LABELS[statKey] .. " Display"',
        "keys": _dynamic_player_display(dynamic_sites),
    }
    for group in dynamic_groups.values():
        group["refs"] = sorted({
            f"{path}:{line}"
            for key in group["keys"]
            for path, line in dynamic_sites.get(key, [])
        })
    return literal_sites, dynamic_sites, dynamic_groups, files


def collect_literals():
    """Return all literal and whitelisted keys for callers that only need membership."""
    literal_sites, dynamic_sites, _, _ = collect_references()
    return set(literal_sites) | set(dynamic_sites)


def parse_dict(path: Path):
    entries = []
    for line in path.read_text(encoding="utf-8").splitlines():
        match = ENTRY.match(line)
        if match:
            key = unescape(match.group(1) if match.group(1) is not None else match.group(2))
            entries.append((key, unescape(match.group(3))))
    return entries


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    literal_sites, dynamic_sites, dynamic_groups, files = collect_references()
    print(f"Read-only dead-key report: scanned {len(files)} maintained Lua files "
          f"(Locale dictionaries, vendored libraries and tools snapshots excluded)")
    print(f"Literal references: {len(literal_sites)} distinct keys")
    print("Dynamic whitelist (never remove):")
    for name, group in dynamic_groups.items():
        print(f"  {name}: {len(group['keys'])} generated keys from {group['site']}")
        print(f"    rule: {group['rule']}")
        print(f"    sites: {', '.join(group['refs'])}")
        print("    keys: " + ", ".join(group["keys"]))

    for locale in ("zhCN", "zhTW", "enUS"):
        path = LOCALE_DIR / f"{locale}.lua"
        entries = parse_dict(path)
        if not entries:
            print(f"{locale}: PARSE FAILED")
            continue
        live, dead = [], []
        for key, value in entries:
            # ns.L falls back to enUS and finally to the key itself.  Removing
            # an identity value in enUS therefore leaves all three outputs unchanged.
            covered_by_key_fallback = locale == "enUS" and value == key
            literal_refs = literal_sites.get(key, [])
            dynamic_refs = dynamic_sites.get(key, [])
            alive = bool(literal_refs or dynamic_refs) and not covered_by_key_fallback
            (live if alive else dead).append((key, value))
        print(f"{locale}: {len(entries)} entries, keep {len(live)}, "
              f"dead/removable {len(dead)} ({100.0 * len(dead) / len(entries):.1f}%)")
        print(f"  live literal sites: {sum(1 for key, _ in live if literal_sites.get(key))}; "
              f"live dynamic-only: {sum(1 for key, _ in live if not literal_sites.get(key) and dynamic_sites.get(key))}")
        for key, value in dead:
            if locale == "enUS" and value == key:
                print(f'  IDENTITY "{key}" (falls back to key)')
            else:
                print(f'  DEAD "{key}" = "{value}" (no literal site or dynamic-whitelist reference)')


if __name__ == "__main__":
    main()
