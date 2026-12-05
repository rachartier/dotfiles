"""Shared tool hooks for Claude Code and Copilot CLI.

`pre` asks before destructive git commands and before edits to existing
lint or test config. `post` runs the project's formatter on an edited file,
only when the project has that formatter's config. Both tools send the same
snake_case payload when the hook is registered under a PascalCase event
(PreToolUse, PostToolUse); `--agent` picks the output shape.
"""

import argparse
import json
import re
import shutil
import subprocess
import sys
import tomllib
from collections.abc import Mapping
from dataclasses import dataclass
from pathlib import Path

type Json = Mapping[str, object]

FORMAT_TIMEOUT_SEC = 20

DESTRUCTIVE_GIT = re.compile(
    r"""\bgit\b[^;&|\n]*?\s(?:
        push\b[^;&|\n]*\s(?:--force(?:-with-lease|-if-includes)?\b|-[a-zA-Z]*f\b|--mirror\b)
      | reset\b[^;&|\n]*\s--hard\b
      | clean\b[^;&|\n]*\s-[a-zA-Z]*f
      | branch\b[^;&|\n]*\s(?:-[a-zA-Z]*D\b|--delete\s+--force|--force\s+--delete)
      | stash\s+(?:drop|clear)\b
      | rebase\b
      | filter-(?:branch|repo)\b
    )""",
    re.VERBOSE,
)

CHECK_CONFIG_FILES = frozenset(
    {
        ".clang-format",
        ".clang-tidy",
        ".editorconfig",
        ".flake8",
        ".luacheckrc",
        ".mypy.ini",
        ".pre-commit-config.yaml",
        ".pylintrc",
        ".ruff.toml",
        ".shellcheckrc",
        ".stylua.toml",
        "_clang-format",
        "biome.json",
        "biome.jsonc",
        "mypy.ini",
        "pyrightconfig.json",
        "pytest.ini",
        "ruff.toml",
        "stylua.toml",
    }
)
CHECK_CONFIG_PREFIXES = (
    ".eslintrc",
    "eslint.config.",
    ".prettierrc",
    "prettier.config.",
)
PYPROJECT_CHECK_TABLES = ("ruff", "ty", "mypy", "pyright", "pytest", "coverage")

PATCH_FILE_LINE = re.compile(r"^\*\*\* (?:Update|Add) File: (.+)$", re.MULTILINE)


@dataclass(frozen=True)
class ToolCall:
    """One tool call, reduced to what the hooks look at."""

    command: str | None
    paths: tuple[Path, ...]
    new_content: str | None


@dataclass(frozen=True)
class Formatter:
    """A formatter and the config files that opt a project into it."""

    suffixes: frozenset[str]
    markers: tuple[str, ...]
    argv: tuple[str, ...]


FORMATTERS = (
    Formatter(
        frozenset({".py", ".pyi"}),
        ("ruff.toml", ".ruff.toml", "pyproject.toml:ruff"),
        ("ruff", "format", "--quiet"),
    ),
    Formatter(
        frozenset(
            {
                ".js",
                ".jsx",
                ".ts",
                ".tsx",
                ".mjs",
                ".cjs",
                ".json",
                ".css",
                ".scss",
                ".html",
                ".vue",
                ".md",
                ".yaml",
                ".yml",
            }
        ),
        ("biome.json", "biome.jsonc"),
        ("biome", "format", "--write"),
    ),
    Formatter(
        frozenset(
            {
                ".js",
                ".jsx",
                ".ts",
                ".tsx",
                ".mjs",
                ".cjs",
                ".json",
                ".css",
                ".scss",
                ".html",
                ".vue",
                ".md",
                ".yaml",
                ".yml",
            }
        ),
        (
            ".prettierrc",
            ".prettierrc.json",
            ".prettierrc.yaml",
            ".prettierrc.yml",
            ".prettierrc.js",
            ".prettierrc.cjs",
            ".prettierrc.mjs",
            ".prettierrc.toml",
            "prettier.config.js",
            "prettier.config.cjs",
            "prettier.config.mjs",
            "package.json:prettier",
        ),
        ("prettier", "--write", "--log-level", "warn"),
    ),
    Formatter(frozenset({".lua"}), ("stylua.toml", ".stylua.toml"), ("stylua",)),
    Formatter(
        frozenset({".c", ".h", ".cc", ".cpp", ".cxx", ".hpp", ".hh"}),
        (".clang-format", "_clang-format"),
        ("clang-format", "-i"),
    ),
)


