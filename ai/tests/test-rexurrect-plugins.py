#!/usr/bin/env python3
"""Test six-profile plugin installation without agent accounts or network."""

import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROFILES = ("claude", "claude-ddb", "claude-team", "codex", "codex-team", "codex-api")
READY = {
    "source": "blacktop/rexurrect",
    "installed": True,
    "enabled": True,
    "version": "0.4.0",
}

STUB = r"""#!/usr/bin/python3
import json, os, shutil, sys
from pathlib import Path
tool = Path(sys.argv[0]).name
args = [a for a in sys.argv[1:] if a != "--json"]
if tool == "rex" and args == ["version"]:
    print("rex test")
    sys.exit(0)
if tool == "rexurrect":
    if args == ["version"]:
        print("rexurrect 0.3.3")
    elif args in (["receipt", "set", "--help"], ["receipt", "clear", "--help"]):
        flags = ["command", "call-timeout", "lock-timeout"] + (["host"] if args[1] == "set" else [])
        for flag in flags:
            if os.environ.get("TEST_MISSING_FLAG") != args[1] + ":" + flag:
                print("  -" + flag + " string")
        if args[1] == "set":
            hosts = "codex, claude, omp, or agy" if os.environ.get("TEST_AGY_HOST") else "codex, claude, or omp"
            print("    \tagent type: " + hosts)
    else:
        sys.exit("unexpected runtime command: " + repr(args))
    sys.exit(0)
if tool == "codex" and args == ["--help"]:
    print("--model" if os.environ.get("TEST_OLD_CODEX") else "--no-daemon")
    sys.exit(0)
if tool == "agy":
    # agy keeps plugins under $HOME and installs a directory by copying it.
    profile = Path(os.environ["HOME"]) / ".gemini"
else:
    profile = Path(os.environ["CLAUDE_CONFIG_DIR" if tool == "claude" else "CODEX_HOME"])
assert profile.parent == Path(os.environ["TEST_PROFILE_ROOT"])
path = profile / "test-state.json"
state = json.loads(path.read_text()) if path.exists() else {}
agy_copy = profile / "config/plugins/rexurrect"
if tool == "agy" and args == ["plugin", "list"]:
    entry = {"name": "rexurrect", "enabled": state.get("enabled", True), "path": str(agy_copy)}
    print(json.dumps([entry] if agy_copy.exists() else []))
elif tool == "agy" and args[:2] == ["plugin", "install"] and len(args) == 3:
    shutil.rmtree(agy_copy, ignore_errors=True)
    shutil.copytree(args[2], agy_copy)
    state["enabled"] = True
elif tool == "agy" and args == ["plugin", "enable", "rexurrect"]:
    assert agy_copy.exists()
    state["enabled"] = True
elif args == ["plugin", "marketplace", "list"]:
    source = state.get("source")
    entry = ({"name":"rexurrect","source":"github","repo":source} if tool == "claude" else
             {"name":"rexurrect","marketplaceSource":{"sourceType":"git","source":"https://github.com/"+str(source)+".git"}})
    entries = [entry] if source else []
    print(json.dumps(entries if tool == "claude" else {"marketplaces":entries}))
elif args[:2] == ["plugin", "list"]:
    entry = ({"id":"rexurrect@rexurrect","scope":"user","enabled":state.get("enabled", True)} if tool == "claude" else
             {"pluginId":"rexurrect@rexurrect","enabled":state.get("enabled", True)})
    entry["version"] = state.get("version", "0.4.0")
    entries = [entry] if state.get("installed") else []
    print(json.dumps(entries if tool == "claude" else {"installed":entries}))
elif args == ["plugin", "marketplace", "add", "blacktop/rexurrect"]:
    state["source"] = "blacktop/rexurrect"
elif args in (["plugin", "marketplace", "update", "rexurrect"],
              ["plugin", "marketplace", "upgrade", "rexurrect"]):
    pass
elif args in (["plugin", "install", "rexurrect@rexurrect", "--scope", "user"],
              ["plugin", "add", "rexurrect@rexurrect"]):
    if profile.name == os.environ.get("TEST_FAIL_PROFILE"):
        sys.exit(37)
    state.update(installed=True, enabled=True, version=os.environ.get("TEST_PUBLISHED", "0.4.0"))
elif args == ["plugin", "update", "rexurrect@rexurrect", "--scope", "user"]:
    assert tool == "claude" and state.get("installed")
    state["version"] = os.environ.get("TEST_PUBLISHED", "0.4.0")
elif args == ["plugin", "enable", "rexurrect@rexurrect", "--scope", "user"]:
    assert tool == "claude" and state.get("installed")
    state["enabled"] = True
else:
    sys.exit("unexpected plugin command: " + repr(args))
if any(word in args for word in ("add", "install", "enable", "update", "upgrade")):
    path.write_text(json.dumps(state))
    with open(os.environ["TEST_CALLS"], "a") as stream:
        stream.write(json.dumps([profile.name, args]) + "\n")
"""


class PluginInstallTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="rexurrect-plugins-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.profiles = self.root / "profiles"
        for name in PROFILES:
            (self.profiles / ("." + name)).mkdir(parents=True)
        binary_dir = self.root / "bin"
        binary_dir.mkdir()
        for name in ("claude", "codex", "rex", "rexurrect"):
            path = binary_dir / name
            path.write_text(STUB)
            path.chmod(0o755)
        (binary_dir / "jq").symlink_to(shutil.which("jq"))
        self.calls = self.root / "calls"
        self.environment = {
            "PATH": f"{binary_dir}:/usr/bin:/bin",
            "TEST_PROFILE_ROOT": str(self.profiles),
            "TEST_CALLS": str(self.calls),
        }

    def state(self, profile):
        return self.profiles / ("." + profile) / "test-state.json"

    def install(self, changes=None):
        return subprocess.run(
            ["sh", str(ROOT / "ai/setup-rexurrect.sh"), str(self.profiles)],
            env=self.environment | (changes or {}),
            text=True,
            capture_output=True,
            timeout=20,
            check=False,
        )

    def test_all_profiles_and_idempotency(self):
        for profile in ("claude", "codex"):
            self.state(profile).write_text(json.dumps(READY))
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls.read_bytes()
        self.assertEqual(len(calls.splitlines()), 8)
        for profile in PROFILES:
            self.assertEqual(json.loads(self.state(profile).read_text()), READY)
        launcher = self.profiles / ".local/bin/rexurrect-launch"
        self.assertEqual(
            launcher.read_bytes(), (ROOT / "ai/rexurrect-launch").read_bytes()
        )
        self.assertTrue(launcher.stat().st_mode & 0o111)
        before = launcher.stat().st_mtime_ns
        again = self.install()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(self.calls.read_bytes(), calls)
        self.assertEqual(launcher.stat().st_mtime_ns, before)

    def test_ai_setup_finds_a_new_rex_link(self):
        local_bin = self.profiles / ".local/bin"
        local_bin.mkdir(parents=True)
        (self.root / "bin/rex").rename(local_bin / "rex")
        setup = (ROOT / "ai/setup.sh").read_text()
        block = setup.split("# Portable agent lifecycle integration,", 1)[1].split(
            "# Install Claude Code plugin marketplaces", 1
        )[0]
        block = block.split("\n", 1)[1].replace("$HOME/.local/bin", str(local_bin))
        block = block.replace(
            '"$SCRIPT_DIR/install-rexurrect-launch.sh"',
            '"$SCRIPT_DIR/install-rexurrect-launch.sh" "$TEST_PROFILE_ROOT"',
        ).replace(
            '"$SCRIPT_DIR/setup-rexurrect.sh"',
            '"$SCRIPT_DIR/setup-rexurrect.sh" "$TEST_PROFILE_ROOT"',
        )
        result = subprocess.run(
            ["sh", "-eu"],
            input='warn() { printf "%s\\n" "$*" >&2; }\n' + block,
            env=self.environment | {"SCRIPT_DIR": str(ROOT / "ai")},
            text=True,
            capture_output=True,
            timeout=20,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        for profile in PROFILES:
            self.assertEqual(json.loads(self.state(profile).read_text()), READY)

    def test_marketplace_collision_is_preserved(self):
        foreign = {"source": "someone/else", "installed": True}
        self.state("claude").write_text(json.dumps(foreign))
        result = self.install()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("different source", result.stderr)
        self.assertEqual(json.loads(self.state("claude").read_text()), foreign)
        self.assertFalse(self.calls.exists())

    def test_disabled_claude_plugin_is_enabled_without_reinstalling(self):
        for profile in PROFILES:
            self.state(profile).write_text(json.dumps(READY))
        self.state("claude").write_text(json.dumps(READY | {"enabled": False}))
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(self.state("claude").read_text()), READY)
        self.assertEqual(
            [json.loads(line) for line in self.calls.read_text().splitlines()],
            [
                [
                    ".claude",
                    ["plugin", "enable", "rexurrect@rexurrect", "--scope", "user"],
                ]
            ],
        )

    def test_missing_cli_does_not_block_other_profiles(self):
        for tool in ("claude", "codex"):
            with self.subTest(tool=tool):
                for name in PROFILES:
                    self.state(name).unlink(missing_ok=True)
                binary = self.root / "bin" / tool
                hidden = binary.with_suffix(".disabled")
                binary.rename(hidden)
                try:
                    result = self.install()
                finally:
                    hidden.rename(binary)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(tool + " CLI not found", result.stderr)
                for name in PROFILES:
                    if name.startswith(tool):
                        self.assertFalse(self.state(name).exists())
                    else:
                        self.assertEqual(
                            json.loads(self.state(name).read_text()), READY
                        )

    def test_install_failure_stops_other_profiles(self):
        result = self.install({"TEST_FAIL_PROFILE": ".claude"})
        self.assertEqual(result.returncode, 37)
        self.assertEqual(
            json.loads(self.state("claude").read_text()),
            {"source": "blacktop/rexurrect"},
        )
        self.assertFalse(any(self.state(profile).exists() for profile in PROFILES[1:]))

    def test_custom_launcher_is_preserved(self):
        custom = self.root / "custom-launcher"
        custom.write_text("custom executable selection\n")
        launcher = self.profiles / ".local/bin/rexurrect-launch"
        launcher.parent.mkdir(parents=True)
        for symlink in (False, True):
            with self.subTest(symlink=symlink):
                if symlink:
                    launcher.symlink_to(custom)
                else:
                    launcher.write_bytes(custom.read_bytes())
                result = self.install()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Kept custom rexurrect-launch", result.stderr)
                self.assertEqual(launcher.read_bytes(), custom.read_bytes())
                launcher.unlink()

    def test_an_older_published_plugin_leaves_the_launcher_alone(self):
        launcher = self.profiles / ".local/bin/rexurrect-launch"
        older = READY | {"version": "0.3.9"}
        for tool in ("claude", "codex"):
            with self.subTest(tool=tool):
                for name in PROFILES:
                    state = older if name.startswith(tool) else READY
                    self.state(name).write_text(json.dumps(state))
                result = self.install({"TEST_PUBLISHED": "0.3.9"})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("plugin 0.4.0 or newer is not enabled", result.stderr)
                self.assertFalse(launcher.exists())
        # Once 0.4.0 is out, the same command updates the plugins, then the launcher.
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(launcher.exists())

    def test_incompatible_runtime_changes_no_profiles(self):
        for changes in (
            {"TEST_MISSING_FLAG": "set:host"},
            {"TEST_MISSING_FLAG": "set:command"},
            {"TEST_MISSING_FLAG": "clear:command"},
            {"TEST_MISSING_FLAG": "clear:lock-timeout"},
            {"TEST_OLD_CODEX": "1"},
        ):
            with self.subTest(changes=changes):
                result = self.install(changes)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(self.calls.exists())
                self.assertFalse(any(self.state(name).exists() for name in PROFILES))
        binary = self.root / "bin/rexurrect"
        binary.unlink()
        result = self.install()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("requires rexurrect", result.stderr)
        self.assertFalse(self.calls.exists())

    def agy_setup(self):
        """Put agy on PATH and give it a checkout that carries the agy package."""
        stub = self.root / "bin/agy"
        stub.write_text(STUB)
        stub.chmod(0o755)
        checkout = self.root / "rexurrect"
        plugin = checkout / "plugins/rexurrect"
        (plugin / ".antigravity-plugin").mkdir(parents=True)
        (plugin / ".antigravity-plugin/plugin.json").write_text(
            '{"name": "rexurrect", "version": "0.3.0"}'
        )
        (plugin / "hooks.json").write_text("{}")
        # Only agy is under test; the Claude and Codex loops skip absent profiles.
        for name in PROFILES:
            (self.profiles / ("." + name)).rmdir()
        return plugin, {"REXURRECT_CHECKOUT": str(checkout), "TEST_AGY_HOST": "1"}

    def agy_calls(self):
        if not self.calls.exists():
            return []
        return [json.loads(line)[1] for line in self.calls.read_text().splitlines()]

    def test_agy_plugin_follows_the_checkout(self):
        plugin, changes = self.agy_setup()
        install = ["plugin", "install", str(plugin)]
        result = self.install(changes)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("agy: rexurrect plugin installed and enabled", result.stdout)
        self.assertEqual(self.agy_calls(), [install])
        # An unchanged checkout installs nothing; a changed one is copied again.
        self.assertEqual(self.install(changes).returncode, 0)
        self.assertEqual(self.agy_calls(), [install])
        (plugin / "hooks.json").write_text('{"hooks": {}}')
        self.assertEqual(self.install(changes).returncode, 0)
        self.assertEqual(self.agy_calls(), [install, install])
        # A disabled copy that still matches is enabled, not reinstalled.
        state = self.profiles / ".gemini/test-state.json"
        state.write_text(json.dumps({"enabled": False}))
        result = self.install(changes)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.agy_calls(), [install, install, ["plugin", "enable", "rexurrect"]]
        )

    def test_agy_waits_for_its_cli_and_checkout(self):
        plugin, changes = self.agy_setup()
        result = self.install(changes | {"TEST_AGY_HOST": ""})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("this rexurrect cannot resume agy", result.stderr)
        # A checkout from before plugin 0.3.0 has no agy package.
        (plugin / ".antigravity-plugin/plugin.json").unlink()
        result = self.install(changes)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("no rexurrect agy plugin", result.stderr)
        self.assertEqual(self.agy_calls(), [])

    def test_legacy_plugins_are_upgraded(self):
        for profile in PROFILES:
            self.state(profile).write_text(json.dumps(READY | {"version": "0.1.0"}))
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        for profile in PROFILES:
            self.assertEqual(json.loads(self.state(profile).read_text()), READY)


if __name__ == "__main__":
    unittest.main()
