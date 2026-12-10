#!/usr/bin/env python3
"""Normalize measured context usage into a used percentage.

The helper accepts Claude status-line JSON, rendered status text, Codex
`/status` snippets, or persisted statusline telemetry. It intentionally does
not treat environment variables as context values or infer usage from
transcript length.
"""

from __future__ import annotations

import argparse
import contextlib
import io
import json
import math
import os
import re
import sys
import time
from dataclasses import dataclass
from pathlib import Path


ANSI_RE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
NUMBER_RE = r"([0-9]+(?:\.[0-9]+)?)"

USED_KEYS = {
    "used_percentage",
    "used_percent",
    "percent_used",
    "usage_percentage",
    "usage_percent",
}

REMAINING_KEYS = {
    "remaining_percentage",
    "remaining_percent",
    "free_percentage",
    "free_percent",
    "available_percentage",
    "available_percent",
}

USED_TOKEN_KEYS = ("used_tokens", "used", "input_tokens")
REMAINING_TOKEN_KEYS = ("remaining_tokens", "remaining", "available_tokens")
TOTAL_TOKEN_KEYS = (
    "total_tokens",
    "total",
    "limit",
    "max_tokens",
    "window_tokens",
    "context_window",
)

TELEMETRY_SESSION_DIR = Path("statusline") / "by-session"
SESSION_ID_ENV = "CLAUDE_CODE_SESSION_ID"


@dataclass(frozen=True)
class Result:
    used_percentage: float
    source: str
    input_kind: str
    note: str = ""


def pct(value: object) -> float | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        number = float(value)
    elif isinstance(value, str):
        match = re.search(NUMBER_RE, value.replace(",", ""))
        if not match:
            return None
        number = float(match.group(1))
    else:
        return None

    if not math.isfinite(number) or number < 0.0 or number > 100.0:
        return None
    return number


def token_count(value: object) -> float | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        number = float(value)
    elif isinstance(value, str):
        match = re.fullmatch(r"\s*([0-9]+(?:\.[0-9]+)?)\s*", value.replace(",", ""))
        if not match:
            return None
        number = float(match.group(1))
    else:
        return None

    if not math.isfinite(number) or number < 0.0:
        return None
    return number


def format_pct(value: float) -> str:
    if value.is_integer():
        return str(int(value))
    return f"{value:.2f}".rstrip("0").rstrip(".")


def path_get(value: object, path: tuple[str, ...]) -> object | None:
    current = value
    for part in path:
        if not isinstance(current, dict) or part not in current:
            return None
        current = current[part]
    return current


def path_label(path: tuple[str, ...]) -> str:
    return ".".join(path)


def walk_json(value: object, path: tuple[str, ...] = ()) -> list[tuple[tuple[str, ...], object]]:
    out: list[tuple[tuple[str, ...], object]] = []
    if isinstance(value, dict):
        for key, child in value.items():
            if isinstance(key, str):
                child_path = (*path, key)
                out.append((child_path, child))
                out.extend(walk_json(child, child_path))
    elif isinstance(value, list):
        for index, child in enumerate(value):
            child_path = (*path, str(index))
            out.append((child_path, child))
            out.extend(walk_json(child, child_path))
    return out


def is_context_path(path: tuple[str, ...]) -> bool:
    lowered = ".".join(part.lower() for part in path)
    return "context" in lowered or lowered.endswith(".tokens") or ".tokens." in lowered


def object_number(mapping: dict[object, object], names: tuple[str, ...]) -> tuple[str, float] | None:
    for name in names:
        if name in mapping:
            number = token_count(mapping[name])
            if number is not None:
                return name, number
    return None


def compute_from_tokens(mapping: dict[object, object], base_path: tuple[str, ...]) -> Result | None:
    used = object_number(mapping, USED_TOKEN_KEYS)
    remaining = object_number(mapping, REMAINING_TOKEN_KEYS)
    total = object_number(mapping, TOTAL_TOKEN_KEYS)

    if used and total and total[1] > 0:
        return Result(
            used_percentage=(used[1] / total[1]) * 100.0,
            source=f"{path_label(base_path)}.{used[0]}/{total[0]}",
            input_kind="json",
        )

    if remaining and total and total[1] > 0:
        return Result(
            used_percentage=100.0 - ((remaining[1] / total[1]) * 100.0),
            source=f"{path_label(base_path)}.{remaining[0]}/{total[0]}",
            input_kind="json",
            note="computed from remaining tokens",
        )

    return None


