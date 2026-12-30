import json
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

from scripts.verify_release import verify

ROOT = Path(__file__).resolve().parents[1]


class Baseline(unittest.TestCase):
    def test_security_files(self):
        for name in ("SECURITY.md", "SETUP.md", ".github/dependabot.yml",
                     ".github/workflows/checks.yml", ".github/workflows/codeql.yml"):
            self.assertTrue((ROOT / name).read_text().strip(), name)

    def test_action_pins_and_runner_policy(self):
        for path in (ROOT / ".github/workflows").glob("*.y*ml"):
            source = path.read_text()
            self.assertNotRegex(source, r"(?i)self-hosted|pull_request_target|write-all")
            for action in re.findall(r"(?m)^\s*(?:-\s*)?uses:\s*(\S+)", source):
                if not action.startswith("./"):
                    self.assertRegex(action.strip("'\""), r"@[a-f0-9]{40}$")

    def test_tracked_files(self):
        names = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().split("\0")
        for name in filter(None, names):
            self.assertNotRegex(name, r"(?i)(^|/)(node_modules/|__pycache__/|\.venv/|\.DS_Store$|secrets\.ya?ml$|\.env(?!\.example$)(\.|$)|id_(rsa|ed25519)$)|\.(pem|key|p12|pfx|dmg)$")
            if name.endswith(".json"):
                json.loads((ROOT / name).read_text())

    def test_download_verification(self):
        with tempfile.TemporaryDirectory() as folder:
            a, b = Path(folder)/"tested", Path(folder)/"download"
            a.write_bytes(b"pulse")
            b.write_bytes(a.read_bytes())
            verify(a, b)
            for data in (b"other", b"pulse!", b"", b"puls"):
                b.write_bytes(data)
                with self.assertRaises(ValueError):
                    verify(a, b)
            with self.assertRaises(ValueError):
                verify(a, a)
            a.write_bytes(b"")
            b.write_bytes(b"")
            with self.assertRaises(ValueError):
                verify(a, b)
