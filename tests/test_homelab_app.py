"""Tests for bin/homelab-app. Run: python3 -m unittest discover -s tests -v

No network, no systemd, no Docker: programs the command would start are
replaced by a recorder, and downloads come from a local file:// tarball.
"""
import importlib.machinery
import importlib.util
import io
import json
import os
import subprocess
import tarfile
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
_loader = importlib.machinery.SourceFileLoader("homelab_app", str(ROOT / "bin" / "homelab-app"))
_spec = importlib.util.spec_from_loader("homelab_app", _loader)
ha = importlib.util.module_from_spec(_spec)
_loader.exec_module(ha)

GOOD = {
    "name": "orca",
    "description": "Bot runner",
    "source": {"type": "download", "url": "https://example.com/orca-{arch}.tar.gz"},
    "run": {"command": "{dir}/bin/orca serve --port 6768"},
    "web": {"port": 6768},
}


class Validate(unittest.TestCase):
    def test_good(self):
        self.assertEqual(ha.validate(GOOD), [])

    def test_typo_is_caught_with_a_hint(self):
        errs = ha.validate({**GOOD, "runn": {}})
        self.assertTrue(any("unknown setting 'runn'" in e for e in errs))
        errs = ha.validate({**GOOD, "source": {**GOOD["source"], "chksum": "x"}})
        self.assertTrue(any("unknown setting 'chksum'" in e for e in errs))

    def test_wrong_kind(self):
        errs = ha.validate({**GOOD, "web": {"port": "6768"}})
        self.assertTrue(any("port must be a number" in e for e in errs))

    def test_names(self):
        for bad in ("Orca", "-x", "a b", "", "homelab", "dragonfly"):
            self.assertTrue(ha.validate({**GOOD, "name": bad}), bad)

    def test_source_rules(self):
        self.assertTrue(ha.validate({"name": "a", "description": "d"}))  # no source
        self.assertTrue(ha.validate({"name": "a", "source": {"type": "magic"}}))
        both = {"name": "a", "source": {"type": "download", "url": "https://x/y", "repo": "o/r", "asset": "a"}}
        self.assertTrue(ha.validate(both))
        self.assertTrue(ha.validate({"name": "a", "source": {"type": "download", "repo": "o/r"}}))  # no asset
        self.assertTrue(ha.validate({"name": "a", "source": {"type": "download", "url": "http://x/y"}}))  # not https
        self.assertTrue(ha.validate({"name": "a", "source": {"type": "apt", "packages": ["bad name"]}}))
        self.assertEqual(ha.validate({"name": "a", "source": {"type": "mise", "tool": "npm:foo"}}), [])

    def test_compose_rules(self):
        ok = {"name": "a", "source": {"type": "compose", "image": "x/y:1", "port": 80}, "web": {"port": 8081}}
        self.assertEqual(ha.validate(ok), [])
        self.assertTrue(ha.validate({"name": "a", "source": {"type": "compose"}}))
        self.assertTrue(ha.validate({**ok, "run": {"command": "x"}}))
        no_port = {"name": "a", "source": {"type": "compose", "image": "x/y:1"}, "web": {"port": 8081}}
        self.assertTrue(ha.validate(no_port))

    def test_web_needs_run(self):
        spec = {"name": "a", "source": {"type": "download", "url": "https://x/y"}, "web": {"port": 1}}
        self.assertTrue(any("[web] needs [run]" in e for e in ha.validate(spec)))

    def test_memory_and_restart(self):
        self.assertTrue(ha.validate({**GOOD, "run": {"command": "x", "memory_max": "lots"}}))
        self.assertTrue(ha.validate({**GOOD, "run": {"command": "x", "restart": "sometimes"}}))


class Examples(unittest.TestCase):
    def test_shipped_examples_are_valid(self):
        files = sorted((ROOT / "apps" / "examples").glob("*.toml"))
        self.assertTrue(files)
        for f in files:
            with self.subTest(f.name):
                ha.load_spec(f)