def extract_json(value: object, mode: str) -> Result | None:
    explicit_used_paths = (
        ("context_window", "used_percentage"),
        ("context_window", "used_percent"),
        ("context", "used_percentage"),
        ("context", "used_percent"),
    )
    explicit_remaining_paths = (
        ("context_window", "remaining_percentage"),
        ("context_window", "remaining_percent"),
        ("context", "remaining_percentage"),
        ("context", "remaining_percent"),
    )

    if mode in ("auto", "used"):
        for path in explicit_used_paths:
            number = pct(path_get(value, path))
            if number is not None:
                return Result(number, path_label(path), "json")

    if mode in ("auto", "remaining"):
        for path in explicit_remaining_paths:
            number = pct(path_get(value, path))
            if number is not None:
                return Result(100.0 - number, path_label(path), "json", "converted from remaining")

    if isinstance(value, dict):
        context_window = path_get(value, ("context_window",))
        if isinstance(context_window, dict):
            result = compute_from_tokens(context_window, ("context_window",))
            if result:
                return result

    for path, child in walk_json(value):
        key = path[-1].lower() if path else ""
        if mode in ("auto", "used") and key in USED_KEYS and is_context_path(path):
            number = pct(child)
            if number is not None:
                return Result(number, path_label(path), "json")
        if mode in ("auto", "remaining") and key in REMAINING_KEYS and is_context_path(path):
            number = pct(child)
            if number is not None:
                return Result(100.0 - number, path_label(path), "json", "converted from remaining")
        if isinstance(child, dict) and is_context_path(path):
            result = compute_from_tokens(child, path)
            if result:
                return result

    return None


def text_candidates(text: str, mode: str) -> list[Result]:
    cleaned = ANSI_RE.sub("", text)
    candidates: list[Result] = []

    if mode in ("auto", "used"):
        used_patterns = (
            (rf"\bctx\s*:\s*{NUMBER_RE}\s*%", "ctx:<pct>%"),
            (rf"\bcontext(?:\s+window)?\s*(?:used|usage)\s*[:=]?\s*{NUMBER_RE}\s*%", "context used"),
            (rf"\bcontext(?:\s+window)?\s*[:=]\s*{NUMBER_RE}\s*%\s*(?:used|usage)\b", "context pct used"),
            (rf"\b(?:used|usage)\s+context(?:\s+window)?\s*[:=]?\s*{NUMBER_RE}\s*%", "used context"),
            (rf"\b{NUMBER_RE}\s*%\s*(?:context\s*)?(?:used|usage)\b", "pct context used"),
        )
        for pattern, source in used_patterns:
            for match in re.finditer(pattern, cleaned, flags=re.IGNORECASE):
                number = pct(match.group(1))
                if number is not None:
                    candidates.append(Result(number, source, "text"))

    if mode in ("auto", "remaining"):
        remaining_patterns = (
            (
                rf"\bcontext(?:\s+window|\s+capacity)?\s*(?:remaining|left|free|available)\s*[:=]?\s*{NUMBER_RE}\s*%",
                "context remaining",
            ),
            (
                rf"\bcontext(?:\s+window|\s+capacity)?\s*[:=]\s*{NUMBER_RE}\s*%\s*(?:remaining|left|free|available)\b",
                "context pct remaining",
            ),
            (
                rf"\b(?:remaining|left|free|available)\s+context(?:\s+window|\s+capacity)?\s*[:=]?\s*{NUMBER_RE}\s*%",
                "remaining context",
            ),
            (
                rf"\b{NUMBER_RE}\s*%\s*(?:context\s*)?(?:remaining|left|free|available)\b",
                "pct context remaining",
            ),
        )
        for pattern, source in remaining_patterns:
            for match in re.finditer(pattern, cleaned, flags=re.IGNORECASE):
                number = pct(match.group(1))
                if number is not None:
                    candidates.append(Result(100.0 - number, source, "text", "converted from remaining"))

    stripped = cleaned.strip()
    if mode in ("used", "remaining") and re.fullmatch(rf"{NUMBER_RE}\s*%?", stripped):
        number = pct(stripped)
        if number is not None:
            if mode == "used":
                candidates.append(Result(number, "explicit --mode used", "text"))
            else:
                candidates.append(
                    Result(100.0 - number, "explicit --mode remaining", "text", "converted from remaining")
                )

    return candidates