def parse_tool_call(payload: Json) -> ToolCall:
    """Reduces a hook payload from either tool to a ToolCall.

    Args:
        payload: The PascalCase-event payload: `cwd`, `tool_name`, `tool_input`.
            Copilot may send `tool_input` as a JSON string or a patch.

    Returns:
        The shell command, the edited paths made absolute against `cwd`, and
        the file's full new text when the call carries it.
    """
    cwd = Path(str(payload.get("cwd") or "."))
    tool_input = _decode(payload.get("tool_input"))

    if isinstance(tool_input, str):
        paths = tuple(cwd / p.strip() for p in PATCH_FILE_LINE.findall(tool_input))
        return ToolCall(command=None, paths=paths, new_content=None)

    command = tool_input.get("command")
    raw_path = tool_input.get("file_path") or tool_input.get("path")
    paths = (cwd / str(raw_path),) if raw_path else ()

    return ToolCall(
        command=command if isinstance(command, str) else None,
        paths=paths,
        new_content=_new_content(tool_input, paths),
    )


def _decode(tool_input: object) -> Json | str:
    if isinstance(tool_input, Mapping):
        return tool_input

    if not isinstance(tool_input, str):
        return {}

    try:
        decoded = json.loads(tool_input)
    except json.JSONDecodeError:
        return tool_input

    return decoded if isinstance(decoded, Mapping) else tool_input


def _new_content(tool_input: Json, paths: tuple[Path, ...]) -> str | None:
    full = tool_input.get("content") or tool_input.get("file_text")
    if isinstance(full, str):
        return full

    if not paths or not paths[0].is_file():
        return None

    edits = tool_input.get("edits")
    pairs = edits if isinstance(edits, list) else [tool_input]
    text = paths[0].read_text(encoding="utf-8", errors="replace")

    for edit in pairs:
        if not isinstance(edit, Mapping):
            return None
        old = edit.get("old_string", edit.get("old_str"))
        new = edit.get("new_string", edit.get("new_str"))
        if not isinstance(old, str) or not isinstance(new, str):
            return None
        text = text.replace(old, new, 1)

    return text


def git_guard_reason(command: str) -> str | None:
    """Returns why a shell command needs the user's approval, or None."""
    match = DESTRUCTIVE_GIT.search(command)
    if match is None:
        return None
    return f"`{match.group(0).strip()}` rewrites history or deletes work: ask the user first."


def config_guard_reason(
    path: Path, old_content: str | None, new_content: str | None
) -> str | None:
    """Returns why an edit to a lint or test config needs approval, or None.

    Args:
        path: The edited file.
        old_content: Its current text, or None when it doesn't exist yet.
        new_content: Its text after the edit, or None when unknown.
    """
    if old_content is None:
        return None

    reason = f"{path.name} configures checks: change it only when the user asked for this change."

    if path.name in CHECK_CONFIG_FILES or path.name.startswith(CHECK_CONFIG_PREFIXES):
        return reason

    if path.name != "pyproject.toml":
        return None

    if new_content is None:
        return reason

    try:
        before, after = _check_tables(old_content), _check_tables(new_content)
    except tomllib.TOMLDecodeError:
        return None

    return reason if before != after else None


def _check_tables(pyproject: str) -> dict[str, object]:
    tool = tomllib.loads(pyproject).get("tool", {})
    return {name: tool.get(name) for name in PYPROJECT_CHECK_TABLES}