class Pieces(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["HOME"] = self.tmp.name
        for k in ("XDG_CONFIG_HOME", "XDG_STATE_HOME", "HOMELAB_APP_SPECS", "HOMELAB_APPS_DIR", "SERVICES_DIR"):
            os.environ.pop(k, None)

    def tearDown(self):
        self.tmp.cleanup()

    def test_placeholders(self):
        out = ha.expand("{dir}/bin {arch} {name} {version}", "orca", "1.2")
        self.assertIn(f"{self.tmp.name}/apps/orca/app/bin", out)
        self.assertTrue(out.endswith("orca 1.2"))
        with self.assertRaises(ha.AppError):
            ha.expand("{nope}", "orca")
        self.assertEqual(ha.expand('{"json": 1}', "orca"), '{"json": 1}')  # not a placeholder

    def test_assets(self):
        assets = [{"name": n} for n in (
            "orca-linux-x64.tar.gz", "orca-linux-arm64.tar.gz", "orca-darwin-arm64.zip",
            "orca-win-x64.exe", "orca-linux-x64.tar.gz.sha256", "orca-server-sha256sums.txt",
            "orca-linux-x86_64.AppImage", "orca_1.0_amd64.deb")]
        names = [a["name"] for a in ha.asset_candidates(assets, "x64")]
        self.assertEqual(names, ["orca-linux-x64.tar.gz", "orca-linux-x86_64.AppImage"])
        names = [a["name"] for a in ha.asset_candidates(assets, "arm64")]
        self.assertEqual(names, ["orca-linux-arm64.tar.gz"])

    def test_templatize(self):
        self.assertEqual(ha.templatize_asset("orca-v1.2.3-linux-x86_64.tar.gz", "v1.2.3"), "orca-*-linux-{arch_gnu}.tar.gz")
        self.assertEqual(ha.templatize_asset("orca-linux-x64.tar.gz", "v9"), "orca-linux-{arch}.tar.gz")
        self.assertEqual(ha.templatize_asset("a_amd64.tar.gz", ""), "a_{arch_deb}.tar.gz")

    def test_guess_source(self):
        g = ha.guess_source
        self.assertEqual(g("stablyai/orca"), ("github", "stablyai/orca"))
        self.assertEqual(g("https://github.com/stablyai/orca/releases"), ("github", "stablyai/orca"))
        self.assertEqual(g("https://example.com/x.tgz"), ("url", "https://example.com/x.tgz"))
        self.assertEqual(g("louislam/uptime-kuma:1"), ("image", "louislam/uptime-kuma:1"))
        self.assertEqual(g("ghcr.io/o/r:1"), ("image", "ghcr.io/o/r:1"))
        self.assertEqual(g("npm:foo"), ("mise", "npm:foo"))
        self.assertEqual(g("apt:htop"), ("apt", "htop"))
        with self.assertRaises(ha.AppError):
            g("???")

    def test_unit(self):
        text = ha.unit_text({**GOOD, "run": {"command": "{dir}/x 50%", "memory_max": "512M"}}, "1")
        self.assertIn("ExecStart=" + f"{self.tmp.name}/apps/orca/app/x 50%%", text)
        self.assertIn("MemoryMax=512M", text)
        self.assertIn("WantedBy=default.target", text)
        self.assertIn(f"EnvironmentFile=-{self.tmp.name}/apps/orca/.env", text)

    def test_env_file_quotes(self):
        text = ha.env_file_text({"A": 'x"y', "B": True, "C": 5})
        self.assertIn('A="x\\"y"', text)
        self.assertIn('B="true"', text)
        with self.assertRaises(ha.AppError):
            ha.env_file_text({"bad name": "x"})

    def test_compose_text(self):
        spec = {"name": "kuma", "source": {"type": "compose", "image": "louislam/uptime-kuma:1", "port": 3001,
                                             "env": {"A": "b"}, "volumes": ["{data_dir}:/app/data"]},
                "web": {"port": 3002}}
        text = ha.compose_text(spec)
        self.assertIn('"127.0.0.1:3002:3001"', text)
        self.assertIn("no-new-privileges:true", text)
        self.assertIn("external: true", text)
        self.assertIn(f"{self.tmp.name}/apps/kuma/data:/app/data", text)

    def test_render_spec_roundtrip(self):
        text = ha.render_spec(GOOD | {"notes": ["a \"quoted\" note"]})
        import tomllib
        back = tomllib.loads(text)
        self.assertEqual(back["source"], GOOD["source"])
        self.assertEqual(back["notes"], ["a \"quoted\" note"])
        self.assertEqual(ha.validate(back), [])

    def test_manifest_fields(self):
        f = ha.manifest_for(GOOD, shared=False)
        self.assertEqual(f["url"], "http://localhost:6768")
        self.assertEqual(f["healthUrl"], "http://127.0.0.1:6768/")
        self.assertEqual(f["unit"], "user:homelab-app-orca.service")
        spec = {"name": "kuma", "source": {"type": "compose", "image": "x", "port": 3001}, "web": {"port": 3002, "health": "api/health"}}
        f = ha.manifest_for(spec, shared=False)
        self.assertEqual(f["healthUrl"], "http://kuma:3001/api/health")
        self.assertEqual(f["network"], "homelab")
        self.assertEqual(f["container"], "kuma")
        self.assertNotIn("path", f)

    def test_manifest_says_how_it_is_shown(self):
        f = ha.manifest_for(GOOD | {"title": "Orca!", "parent": "t3code", "icon": "mdi:fish"}, shared=False, version="v1.4.315")
        self.assertEqual((f["name"], f["parent"], f["icon"], f["version"]), ("Orca!", "t3code", "mdi:fish", "v1.4.315"))
        self.assertTrue(f["path"].endswith("/orca/app"))


class Lifecycle(unittest.TestCase):
    """install → install again → update → remove, with fakes for the system."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        os.environ["HOME"] = str(t / "home")
        for k in ("XDG_CONFIG_HOME", "XDG_STATE_HOME", "HOMELAB_APP_SPECS", "HOMELAB_APPS_DIR", "SERVICES_DIR"):
            os.environ.pop(k, None)
        (t / "home").mkdir()
        self.calls = []
        self.saved = (ha.sh, ha.have, ha.wait_http, ha.tailscale_dns, ha.tailscale_serves)
        self.fake_out = ""
        ha.sh = self.fake_sh
        ha.have = lambda c: False  # no tailscale, no docker
        ha.wait_http = lambda url, seconds=30: True
        # A release tarball: orca-1.0/bin/orca
        self.src = t / "src"
        self.make_tarball(self.src / "orca-linux-x64.tar.gz", "1.0")
        arch = ha.arch_names()[0]
        self.src_pattern = self.src / "orca-linux-{arch}.tar.gz"
        (self.src / f"orca-linux-{arch}.tar.gz").write_bytes((self.src / "orca-linux-x64.tar.gz").read_bytes())
        self.spec_file = t / "orca.toml"
        self.spec_file.write_text(f'''
name = "orca"
description = "Bot runner"
notes = ["Log in with: orca login"]
[source]
type = "download"
url = "file://{self.src}/orca-linux-{{arch}}.tar.gz"
bin = ["bin/orca"]
[run]
command = "{{dir}}/bin/orca serve"
env = {{ PORT = "6768" }}
[web]
port = 6768
''')

    def tearDown(self):
        ha.sh, ha.have, ha.wait_http, ha.tailscale_dns, ha.tailscale_serves = self.saved
        self.tmp.cleanup()

    def make_tarball(self, dest: Path, version: str):
        dest.parent.mkdir(parents=True, exist_ok=True)
        stage = Path(self.tmp.name) / f"stage{version}"
        (stage / "orca-1.0" / "bin").mkdir(parents=True, exist_ok=True)
        exe = stage / "orca-1.0" / "bin" / "orca"
        exe.write_text(f"#!/bin/sh\necho orca {version}\n")
        exe.chmod(0o755)
        with tarfile.open(dest, "w:gz") as tf:
            tf.add(stage / "orca-1.0", arcname="orca-1.0")

    def fake_sh(self, cmd, *, check=True, capture=False, env=None, cwd=None):
        self.calls.append(cmd)
        return subprocess.CompletedProcess(cmd, 0, self.fake_out, "")

    def run_cmd(self, *argv) -> str:
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = ha.main(list(argv))
        self.assertEqual(rc, 0, buf.getvalue())
        return buf.getvalue()

    def systemctl_calls(self):
        return [c[2:] for c in self.calls if c[:2] == ["systemctl", "--user"]]

    def test_full_cycle(self):
        home = Path(os.environ["HOME"])
        out = self.run_cmd("install", str(self.spec_file))
        app = home / "apps" / "orca"
        self.assertTrue((app / "app" / "bin" / "orca").is_file())     # unpacked, top folder removed
        self.assertTrue((app / "data").is_dir())
        link = home / ".local" / "bin" / "orca"
        self.assertTrue(link.is_symlink() and os.access(link, os.X_OK))
        unit = home / ".config" / "systemd" / "user" / "homelab-app-orca.service"
        self.assertIn(f"ExecStart={app}/app/bin/orca serve", unit.read_text())
        self.assertEqual((app / "env").stat().st_mode & 0o777, 0o600)
        self.assertIn('PORT="6768"', (app / "env").read_text())
        manifest = json.loads((home / ".config" / "services.d" / "orca.json").read_text())
        self.assertEqual(manifest["id"], "orca")
        self.assertEqual(manifest["unit"], "user:homelab-app-orca.service")
        self.assertEqual(manifest["healthUrl"], "http://127.0.0.1:6768/")
        self.assertTrue((home / ".config" / "homelab" / "apps" / "orca.toml").is_file())  # adopted
        self.assertIn("Log in with: orca login", out)
        self.assertIn(["enable", "homelab-app-orca.service"], self.systemctl_calls())
        self.assertIn(["restart", "homelab-app-orca.service"], self.systemctl_calls())

        # Run again: nothing to change, so the service is not restarted and nothing is downloaded again.
        self.calls.clear()
        out = self.run_cmd("install", "orca")
        self.assertIn("same file as installed", out)
        self.assertNotIn(["restart", "homelab-app-orca.service"], self.systemctl_calls())
        self.assertIn(["start", "homelab-app-orca.service"], self.systemctl_calls())

        # The publisher ships a new file: update replaces the program and restarts.
        arch = ha.arch_names()[0]
        self.make_tarball(self.src / f"orca-linux-{arch}.tar.gz", "2.0")
        self.calls.clear()
        self.run_cmd("update", "orca")
        self.assertIn("orca 2.0", (app / "app" / "bin" / "orca").read_text())
        self.assertIn(["restart", "homelab-app-orca.service"], self.systemctl_calls())
        self.assertFalse((app / "app.old").exists())

        listing = self.run_cmd("list")
        self.assertIn("orca", listing)

        # Remove keeps data, removes everything it made.
        (app / "data" / "keep.txt").write_text("mine")
        self.calls.clear()
        self.run_cmd("remove", "orca")
        self.assertFalse((app / "app").exists())
        self.assertFalse(link.exists() or link.is_symlink())
        self.assertFalse(unit.exists())
        self.assertFalse((home / ".config" / "services.d" / "orca.json").exists())
        self.assertEqual((app / "data" / "keep.txt").read_text(), "mine")
        self.assertIsNone(ha.load_state("orca"))
        self.assertIn(["disable", "--now", "homelab-app-orca.service"], self.systemctl_calls())
        # The spec stays, so it can come back.
        self.run_cmd("install", "orca")
        self.assertEqual((app / "data" / "keep.txt").read_text(), "mine")
        self.run_cmd("remove", "orca", "--purge")
        self.assertFalse(app.exists())

    def test_checksum_mismatch_installs_nothing(self):
        text = self.spec_file.read_text().replace("bin = [", f'sha256 = "{"0" * 64}"\nbin = [')
        self.spec_file.write_text(text)
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = ha.main(["install", str(self.spec_file)])
        self.assertEqual(rc, 1)
        self.assertIn("checksum mismatch", buf.getvalue())
        self.assertFalse((Path(os.environ["HOME"]) / "apps" / "orca" / "app").exists())

    def test_checksum_ok(self):
        import hashlib
        arch = ha.arch_names()[0]
        digest = hashlib.sha256((self.src / f"orca-linux-{arch}.tar.gz").read_bytes()).hexdigest()
        self.spec_file.write_text(self.spec_file.read_text().replace("bin = [", f'sha256 = "{digest}"\nbin = ['))
        self.assertIn("checksum verified", self.run_cmd("install", str(self.spec_file)))

    def test_name_collision(self):
        home = Path(os.environ["HOME"])
        (home / ".config" / "services.d").mkdir(parents=True)
        (home / ".config" / "services.d" / "orca.json").write_text("{}")
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = ha.main(["install", str(self.spec_file)])
        self.assertEqual(rc, 1)
        self.assertIn("already uses the name", buf.getvalue())

    def test_existing_folder_is_not_touched(self):
        home = Path(os.environ["HOME"])
        (home / "apps" / "orca").mkdir(parents=True)
        (home / "apps" / "orca" / "mine.txt").write_text("x")
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = ha.main(["install", str(self.spec_file)])
        self.assertEqual(rc, 1)
        self.assertTrue((home / "apps" / "orca" / "mine.txt").exists())

    def test_hooks_and_plan(self):
        self.spec_file.write_text(self.spec_file.read_text() + '\n[hooks]\npost_install = ["echo hi {name}"]\n')
        self.run_cmd("install", str(self.spec_file))
        self.assertTrue(any(c[:2] == ["bash", "-c"] and c[2] == "echo hi orca" for c in self.calls))
        plan = self.run_cmd("plan", "orca")
        self.assertIn("Download", plan)
        self.assertIn("service manifest", plan)

    def test_check_command(self):
        self.assertIn("fine", self.run_cmd("check", str(self.spec_file)))
        bad = Path(self.tmp.name) / "bad.toml"
        bad.write_text('name = "x"\n[source]\ntype = "download"\n')
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = ha.main(["check", str(bad)])
        self.assertEqual(rc, 1)

    def test_single_file_appimage(self):
        home = Path(os.environ["HOME"])
        f = self.src / "Tool.AppImage"
        f.write_bytes(b"#!/bin/sh\necho hi\n")
        spec = Path(self.tmp.name) / "tool.toml"
        spec.write_text(f'name = "tool"\n[source]\ntype = "download"\nurl = "file://{f}"\n')
        self.run_cmd("install", str(spec))
        self.assertTrue(os.access(home / "apps" / "tool" / "app" / "Tool.AppImage", os.X_OK))
        self.assertTrue((home / ".local" / "bin" / "Tool.AppImage").is_symlink())
        self.run_cmd("remove", "tool", "--purge")
        self.assertFalse((home / ".local" / "bin" / "Tool.AppImage").is_symlink())

    def test_zip_rejects_escape(self):
        import zipfile
        z = self.src / "evil.zip"
        with zipfile.ZipFile(z, "w") as zf:
            zf.writestr("../../escape.txt", "x")
        spec = Path(self.tmp.name) / "evil.toml"
        spec.write_text(f'name = "evil"\n[source]\ntype = "download"\nurl = "file://{z}"\n')
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = ha.main(["install", str(spec)])
        self.assertEqual(rc, 1)
        self.assertIn("unsafe path", buf.getvalue())

    def test_compose_app(self):
        spec = Path(self.tmp.name) / "kuma.toml"
        spec.write_text('name = "kuma"\n[source]\ntype = "compose"\nimage = "louislam/uptime-kuma:1"\nport = 3001\n'
                        'volumes = ["{data_dir}:/app/data"]\n[web]\nport = 3002\n')
        ha.have = lambda c: c == "docker"
        self.run_cmd("install", str(spec))
        home = Path(os.environ["HOME"])
        self.assertTrue((home / "apps" / "kuma" / "compose.yaml").is_file())
        ups = [c for c in self.calls if c[:2] == ["docker", "compose"] and "up" in c]
        self.assertEqual(len(ups), 1)
        self.assertEqual(json.loads((home / ".config/services.d/kuma.json").read_text())["healthUrl"], "http://kuma:3001/")
        self.calls.clear()
        self.run_cmd("remove", "kuma")
        self.assertTrue(any("down" in c for c in self.calls))
        self.assertFalse((home / "apps" / "kuma" / "compose.yaml").exists())

    def test_tailscale_serves_reads_serve_status(self):
        status = {"Web": {"box.ts.net:6893": {"Handlers": {"/": {"Proxy": "http://127.0.0.1:6893"}}},
                          "box.ts.net:8000": {"Handlers": {"/": {"Proxy": "http://127.0.0.1:9999"}}}}}
        self.fake_out = json.dumps(status)
        self.assertTrue(ha.tailscale_serves(6893))
        self.assertFalse(ha.tailscale_serves(8000))   # that port goes somewhere else
        self.assertFalse(ha.tailscale_serves(7000))
        self.fake_out = "not json"
        self.assertFalse(ha.tailscale_serves(6893))

    def test_already_shared_port_keeps_the_tailscale_url_without_sudo(self):
        ha.have = lambda c: c in ("docker", "tailscale")
        ha.tailscale_dns = lambda: "box.ts.net"
        ha.tailscale_serves = lambda port: True
        spec = Path(self.tmp.name) / "kuma.toml"
        spec.write_text('name = "kuma"\n[source]\ntype = "compose"\nimage = "x/y:1"\nport = 3001\n[web]\nport = 3010\n')
        self.run_cmd("install", str(spec))
        manifest = json.loads((Path(os.environ["HOME"]) / ".config/services.d/kuma.json").read_text())
        self.assertEqual(manifest["url"], "https://box.ts.net:3010")
        self.assertFalse(any(c[:2] == ["sudo", "tailscale"] for c in self.calls))
        self.calls.clear()
        self.run_cmd("remove", "kuma")
        self.assertFalse(any("serve" in c for c in self.calls))   # not ours to switch off

    def test_compose_file_is_kept_with_the_saved_spec(self):
        """Installing from a path, then again by name, must still find the compose file."""
        ha.have = lambda c: c == "docker"
        d = Path(self.tmp.name) / "checkout"
        d.mkdir()
        (d / "mine.compose.yaml").write_text("services:\n  mine:\n    image: busybox\n")
        spec = d / "mine.toml"
        spec.write_text('name = "mine"\n[source]\ntype = "compose"\nfile = "mine.compose.yaml"\n')
        self.run_cmd("install", str(spec))
        saved = Path(os.environ["HOME"]) / ".config" / "homelab" / "apps"
        self.assertTrue((saved / "mine.compose.yaml").is_file())
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = ha.main(["install", "mine"])
        self.assertEqual(rc, 0, buf.getvalue())


if __name__ == "__main__":
    unittest.main()
