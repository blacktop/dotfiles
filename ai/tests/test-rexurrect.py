#!/usr/bin/env python3
"""Exercise account routing through the portable rexurrect launcher."""

import base64
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FISH = shutil.which("fish")
UUID = "01234567-89ab-4cde-8fab-0123456789ab"
TOKEN = "stand-in-terminal-token"
# What each account's wrapper adds before the arguments it was given.
WRAPPER_ARGS = {
    "codex-team": ["-c", "daybreak=true"],
    "codex-api": ["--model", "gpt-6.2-cyber", "-c", "daybreak=true"],
}
# What the wrappers add when the conversation or the user names the model.
RESUME_ARGS = {name: ["-c", "daybreak=true"] for name in WRAPPER_ARGS}
# The launcher's network check before it resumes each agent.
CHECKS = {
    "agy": [{"program": "curl", "url": "https://oauth2.googleapis.com/"}],
    "codex": [{"program": "curl", "url": "https://chatgpt.com/robots.txt"}],
}
# One record of the Program Resume Protocol, OSC 7577.
RECORD = re.compile(
    r"\x1b\]7577;(pid=\d+:time=\d+:argv=([A-Za-z0-9+/=,]+)):mac=([0-9a-f]{64})\x1b\\"
)

# Apple's /usr/bin/python3 starts three times slower than the one running this.
STUB = f"#!{sys.executable}" + r"""
import json, os, sys
from pathlib import Path
name, args = Path(sys.argv[0]).name, sys.argv[1:]
if name == "tty":
    # A file stands in for the terminal, so no test needs a real one.
    print(os.environ["RR_TEST_TTY"] or "not a tty")
    sys.exit(0 if os.environ["RR_TEST_TTY"] else 1)
if name == "security":
    token = os.environ.get("RR_TEST_GH_TOKEN", "")
    if not token:
        sys.exit(44)
    assert args == ["find-generic-password", "-a", os.environ["USER"], "-s", "claude-gh-token", "-w"]
    print(token)
    sys.exit(0)
if name == "jq":
    assert args[-1] in (str(Path.home() / ".claude/settings.json"),
                       str(Path.home() / ".claude-ddb/settings.json"),
                       str(Path.home() / ".claude-team/settings.json"))
    # The wrapper hides jq's errors, so answer any other key with a value that shows.
    print(os.environ["RR_TEST_MODEL"] if args[1] == '.model // ""' else "stale")
    sys.exit(0)
if name == "curl":
    # The launcher's network check fails as often as the test asks.
    with open(os.environ["RR_TEST_LOG"], "a+") as stream:
        stream.seek(0)
        earlier = stream.read().count('"curl"')
        stream.write(json.dumps({"program": name, "url": args[-1]}) + "\n")
    sys.exit(6 if earlier < int(os.environ.get("RR_TEST_OFFLINE", "0")) else 0)
entry = {"program": name, "args": args, "host": os.environ.get("RR_HOST", "")}
if name != "agy":
    entry["route"] = os.environ.get("CLAUDE_CONFIG_DIR" if name == "claude" else "CODEX_HOME", "")
with open(os.environ["RR_TEST_LOG"], "a") as stream:
    stream.write(json.dumps(entry) + "\n")
for secret in ("OSC7577_TOKEN", "RR_TEST_SECRET") if name == "agy" else ("OSC7577_TOKEN",):
    if os.environ.get(secret):
        sys.exit("the agent can read " + secret)
if os.environ.get("RR_PIPE") and entry["host"]:
    assert os.environ["RR_LAUNCHER_PID"] == str(os.getppid())
    # The plugin's hook names the conversation this way.
    pipe = os.open(os.environ["RR_PIPE"], os.O_RDWR)
    os.write(pipe, (os.environ["RR_TEST_CONVERSATION"] + "\n").encode())
sys.exit(int(os.environ.get("RR_TEST_AGENT_STATUS", "0")))
"""

# The fish configuration of these tests, in place of the user's.
CONFIG = """set -gx PATH "$RR_TEST_BIN" /usr/bin /bin
function _claude_patch_ctf
end
for name in codex codex-team codex-api claude claude-ddb claude-team agy
    source "$RR_TEST_ROOT/fish/functions/$name.fish"
end
"""


class LauncherTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        assert FISH, "fish must be installed"
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        cls.scratch = Path(temp.name)
        subprocess.run(
            ["sh", str(ROOT / "ai/install-rexurrect-launch.sh"), str(cls.scratch)], check=True
        )
        cls.bin = cls.scratch / ".local/bin"
        for name in ("tty", "security", "jq", "curl", "claude", "codex", "agy"):
            binary = cls.bin / name
            binary.write_text(STUB)
            binary.chmod(0o755)
        # The launcher pauses between network checks.
        (cls.bin / "sleep").symlink_to("/usr/bin/true")
        config = cls.scratch / "config/fish/config.fish"
        config.parent.mkdir(parents=True)
        config.write_text(CONFIG)
        cls.log = cls.scratch / "calls.jsonl"
        cls.terminal = cls.scratch / "terminal"
        cls.environment = {
            "HOME": str(Path.home()),
            "PATH": f"{cls.bin}:/usr/bin:/bin",
            "RR_TEST_ROOT": str(ROOT),
            "RR_TEST_BIN": str(cls.bin),
            "RR_TEST_LOG": str(cls.log),
            "RR_TEST_TTY": str(cls.terminal),
            "RR_TEST_CONVERSATION": UUID,
            "RR_TEST_MODEL": "claude-fable-5-1",
            "RR_TEST_SECRET": "stand-in",
            "REX_BLOCK": "block:" + UUID,
            "OSC7577_TOKEN": TOKEN,
            "SHELL": FISH,
            "TMPDIR": str(cls.scratch),
            "XDG_CONFIG_HOME": str(cls.scratch / "config"),
            "XDG_DATA_HOME": str(cls.scratch / "data"),
            "ZDOTDIR": str(cls.scratch),
        }

    def launch(self, *args, changes=None, cwd=None):
        # The launcher's `resume` starts a wrapper the same way.
        return self.run_command([FISH, "-c", "$argv", *args], changes=changes, cwd=cwd)

    def run_command(self, command, changes=None, cwd=None):
        self.log.write_text("")
        self.terminal.write_text("")
        result = subprocess.run(
            command,
            env=self.environment | (changes or {}),
            cwd=cwd,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        return result, [json.loads(line) for line in self.log.read_text().splitlines()]

    def reported(self):
        """Return the command Rex was last told to run again, or None."""
        written = self.terminal.read_text()
        if not written:
            return None
        record = RECORD.fullmatch(written)
        self.assertIsNotNone(record, repr(written))
        body, argv, mac = record.groups()
        self.assertEqual(hashlib.sha256(f"{body}:{TOKEN}".encode()).hexdigest(), mac)
        return [base64.b64decode(word).decode() for word in argv.split(",")]

    def assert_resumable(self, host, command, model, effort):
        self.assertEqual(
            self.reported(),
            ["rexurrect-launch", "resume", host, command, UUID, model, effort],
        )

    def test_claude_routing_and_explicit_overrides(self):
        for harness, args, route, model, effort in (
            # No effort is named, so a resume uses the level saved for the model.
            ("claude", [], "", "claude-fable-5-1", "_"),
            (
                "claude-ddb",
                ["--model", "claude-opus-4-8", "--effort", "high"],
                str(Path.home() / ".claude-ddb"),
                "claude-opus-4-8",
                "high",
            ),
            # A fresh launch reports the account's own model as the default.
            (
                "claude-team",
                [],
                str(Path.home() / ".claude-team"),
                "claude-fable-5-1",
                "_",
            ),
            # What a resume runs keeps its model and effort.
            (
                "claude-team",
                ["--resume", UUID, "--model", "claude-mythos-5-2", "--effort", "high"],
                str(Path.home() / ".claude-team"),
                "claude-mythos-5-2",
                "high",
            ),
        ):
            with self.subTest(harness=harness, args=args):
                result, calls = self.launch(harness, *args, changes={"RR_TEST_AGENT_STATUS": "7"})
                self.assertEqual(result.returncode, 7, result.stderr)
                self.assertEqual(
                    calls, [{"program": "claude", "host": "claude", "args": args, "route": route}]
                )
                self.assert_resumable("claude", harness, model, effort)

    def test_codex_fresh_and_resume_preserve_account_and_status(self):
        for harness, route in (
            ("codex", ""),
            ("codex-team", str(Path.home() / ".codex-team")),
            ("codex-api", str(Path.home() / ".codex-api")),
        ):
            for args, wrapper, checks in (
                (["resume the build"], WRAPPER_ARGS.get(harness, []), []),
                (
                    ["resume", UUID, "-m", "astra-cyber-preview", "two words"],
                    RESUME_ARGS.get(harness, []),
                    CHECKS["codex"],
                ),
            ):
                with self.subTest(harness=harness, args=args):
                    result, calls = self.launch(
                        harness, *args, changes={"RR_TEST_AGENT_STATUS": "7"}
                    )
                    self.assertEqual(result.returncode, 7, result.stderr)
                    self.assertEqual(
                        calls,
                        [
                            *checks,
                            {
                                "program": "codex",
                                "host": "codex",
                                "args": ["--no-daemon", *wrapper, *args],
                                "route": route,
                            },
                        ],
                    )
                    # Codex restores both itself, so the record names neither.
                    self.assert_resumable("codex", harness, "_", "_")

    def test_codex_api_leaves_a_chosen_or_saved_model_alone(self):
        # Codex exits 2 when --model is given twice.
        for args in (
            ["-m", "astra"],
            ["--model", "astra"],
            ["--model=astra"],
            ["resume", UUID],
            ["fork", UUID],
        ):
            with self.subTest(args=args):
                result, calls = self.launch("codex-api", *args)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(
                    calls[-1]["args"], ["--no-daemon", *RESUME_ARGS["codex-api"], *args]
                )

    def test_agy_fresh_and_resume_own_the_pane(self):
        for args, model, checks in (
            ([], "_", []),
            (
                ["--conversation", UUID, "--model", "gemini-4-neon-high"],
                "gemini-4-neon-high",
                CHECKS["agy"],
            ),
        ):
            with self.subTest(args=args):
                result, calls = self.launch("agy", *args, changes={"RR_TEST_AGENT_STATUS": "7"})
                self.assertEqual(result.returncode, 7, result.stderr)
                self.assertEqual(calls, [*checks, {"program": "agy", "host": "agy", "args": args}])
                self.assert_resumable("agy", "agy", model, "_")

    def test_resume_waits_once_for_the_network(self):
        # Without a network agy stays at its sign-in screen and Codex exits.
        for host, command, args in (
            (
                "agy",
                ["rexurrect-launch", "resume", "agy", "agy", UUID, "_", "_"],
                ["--conversation", UUID],
            ),
            ("codex", ["codex", "resume", UUID], ["--no-daemon", "resume", UUID]),
        ):
            with self.subTest(command=command):
                result, calls = self.launch(*command, changes={"RR_TEST_OFFLINE": "1"})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stderr.count(f"{host} starts when the network is up"), 1)
                self.assertEqual(calls[:-1], CHECKS[host] * 2)
                self.assertEqual(calls[-1]["args"], args)
                self.assert_resumable(host, host, "_", "_")

    def test_rex_resumes_through_the_account_wrapper(self):
        home = Path.home()
        resume = [str(self.bin / "rexurrect-launch"), "resume"]
        # Only fish defines the wrappers, whichever shell you log in with.
        for shell, host, command, model, effort, route, args in (
            (
                FISH,
                "claude",
                "claude-team",
                "claude-mythos-5-2",
                "high",
                str(home / ".claude-team"),
                ["--resume", UUID, "--model", "claude-mythos-5-2", "--effort", "high"],
            ),
            # A record from an older launcher names both; Codex must get neither.
            (
                "/bin/zsh",
                "codex",
                "codex-team",
                "astra",
                "high",
                str(home / ".codex-team"),
                ["--no-daemon", *WRAPPER_ARGS["codex-team"], "resume", UUID],
            ),
        ):
            with self.subTest(command=command, shell=shell):
                result, calls = self.run_command(
                    [*resume, host, command, UUID, model, effort], changes={"SHELL": shell}
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(
                    calls,
                    [
                        *CHECKS.get(host, []),
                        {"program": host, "host": host, "args": args, "route": route},
                    ],
                )
                self.assert_resumable(host, command, model, effort)
        result, calls = self.run_command([*resume, "vim", "vim", "x", "_", "_"])
        self.assertEqual((result.returncode, calls), (2, []), result.stderr)

    def test_codex_in_a_linked_worktree_can_write_its_git_metadata(self):
        repo = (self.scratch / "repo").resolve()
        lane = (self.scratch / "lane").resolve()
        for command in (
            ["git", "init", "-q", str(repo)],
            ["git", "-C", str(repo), "-c", "user.name=t", "-c", "user.email=t@example.com",
             "commit", "-q", "--allow-empty", "--no-gpg-sign", "-m", "root"],
            ["git", "-C", str(repo), "worktree", "add", "-q", "-b", "lane", str(lane)],
        ):
            subprocess.run(command, check=True, capture_output=True)
        grants = ["--add-dir", str(repo / ".git"), "--add-dir", str(repo / ".git/worktrees/lane")]
        for harness, args, expected in (
            # Codex refuses --add-dir on resume and fork; a resume keeps its saved roots.
            ("codex", ["resume", UUID], ["--no-daemon", "resume", UUID]),
            (
                "codex-team",
                ["-m", "astra", "resume", UUID],
                ["--no-daemon", *WRAPPER_ARGS["codex-team"], "-m", "astra", "resume", UUID],
            ),
            ("codex", ["fork", UUID], ["--no-daemon", "fork", UUID]),
            ("codex-api", [], ["--no-daemon", *grants, *WRAPPER_ARGS["codex-api"]]),
            ("codex", ["mcp", "list"], ["--no-daemon", "mcp", "list"]),
        ):
            with self.subTest(harness=harness, args=args):
                result, calls = self.launch(harness, *args, cwd=lane)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(calls[-1]["args"], expected)
        result, calls = self.launch("codex", cwd=repo)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls[0]["args"], ["--no-daemon"])
        # The grant follows the directory Codex opens, not the launcher's own.
        for selector in (["-C", str(lane)], [f"--cd={lane}"]):
            with self.subTest(selector=selector):
                result, calls = self.launch("codex", *selector, cwd=repo)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(calls[0]["args"], ["--no-daemon", *grants, *selector])
        result, calls = self.launch("codex", "-C", str(repo), cwd=lane)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls[0]["args"], ["--no-daemon", "-C", str(repo)])
        # A resume in a linked worktree keeps the GitHub token.
        token = "github_pat_11ABC_def456"
        result, calls = self.launch(
            "codex", "resume", UUID, cwd=lane, changes={"USER": "tester", "RR_TEST_GH_TOKEN": token}
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls[-1]["args"][:2], ["--no-daemon", "-c"])
        self.assertNotIn("--add-dir", calls[-1]["args"])
        self.assertIn(f'shell_environment_policy.set.GH_TOKEN="{token}"', calls[-1]["args"])

    def test_codex_sessions_receive_the_dedicated_github_token(self):
        token = "github_pat_11ABC_def456"
        overrides = [
            "-c",
            f'shell_environment_policy.set.GH_TOKEN="{token}"',
            "-c",
            f"shell_environment_policy.set.GH_CONFIG_DIR='{Path.home()}/.config/gh-claude'",
        ]
        for harness, args, expected, changes in (
            ("codex", ["resume", UUID], ["--no-daemon", *overrides, "resume", UUID], {}),
            ("codex-team", [], ["--no-daemon", *overrides, *WRAPPER_ARGS["codex-team"]], {}),
            # A nested launch runs plainly but its shells still need gh.
            ("codex", ["exec", "hi"], [*overrides, "exec", "hi"], {"CLAUDECODE": "1"}),
            # Management subcommands open no workspace and run no agent shell.
            ("codex", ["mcp", "list"], ["--no-daemon", "mcp", "list"], {}),
        ):
            with self.subTest(harness=harness, args=args):
                result, calls = self.launch(
                    harness, *args, changes={"USER": "tester", "RR_TEST_GH_TOKEN": token} | changes
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(calls[-1]["args"], expected)
                self.assertEqual(result.stderr, "")
        # A missing or malformed Keychain value never reaches the command line.
        for stored, reason in (("", "no claude-gh-token"), ('x" y', "not a GitHub token")):
            with self.subTest(stored=stored):
                result, calls = self.launch(
                    "codex", changes={"USER": "tester", "RR_TEST_GH_TOKEN": stored}
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(calls[0]["args"], ["--no-daemon"])
                self.assertIn(reason, result.stderr)

    def test_other_launches_leave_the_pane_alone(self):
        for harness in ("claude", "claude-ddb", "claude-team", "codex", "codex-team", "agy"):
            for changes in (
                {"CLAUDECODE": "1"},
                {"CODEX_THREAD_ID": UUID},
                # agy sets this in its tool shells.
                {"ANTIGRAVITY_CONVERSATION_ID": UUID},
                {"RR_HOST": ""},
                {"RR_HOST": "claude"},
                # Outside a Rex pane, and without a terminal.
                {"REX_BLOCK": ""},
                {"RR_TEST_TTY": ""},
            ):
                with self.subTest(harness=harness, changes=changes):
                    result, calls = self.launch(harness, "two words", changes=changes)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(len(calls), 1)
                    self.assertEqual(
                        calls[0]["args"], [*WRAPPER_ARGS.get(harness, []), "two words"]
                    )
                    self.assertEqual(calls[0]["host"], "")
                    self.assertIsNone(self.reported())

    def test_manual_accounts_keep_their_route_and_leave_the_pane_alone(self):
        for harness, changes, route in (
            (
                "claude",
                {
                    "CLAUDE_CONFIG_DIR": "/private/tmp/custom-claude",
                    "RR_HOST": "claude",
                    # This route skips the launcher, which would drop the terminal's token.
                    "OSC7577_TOKEN": "",
                },
                "/private/tmp/custom-claude",
            ),
            (
                "codex",
                {"CODEX_HOME": "/private/tmp/custom-codex"},
                "/private/tmp/custom-codex",
            ),
        ):
            with self.subTest(harness=harness):
                result, calls = self.launch(harness, "--help", changes=changes)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(len(calls), 1)
                self.assertEqual(calls[0]["route"], route)
                self.assertEqual(calls[0]["host"], "")
                self.assertIsNone(self.reported())


if __name__ == "__main__":
    unittest.main()