def find_formatter(path: Path) -> list[str] | None:
    """Returns the formatter command for a file, or None.

    A formatter applies only when a config file of its own sits in the
    file's directory or a parent, and its executable is installed.
    """
    for formatter in FORMATTERS:
        if path.suffix not in formatter.suffixes or not _has_marker(
            path, formatter.markers
        ):
            continue

        executable = _executable(path, formatter.argv[0])
        if executable is None:
            continue

        return [executable, *formatter.argv[1:], str(path)]

    return None


def _has_marker(path: Path, markers: tuple[str, ...]) -> bool:
    for directory in path.parents:
        for marker in markers:
            name, _, key = marker.partition(":")
            candidate = directory / name
            if candidate.is_file() and (not key or _mentions(candidate, key)):
                return True
    return False


def _mentions(config: Path, key: str) -> bool:
    text = config.read_text(encoding="utf-8", errors="replace")
    if config.suffix == ".json":
        return f'"{key}"' in text
    return f"[tool.{key}" in text


def _executable(path: Path, name: str) -> str | None:
    for directory in path.parents:
        local = directory / "node_modules" / ".bin" / name
        if local.is_file():
            return str(local)
    return shutil.which(name)


def render_decision(agent: str, reason: str) -> str:
    """Returns the hook's stdout that makes the tool ask the user first."""
    if agent == "claude":
        output: Json = {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "ask",
                "permissionDecisionReason": reason,
            }
        }
    else:
        output = {"permissionDecision": "ask", "permissionDecisionReason": reason}
    return json.dumps(output)


def render_context(agent: str, context: str) -> str:
    """Returns the hook's stdout that shows a note to the model after a tool call."""
    if agent == "claude":
        output: Json = {
            "hookSpecificOutput": {
                "hookEventName": "PostToolUse",
                "additionalContext": context,
            }
        }
    else:
        output = {"additionalContext": context}
    return json.dumps(output)


def pre_tool_use(call: ToolCall) -> str | None:
    """Returns why the call needs the user's approval, or None to let it run."""
    if call.command is not None:
        return git_guard_reason(call.command)

    for path in call.paths:
        old = (
            path.read_text(encoding="utf-8", errors="replace")
            if path.is_file()
            else None
        )
        new = call.new_content if len(call.paths) == 1 else None
        reason = config_guard_reason(path, old, new)
        if reason is not None:
            return reason

    return None


def post_tool_use(call: ToolCall) -> str | None:
    """Formats each edited file; returns a note on formatter failures, or None."""
    failures = []

    for path in call.paths:
        argv = find_formatter(path) if path.is_file() else None
        if argv is None:
            continue

        try:
            result = subprocess.run(
                argv,
                capture_output=True,
                text=True,
                timeout=FORMAT_TIMEOUT_SEC,
                check=False,
            )
        except subprocess.TimeoutExpired:
            failures.append(f"{Path(argv[0]).name} timed out on {path.name}")
            continue

        if result.returncode != 0:
            detail = (result.stderr or result.stdout).strip().splitlines()[:5]
            failures.append(
                f"{Path(argv[0]).name} failed on {path.name}: " + " / ".join(detail)
            )

    return "; ".join(failures) or None


def main() -> None:
    """Runs one hook: reads the payload on stdin, writes the decision on stdout."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("event", choices=("pre", "post"))
    parser.add_argument("--agent", choices=("claude", "copilot"), required=True)
    args = parser.parse_args()

    call = parse_tool_call(json.load(sys.stdin))

    if args.event == "pre":
        reason = pre_tool_use(call)
        if reason is not None:
            print(render_decision(args.agent, reason))
        return

    note = post_tool_use(call)
    if note is not None:
        print(render_context(args.agent, note))


if __name__ == "__main__":
    try:
        main()
    # A crashing preToolUse hook denies every tool call in Copilot; fail open instead.
    except Exception as error:
        print(f"agent_hook: {error!r}", file=sys.stderr)
