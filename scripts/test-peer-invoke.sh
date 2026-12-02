#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
peer_invoke="$repo_root/plugins/harness-engineering-skills/skills/review-loop/scripts/peer-invoke.sh"

python3 - "$peer_invoke" <<'PY'
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

PEER_INVOKE = sys.argv.pop(1)
PROMPT = "first line\nsecond line\n"

FAKE_CODEX = """
import json
import os
import pathlib
import sys
import time
import tomllib

args = sys.argv[1:]
assert args[0] == "exec" and args[-1] == "-"
if args[1] == "resume":
    assert args[-2] == "fixture-session"
pathlib.Path("codex-invoked").touch()
prompt = sys.stdin.read()
if not prompt:
    sys.exit("No prompt provided via stdin.")
mode = os.environ["FAKE_CODEX_MODE"]
if mode == "fail":
    sys.exit(42)
if mode == "sleep":
    time.sleep(10)
config = pathlib.Path(os.environ["CODEX_HOME"]) / "config.toml"
data = tomllib.loads(config.read_text())
out = pathlib.Path(args[args.index("--output-last-message") + 1])
out.write_text(json.dumps({"prompt": prompt, "config": data}))
print("session id: fixture-session")
"""


class PeerInvokeTest(unittest.TestCase):
    def setUp(self):
        workdir = tempfile.TemporaryDirectory()
        self.addCleanup(workdir.cleanup)
        self.root = pathlib.Path(workdir.name).resolve()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for tool in ("awk", "bash", "cat", "dirname", "env", "ln", "mkdir", "mktemp", "rm", "sleep"):
            (self.bin / tool).symlink_to(shutil.which(tool))
        (self.bin / "python3").symlink_to(sys.executable)
        stub = self.bin / "codex"
        stub.write_text(f"#!{sys.executable}\n{FAKE_CODEX}")
        stub.chmod(0o755)
        self.codex_home = self.root / "source-codex"
        self.codex_home.mkdir()
        self.config = self.codex_home / "config.toml"
        self.output = self.root / "output"
        self.session_id = self.root / "session"
        (self.root / "prompt").write_text(PROMPT)

    def invoke(self, *, mode="success", timeout=5, args=()):
        return subprocess.run(
            ["bash", PEER_INVOKE, "--peer", "codex", "--prompt-file", "prompt",
             "--output-file", str(self.output), "--session-id-file", str(self.session_id),
             "--timeout", str(timeout), *args],
            cwd=self.root,
            env={"PATH": str(self.bin), "HOME": str(self.root), "TMPDIR": str(self.root),
                 "CODEX_HOME": str(self.codex_home), "FAKE_CODEX_MODE": mode},
            capture_output=True, text=True, timeout=8,
        )

    def read_output(self, result):
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.session_id.read_text(), "fixture-session\n")
        return json.loads(self.output.read_text())

    def use_timeout_stub(self):
        stub = self.bin / "timeout"
        stub.write_text('#!/bin/bash\nshift\nexec "$@"\n')
        stub.chmod(0o755)

    def test_fallback_passes_fresh_prompt(self):
        self.assertEqual(self.read_output(self.invoke())["prompt"], PROMPT)

    def test_fallback_passes_resume_prompt(self):
        self.assertEqual(self.read_output(self.invoke(args=["--resume-session", "fixture-session"]))["prompt"], PROMPT)

    def test_fallback_preserves_nonzero_exit_status(self):
        result = self.invoke(mode="fail")
        self.assertEqual(result.returncode, 42, result.stderr)

    def test_fallback_reports_timeout(self):
        result = self.invoke(mode="sleep", timeout=1)
        self.assertEqual(result.returncode, 124, result.stderr)
        self.assertIn("Peer review timed out after 1s", result.stderr)

    def test_only_selected_provider_and_minimal_settings_are_copied(self):
        self.use_timeout_stub()
        self.config.write_text("""
model = 'fixture-model'
model_provider = 'fixture.azure'
model_reasoning_effort = 'low'

  [model_providers . "other"]
base_url = 'https://other.invalid'

  [model_providers . "fixture.azure"]
base_url = 'https://service.invalid'
wire_api = 'responses'
env_key = 'FIXTURE_API_KEY'
requires_openai_auth = false

[model_providers."fixture.azure".http_headers]
"X-Fixture" = '中文'

[hooks]
SessionStart = []

[mcp_servers.fixture]
command = 'unexpected-command'

[projects."/unrelated"]
trust_level = 'trusted'
""")
        config = self.read_output(self.invoke())["config"]
        self.assertEqual(config, {
            "model": "fixture-model",
            "model_provider": "fixture.azure",
            "model_reasoning_effort": "low",
            "model_providers": {"fixture.azure": {
                "base_url": "https://service.invalid", "wire_api": "responses",
                "env_key": "FIXTURE_API_KEY", "requires_openai_auth": False,
                "http_headers": {"X-Fixture": "中文"},
            }},
            "projects": {str(self.root): {"trust_level": "trusted"}},
        })

    def test_builtin_selection_without_provider_table(self):
        self.use_timeout_stub()
        self.config.write_text("model_provider = 'openai'\n[model_providers.other]\nname = 'Other'\n")
        config = self.read_output(self.invoke())["config"]
        self.assertEqual(config["model_provider"], "openai")
        self.assertNotIn("model_providers", config)

    def test_malformed_config_stops_before_codex_runs(self):
        self.use_timeout_stub()
        self.config.write_text('model_provider = "fixture"\nsecret = UNPRINTABLE_FIXTURE\n')
        result = self.invoke()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Cannot parse Codex config", result.stderr)
        self.assertNotIn("UNPRINTABLE_FIXTURE", result.stderr)
        self.assertFalse((self.root / "codex-invoked").exists())


unittest.main(verbosity=2)
PY
