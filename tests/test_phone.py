"""dev/bin/phone with a fake adb and tailscale: python3 -m unittest discover -s tests"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

PHONE = Path(__file__).resolve().parent.parent / "dev/bin/phone"

ADB = r"""#!/usr/bin/env bash
echo "$*" >>"$FAKE/calls"
case $1 in
  pair)
    if [[ $2 == 100.64.0.7:4000 && $3 == 123456 ]]; then
      echo "Successfully paired to $2 [guid=adb-TEST-abc]"
    else
      echo "error: protocol fault (couldn't read status message): Success" >&2; exit 1
    fi ;;
  mdns) cat "$FAKE/mdns" 2>/dev/null ;;
  connect)
    if [[ -f $FAKE/flaky ]]; then rm "$FAKE/flaky"; echo "failed to connect to $2"; exit 0; fi
    echo "$2" >"$FAKE/connected"
    [[ $2 == "$(cat "$FAKE/up")" ]] || echo "failed to connect to '$2': $(cat "$FAKE/error" 2>/dev/null)" ;;
  -s)
    case $3 in
      get-state) [[ $2 == "$(cat "$FAKE/up")" && $2 == "$(cat "$FAKE/connected" 2>/dev/null)" ]] && echo device ;;
      shell)
        case "$*" in
          *resolve-activity*com.example.app*) printf 'priority=0\r\ncom.example.app/.Main\r\n' ;;
          *resolve-activity*) echo "No activity found" ;;
        esac ;;
    esac ;;
esac
"""
# Knows one device by name; never resolves through DNS.
TAILSCALE = """#!/usr/bin/env bash
[[ $1 == ip && $3 == my-phone ]] && { echo 100.64.0.7; exit 0; }
[[ $1 == ip ]] && exit 1
exit 0
"""


class PhoneTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        for name, body in (("adb", ADB), ("tailscale", TAILSCALE)):
            f = self.dir / "bin" / name
            f.parent.mkdir(exist_ok=True)
            f.write_text(body)
            f.chmod(0o755)
        self.conf = self.dir / "homelab-dev/phone.conf"
        self.up("5000")

    def up(self, port):
        (self.dir / "up").write_text(f"100.64.0.7:{port}\n")

    def announce(self, *rows):
        lines = [f"{i}\t_adb-tls-{kind}._tcp\t192.168.1.9:{port}" for i, kind, port in rows]
        (self.dir / "mdns").write_text("List of discovered mdns services\n" + "\n".join(lines) + "\n")

    def save(self, host="100.64.0.7", port="5000", guid=""):
        self.conf.parent.mkdir(exist_ok=True)
        self.conf.write_text(f"PHONE_HOST={host}\nPHONE_PORT={port}\nPHONE_GUID={guid}\n")

    def phone(self, *args, stdin=""):
        env = {**os.environ, "FAKE": str(self.dir), "XDG_CONFIG_HOME": str(self.dir),
               "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}"}
        return subprocess.run([PHONE, *args], input=stdin, env=env, text=True, capture_output=True, timeout=30)

    def test_pair_by_name_uses_the_tailscale_address(self):
        r = self.phone("pair", "my-phone", "4000", "123456", "5000")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("Connected to 100.64.0.7:5000", r.stdout)
        self.assertIn("PHONE_HOST=100.64.0.7", self.conf.read_text())

    def test_pair_accepts_the_full_name(self):
        r = self.phone("pair", "my-phone.example.ts.net", "4000", "123456", "5000")
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_pair_finds_both_ports(self):
        self.announce(("adb-TEST-abc", "pairing", 4000), ("adb-TEST-abc", "connect", 5000),
                      ("adb-OTHER-x", "connect", 6000))
        r = self.phone("pair", stdin="my-phone\n\n123456\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("PHONE_PORT=5000", self.conf.read_text())

    def test_pair_failure_says_what_to_check_and_saves_nothing(self):
        r = self.phone("pair", "my-phone", "4000", "000000", "5000")
        self.assertEqual(r.returncode, 1)
        self.assertIn("pairing screen is still open", r.stderr)
        self.assertFalse(self.conf.exists())

    def test_pair_with_missing_arguments(self):
        self.assertEqual(self.phone("pair", "my-phone", "4000").returncode, 64)

    def test_connect_follows_a_changed_port(self):
        self.save(guid="adb-TEST-abc")
        self.up("5001")
        self.announce(("adb-OTHER-x", "connect", 6000), ("adb-TEST-abc", "connect", 5001))
        r = self.phone("connect")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("PHONE_PORT=5001", self.conf.read_text())

    def test_connect_never_takes_another_phone(self):
        self.save(guid="adb-TEST-abc")
        self.up("6000")
        self.announce(("adb-OTHER-x", "connect", 6000))
        self.assertEqual(self.phone("connect").returncode, 1)
        self.assertIn("PHONE_PORT=5000", self.conf.read_text())

    def test_a_refused_port_needs_no_new_pairing(self):
        self.save()
        self.up("5001")
        (self.dir / "error").write_text("Connection refused")
        r = self.phone("status")
        self.assertEqual(r.returncode, 1)
        self.assertIn("refuses port 5000", r.stdout)
        r = self.phone("connect")
        self.assertEqual(r.returncode, 1)
        self.assertIn("don't need to pair again", r.stderr)
        self.assertEqual(self.phone("connect", "5001").returncode, 0)

    def test_a_failed_handshake_is_tried_again(self):
        self.save()
        (self.dir / "flaky").touch()
        self.assertEqual(self.phone("connect").returncode, 0)

    def test_an_unreachable_phone(self):
        self.save()
        self.up("5001")
        (self.dir / "error").write_text("Connection timed out")
        self.assertIn("not reachable", self.phone("status").stdout)
        self.assertIn("Tailscale is on", self.phone("connect").stderr)

    def test_a_saved_name_still_works(self):
        self.save(host="my-phone")
        self.assertEqual(self.phone("env").stdout.strip(), "export ANDROID_SERIAL=100.64.0.7:5000")

    def test_open(self):
        self.save()
        self.assertEqual(self.phone("open", "com.example.app").returncode, 0)
        self.assertIn("am start -W -n com.example.app/.Main", (self.dir / "calls").read_text())
        self.assertEqual(self.phone("open", "com.example.missing").returncode, 1)


if __name__ == "__main__":
    unittest.main()
