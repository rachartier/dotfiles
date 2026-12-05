import json
import shutil
from pathlib import Path

import pytest

from agent_hook import (
    ToolCall,
    config_guard_reason,
    find_formatter,
    git_guard_reason,
    parse_tool_call,
    pre_tool_use,
    render_decision,
)


@pytest.mark.parametrize(
    "command",
    [
        "git push --force origin main",
        "git push -f",
        "git push --force-with-lease",
        "cd repo && git reset --hard HEAD~1",
        "git clean -fd",
        "git branch -D feature",
        "git stash drop",
        "git rebase main",
        "git -C repo push -uf origin x",
    ],
)
def test_git_guard_asks_for_destructive_commands(command: str) -> None:
    assert git_guard_reason(command) is not None


@pytest.mark.parametrize(
    "command",
    [
        "git push origin main",
        "git commit -m 'fix: force flag parsing'",
        "git reset --soft HEAD~1",
        "git branch -d merged",
        "git status && echo --hard",
        "git log --format=%H",
    ],
)
def test_git_guard_lets_routine_commands_run(command: str) -> None:
    assert git_guard_reason(command) is None


def test_config_guard_asks_before_editing_existing_lint_config() -> None:
    assert (
        config_guard_reason(
            Path("ruff.toml"), "line-length = 88\n", "line-length = 200\n"
        )
        is not None
    )
    assert config_guard_reason(Path("eslint.config.mjs"), "x", "y") is not None


def test_config_guard_lets_a_new_config_file_be_created() -> None:
    assert config_guard_reason(Path("ruff.toml"), None, "line-length = 88\n") is None


def test_config_guard_on_pyproject_checks_only_check_tables() -> None:
    old = '[project]\nname = "a"\n\n[tool.ruff]\nline-length = 88\n'

    dependency_change = old.replace(
        'name = "a"', 'name = "a"\ndependencies = ["httpx"]'
    )
    ruff_change = old.replace("88", "200")

    assert config_guard_reason(Path("pyproject.toml"), old, dependency_change) is None
    assert config_guard_reason(Path("pyproject.toml"), old, ruff_change) is not None


def test_parse_reads_claude_edit_and_applies_it(tmp_path: Path) -> None:
    (tmp_path / "pyproject.toml").write_text("[tool.ruff]\nline-length = 88\n")
    payload = {
        "cwd": str(tmp_path),
        "tool_name": "Edit",
        "tool_input": {
            "file_path": "pyproject.toml",
            "old_string": "88",
            "new_string": "120",
        },
    }

    call = parse_tool_call(payload)

    assert call.paths == (tmp_path / "pyproject.toml",)
    assert call.new_content == "[tool.ruff]\nline-length = 120\n"
    assert pre_tool_use(call) is not None


def test_parse_reads_copilot_args_sent_as_json_string(tmp_path: Path) -> None:
    payload = {
        "cwd": str(tmp_path),
        "tool_name": "Write",
        "tool_input": json.dumps({"path": "new.py", "file_text": "x = 1\n"}),
    }

    call = parse_tool_call(payload)

    assert call == ToolCall(
        command=None, paths=(tmp_path / "new.py",), new_content="x = 1\n"
    )


def test_parse_reads_paths_from_a_patch(tmp_path: Path) -> None:
    patch = "*** Begin Patch\n*** Update File: src/a.py\n@@\n-x\n+y\n*** Add File: b.lua\n*** End Patch\n"

    call = parse_tool_call(
        {"cwd": str(tmp_path), "tool_name": "Edit", "tool_input": patch}
    )

    assert call.paths == (tmp_path / "src/a.py", tmp_path / "b.lua")


@pytest.mark.skipif(shutil.which("stylua") is None, reason="stylua not installed")
def test_formatter_runs_only_when_the_project_opts_in(tmp_path: Path) -> None:
    source = tmp_path / "src" / "app.lua"
    source.parent.mkdir()
    source.write_text("local x=1\n")

    assert find_formatter(source) is None

    (tmp_path / "stylua.toml").write_text("")
    argv = find_formatter(source)

    assert argv is not None
    assert Path(argv[0]).name == "stylua"
    assert argv[-1] == str(source)


def test_decision_shapes_differ_per_agent() -> None:
    claude = json.loads(render_decision("claude", "why"))
    copilot = json.loads(render_decision("copilot", "why"))

    assert claude["hookSpecificOutput"]["permissionDecision"] == "ask"
    assert copilot == {"permissionDecision": "ask", "permissionDecisionReason": "why"}