def extract_text(text: str, mode: str) -> Result | None:
    candidates = text_candidates(text, mode)
    if not candidates:
        return None

    first = candidates[0]
    for candidate in candidates[1:]:
        if abs(candidate.used_percentage - first.used_percentage) > 0.5:
            raise ValueError(
                "conflicting context percentages: "
                f"{format_pct(first.used_percentage)} from {first.source}, "
                f"{format_pct(candidate.used_percentage)} from {candidate.source}"
            )
    return first


def extract_payload(text: str, mode: str) -> Result | None:
    stripped = text.strip()
    if not stripped:
        return None

    try:
        decoded = json.loads(stripped)
    except json.JSONDecodeError:
        decoded = None

    if decoded is not None:
        result = extract_json(decoded, mode)
        if result:
            return result

    return extract_text(stripped, mode)


def default_context_files(max_age_seconds: float) -> list[Path]:
    """Find telemetry belonging to *this* session, or nothing at all.

    Statusline telemetry is written per session under `statusline/by-session/`.
    Every Claude pane on the host writes into the same handful of config dirs,
    so a file that cannot be tied to the caller's own session is another
    agent's usage. Reporting that as measured is worse than reporting nothing:
    a worker at 5% would read a PM at 95% and stop. Fail closed instead.
    """
    override = os.environ.get("HIGH_TIDE_CONTEXT_FILE")
    session_id = ""
    if override:
        candidates = [Path(override).expanduser()]
    else:
        session_id = os.environ.get(SESSION_ID_ENV, "").strip()
        if not session_id or "/" in session_id:
            return []

        roots: list[Path] = []
        claude_config = os.environ.get("CLAUDE_CONFIG_DIR")
        if claude_config:
            roots.append(Path(claude_config).expanduser())
        home = Path.home()
        # CLAUDE_CONFIG_DIR is not exported into tool environments, so the
        # variant dirs still have to be searched; the session_id in the
        # filename is what keeps the result honest.
        roots.extend(home / name for name in (".claude", ".claude-team", ".claude-ddb"))
        candidates = [root / TELEMETRY_SESSION_DIR / f"{session_id}.json" for root in roots]

    seen: set[Path] = set()
    fresh: list[Path] = []
    now = time.time()
    for path in candidates:
        resolved = path.expanduser()
        if resolved in seen:
            continue
        seen.add(resolved)
        try:
            stat = resolved.stat()
        except OSError:
            continue
        if max_age_seconds > 0 and now - stat.st_mtime > max_age_seconds:
            continue
        if session_id and not file_matches_session(resolved, session_id):
            continue
        fresh.append(resolved)

    return sorted(fresh, key=lambda path: path.stat().st_mtime, reverse=True)


def file_matches_session(path: Path, session_id: str) -> bool:
    """Confirm the payload names this session; the filename alone is not proof."""
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False
    return isinstance(payload, dict) and payload.get("session_id") == session_id


def load_sources(args: argparse.Namespace) -> list[tuple[str, str]]:
    sources: list[tuple[str, str]] = []

    for raw_path in args.file or []:
        path = Path(raw_path)
        try:
            sources.append((str(path), path.read_text(encoding="utf-8")))
        except OSError as exc:
            raise SystemExit(f"error: failed to read {path}: {exc}") from exc

    if args.input:
        sources.append(("argv", " ".join(args.input)))
    elif not sys.stdin.isatty():
        stdin_text = sys.stdin.read()
        if stdin_text.strip():
            sources.append(("stdin", stdin_text))

    if not sources and not args.no_default_files:
        for path in default_context_files(args.max_age_seconds):
            try:
                sources.append((str(path), path.read_text(encoding="utf-8")))
            except OSError as exc:
                raise SystemExit(f"error: failed to read {path}: {exc}") from exc

    return sources


