import os
import shlex
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPT_PATH = REPO_ROOT / "src" / "mactool.sh"


def to_bash_path(path: Path) -> str:
    s = str(path)
    if os.name == "nt":
        drive, rest = os.path.splitdrive(s)
        if drive:
            # Check if bash is WSL (/mnt/c/...) vs Git Bash (/c/...)
            probe = subprocess.run(["bash", "-c", "uname -r"], capture_output=True, text=True, timeout=5)
            prefix = "/mnt/" if "microsoft" in probe.stdout.lower() or "wsl" in probe.stdout.lower() else "/"
            return f"{prefix}{drive[0].lower()}" + rest.replace("\\", "/")
    return s


def run_mactool(*args: str, env_overrides: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    if env_overrides:
        exports = " ".join(f"{k}={shlex.quote(v)}" for k, v in env_overrides.items())
        quoted_args = " ".join(shlex.quote(a) for a in args)
        cmd = ["bash", "-c", f"export {exports}; bash src/mactool.sh {quoted_args}"]
    else:
        cmd = ["bash", "src/mactool.sh", *args]
    return subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True, timeout=15)


class TestMacToolX(unittest.TestCase):
    def test_help_and_version(self) -> None:
        res_help = run_mactool("help")
        self.assertEqual(res_help.returncode, 0, res_help.stderr)
        self.assertIn("MacTool-X v0.1.0", res_help.stdout)
        self.assertIn("brew-audit", res_help.stdout)
        self.assertIn("launch-agents", res_help.stdout)

        res_ver = run_mactool("--version")
        self.assertEqual(res_ver.returncode, 0)
        self.assertEqual(res_ver.stdout.strip(), "MacTool-X v0.1.0")

    def test_unknown_subcommand_returns_nonzero(self) -> None:
        res = run_mactool("no-such-cmd")
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("unknown subcommand", res.stderr)

    def test_status(self) -> None:
        res = run_mactool("status")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("=== MacTool-X System Status ===", res.stdout)
        self.assertIn("Host:", res.stdout)
        self.assertIn("Kernel:", res.stdout)

    def test_launch_agents_parses_plist_labels(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            plist = tmp_path / "com.example.agent.plist"
            plist.write_text(
                '<?xml version="1.0" encoding="UTF-8"?>\n'
                '<plist version="1.0">\n'
                "<dict>\n"
                "  <key>Label</key>\n"
                "  <string>com.example.agent</string>\n"
                "</dict>\n"
                "</plist>\n",
                encoding="utf-8",
            )
            res = run_mactool(
                "launch-agents",
                env_overrides={"MACTOOL_LAUNCH_DIRS": to_bash_path(tmp_path)},
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("com.example.agent.plist (Label: com.example.agent)", res.stdout)
            self.assertIn("Total plist entries found: 1", res.stdout)

    def test_brew_audit_with_mock_brew(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = Path(tmp)
            mock_brew = bin_dir / "brew"
            mock_brew.write_text(
                "#!/usr/bin/env bash\n"
                'case "${1:-}" in\n'
                '  --version) echo "Homebrew 4.4.0" ;;\n'
                '  outdated) echo "wget (1.24.5) < 1.25.0" ;;\n'
                '  list) echo "git" ;;\n'
                "esac\n",
                encoding="utf-8",
                newline="\n",
            )
            mock_brew.chmod(0o755)
            path_env = f"{to_bash_path(bin_dir)}:{os.environ.get('PATH', '')}"
            # On Windows, os.environ['PATH'] uses ';' — just keep /usr/bin and bin_dir for bash
            if os.name == "nt":
                bash_dir = to_bash_path(Path(shutil.which("bash") or "bash").parent)
                path_env = f"{to_bash_path(bin_dir)}:{bash_dir}:/usr/bin:/bin"

            res = run_mactool("brew-audit", env_overrides={"PATH": path_env})
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("Homebrew 4.4.0", res.stdout)
            self.assertIn("wget (1.24.5) < 1.25.0", res.stdout)

            res_dry = run_mactool("brew-audit", "--dry-run", env_overrides={"PATH": path_env})
            self.assertEqual(res_dry.returncode, 0, res_dry.stderr)
            self.assertIn("[dry-run] Would run: brew outdated", res_dry.stdout)

    def test_net_info_and_dns_flush_dry_run(self) -> None:
        res_net = run_mactool("net-info")
        self.assertEqual(res_net.returncode, 0, res_net.stderr)
        self.assertIn("=== Network & DNS Info ===", res_net.stdout)

        res_dns = run_mactool("dns-flush", "--dry-run")
        self.assertEqual(res_dns.returncode, 0, res_dns.stderr)
        self.assertIn("[dry-run] Would run: dscacheutil -flushcache", res_dns.stdout)
        self.assertIn("[dry-run] Would run: killall -HUP mDNSResponder", res_dns.stdout)


if __name__ == "__main__":
    unittest.main()