def emit(result: Result, args: argparse.Namespace) -> None:
    if args.json:
        print(
            json.dumps(
                {
                    "measured": True,
                    "used_percentage": round(result.used_percentage, 4),
                    "source": result.source,
                    "input_kind": result.input_kind,
                    "note": result.note,
                },
                sort_keys=True,
            )
        )
    elif args.value_only:
        print(format_pct(result.used_percentage))
    else:
        print(
            f"{format_pct(result.used_percentage)}% used "
            f"(source: {result.source}; input: {result.input_kind})"
        )


def run_self_test() -> None:
    cases = (
        ('{"context_window":{"used_percentage":96.2}}', "auto", 96.2),
        ('{"context_window":{"remaining_percentage":4}}', "auto", 96.0),
        ('{"context_window":{"used_tokens":950,"total_tokens":1000}}', "auto", 95.0),
        ("ctx:87%", "auto", 87.0),
        ("Context: 13% remaining", "auto", 87.0),
        ("remaining context 13%", "auto", 87.0),
        ("42", "used", 42.0),
        ("42", "remaining", 58.0),
    )

    for payload, mode, expected in cases:
        result = extract_payload(payload, mode)
        if result is None:
            raise SystemExit(f"self-test failed: no result for {payload!r}")
        if abs(result.used_percentage - expected) > 0.01:
            raise SystemExit(
                f"self-test failed: {payload!r} expected {expected}, got {result.used_percentage}"
            )

    negative_cases = (
        ('{"rate_limits":{"five_hour":{"used_percentage":99}}}', "auto"),
        ("42", "auto"),
        ("lots of tool calls today", "auto"),
    )
    for payload, mode in negative_cases:
        result = extract_payload(payload, mode)
        if result is not None:
            raise SystemExit(f"self-test failed: unexpected result for {payload!r}: {result}")

    sample = Result(99.0, "ctx:<pct>%", "text")
    output_cases = (
        (
            {"json": True, "value_only": False},
            (
                '{"input_kind": "text", "measured": true, "note": "", '
                '"source": "ctx:<pct>%", "used_percentage": 99.0}'
            ),
        ),
        ({"json": False, "value_only": True}, "99"),
        ({"json": False, "value_only": False}, "99% used (source: ctx:<pct>%; input: text)"),
    )
    for flags, expected_output in output_cases:
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            emit(sample, argparse.Namespace(**flags))
        if buffer.getvalue().rstrip("\n") != expected_output:
            raise SystemExit(
                f"self-test failed: output for {flags} expected {expected_output!r}, "
                f"got {buffer.getvalue()!r}"
            )

    print("self-test passed")


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Extract measured context used percentage from status-line JSON or status text."
    )
    parser.add_argument("input", nargs="*", help="Literal status text to parse. Omit to read stdin.")
    parser.add_argument("-f", "--file", action="append", help="Read a status payload or status text file.")
    parser.add_argument(
        "--no-default-files",
        action="store_true",
        help="Do not read fresh Claude statusline telemetry when stdin/files/input are absent.",
    )
    parser.add_argument(
        "--max-age-seconds",
        type=float,
        default=1800.0,
        help="Maximum age for default telemetry files. Use 0 to allow stale files.",
    )
    parser.add_argument(
        "--mode",
        choices=("auto", "used", "remaining"),
        default="auto",
        help="Interpret a bare numeric value as used or remaining. Auto refuses bare numbers.",
    )
    parser.add_argument("--json", action="store_true", help="Emit machine-readable JSON.")
    parser.add_argument("--value-only", action="store_true", help="Print only the used percentage value.")
    parser.add_argument("--self-test", action="store_true", help="Run built-in parser checks.")
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)

    if args.self_test:
        run_self_test()
        return 0

    sources = load_sources(args)
    if not sources:
        print("no measured context input provided", file=sys.stderr)
        return 1

    try:
        for origin, text in sources:
            result = extract_payload(text, args.mode)
            if result:
                result = Result(
                    used_percentage=result.used_percentage,
                    source=f"{origin}:{result.source}",
                    input_kind=result.input_kind,
                    note=result.note,
                )
                emit(result, args)
                return 0
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    if args.json:
        print(json.dumps({"measured": False, "error": "no measured context percentage found"}))
    else:
        print("no measured context percentage found", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
