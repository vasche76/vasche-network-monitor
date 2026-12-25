"""Offline checks. No devices, external binaries or credentials required."""

import contextlib
import io
import json
import os
from pathlib import Path
import ssl
import stat
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch, Mock

from collectors import common, keenetic, runner, wireguard, xray
from collectors.__main__ import main


ROUTER = {"kind": "keenetic", "slot": "router1", "host": "router.example.invalid"}
TUNNEL = {"kind": "wireguard", "slot": "tunnel", "interface": "wg0"}
SERVER = {"kind": "xray", "slot": "server1", "port": 8080}
SYSTEM = '{"cpuload":0,"memory":"32768/131072","uptime":"314","hostname":"omit-me"}'
STATS = '{"Alloc":"9500000","Uptime":123,"other":"omit-me"}'
AT = 1_800_000_000


class Parsing(unittest.TestCase):
    def test_keenetic_formats(self):
        expected = {"status": "ok", "cpu": 0, "uptime": 314, "ram": 25.0, "ramMB": 33.554}
        for raw in [SYSTEM, '[{"show":{"system":' + SYSTEM + '}}]',
                    "  cpuload: 0\n memory: 32768 / 131072\nuptime: 314\nname: omit-me",
                    "cpuload: 0\nmemtotal: 131072\nmemfree: 81920\nmembuffers: 8192\n"
                    "memcache: 8192\nuptime: 314"]:
            self.assertEqual(keenetic.parse(raw), expected)

    def test_keenetic_invalid(self):
        for raw in ["{}", "[]", "cpuload: 12\nuptime: 1", SYSTEM.replace("32768", "999999"),
                    SYSTEM.replace("131072", "0"), SYSTEM.replace(":0,", ":true,"),
                    SYSTEM.replace(":0,", ":101,"), SYSTEM.replace("314", "-1"),
                    SYSTEM.replace(":0,", ':0,"cpuload":5,'), SYSTEM.replace(":0,", ":NaN,")]:
            with self.subTest(raw=raw), self.assertRaises((KeyError, ValueError)):
                keenetic.parse(raw)

    def test_wireguard_aggregation(self):
        result = wireguard.parse("p1\t1799999985\np2\t1799999820\n",
                                 "p2\t2500\t7900\np1\t1000\t100\n", AT)
        self.assertEqual(result, {"status": "ok", "handshake": 180, "rxKB": 3.5, "txKB": 8})
        old = wireguard.parse("p1\t1799999819", "p1\t1\t0", AT)
        self.assertEqual(old["status"], "warning")
        self.assertEqual(old["handshake"], 181)

    def test_wireguard_never(self):
        result = wireguard.parse("a\t0\nb\t1799999999", "b\t5\t7\na\t0\t0", AT)
        self.assertEqual(result["status"], "warning")
        self.assertNotIn("handshake", result)

    def test_wireguard_invalid(self):
        for stamps, counts in [("", ""), ("a\t1", "b\t0\t0"), ("a\t1\na\t2", "a\t0\t0"),
                               ("a\t1", "a\t2\t3\na\t4\t5"), ("a\t1", "a\t-1\t0"),
                               ("a\t1800000001", "a\t0\t0"), ("a\t1", "a\t1"),
                               ("a\t1", "a\t1000000000000001\t0")]:
            with self.subTest(stamps=stamps), self.assertRaises(ValueError):
                wireguard.parse(stamps, counts, AT)

    def test_xray_heap_and_uptime(self):
        for raw in [STATS, '{"alloc":9500000,"uptime":"123","TotalAlloc":"987654321"}']:
            self.assertEqual(xray.parse(raw), {"uptime": 123, "ramMB": 9.5,
                                               "status": "ok", "service": "Xray API"})

    def test_xray_invalid(self):
        for raw in ["{}", "[]", '{"Uptime":1}', '{"Alloc":3}', '{"Alloc":0,"Uptime":1}',
                    STATS.replace("123", "true"), STATS.replace("123", "2147483648"),
                    STATS.replace("123", "Infinity"), STATS.replace("123", '3,"uptime":1')]:
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                xray.parse(raw)


class Transports(unittest.TestCase):
    def test_keenetic_fixed_endpoint(self):
        with patch.dict(os.environ, {"VNM_ROUTER1_TOKEN": "sample-only"}, clear=True), \
                patch("collectors.keenetic.http.client.HTTPSConnection") as https:
            conn = https.return_value
            response = conn.getresponse.return_value
            response.status = 200
            response.read.return_value = SYSTEM.encode()
            value = keenetic.collect(ROUTER, Path.cwd())
            self.assertEqual(value["cpu"], 0)
            self.assertEqual(https.call_args.args, (ROUTER["host"], 443))
            context = https.call_args.kwargs["context"]
            self.assertTrue(context.check_hostname)
            self.assertEqual(context.verify_mode, ssl.CERT_REQUIRED)
            conn.request.assert_called_once_with("GET", "/rci/show/system",
                headers={"X-NDMA-TKN": "sample-only", "Accept": "application/json"})
            conn.close.assert_called_once()
            self.assertNotIn("sample-only", str(value))

    def test_reject_redirects_errors_and_oversize(self):
        with patch.dict(os.environ, {"VNM_ROUTER1_TOKEN": "sample-only"}, clear=True), \
                patch("collectors.keenetic.http.client.HTTPSConnection") as https:
            conn = https.return_value
            response = conn.getresponse.return_value
            for status, body in [(301, b""), (401, b""), (200, b"x" * (common.MAX_INPUT + 1))]:
                response.status, response.read.return_value = status, body
                with self.assertRaises(ValueError):
                    keenetic.collect(ROUTER, Path.cwd())
            self.assertEqual(conn.request.call_count, 3)
            self.assertEqual(conn.close.call_count, 3)

    def test_fixed_queries(self):
        with patch("collectors.wireguard.command", side_effect=["p\t1", "p\t5\t6"]) as wg:
            wireguard.collect(TUNNEL, Path.cwd())
            self.assertEqual([call.args[1] for call in wg.call_args_list], [
                ["wg", "show", "wg0", "latest-handshakes"], ["wg", "show", "wg0", "transfer"]])
        with patch("collectors.xray.command", return_value=STATS) as stats:
            xray.collect(SERVER, Path.cwd())
            stats.assert_called_once_with(SERVER, ["xray", "api", "statssys",
                                                   "--server=127.0.0.1:8080", "--timeout=3"])

    def test_ssh_arguments_and_environment(self):
        with patch.dict(os.environ, {"VNM_ROUTER1_TOKEN": "sample-only"}, clear=True), \
                patch("collectors.common.subprocess.Popen", side_effect=OSError) as child:
            with self.assertRaises(OSError):
                xray.collect(dict(SERVER, ssh="unit-a"), Path.cwd())
            args = child.call_args.args[0]
            options = child.call_args.kwargs
            self.assertEqual(args[0], "ssh")
            self.assertIn("unit-a", args)
            for option in ("StrictHostKeyChecking=yes", "ForwardAgent=no", "BatchMode=yes",
                           "ClearAllForwardings=yes", "UpdateHostKeys=no"):
                self.assertIn(option, args)
            self.assertNotIn("VNM_ROUTER1_TOKEN", options["env"])
            self.assertFalse(options.get("shell"))
            self.assertEqual(options["stderr"], subprocess.DEVNULL)

    def test_command_timeout_stops_process(self):
        child = Mock()
        child.poll.return_value = None
        with patch("collectors.common.subprocess.Popen") as popen, \
                patch("collectors.common.selectors.DefaultSelector") as selector:
            popen.return_value.__enter__.return_value = child
            selector.return_value.__enter__.return_value.select.return_value = []
            with self.assertRaises(TimeoutError):
                common.command(TUNNEL, ["wg", "show", "wg0", "transfer"])
            child.kill.assert_called_once()

    def test_invalid_parameters_before_connection(self):
        with patch("collectors.common.subprocess.Popen") as popen, \
                patch("collectors.keenetic.http.client.HTTPSConnection") as https:
            for src in [dict(TUNNEL, interface=name) for name in
                        ["-x", "all", "interfaces", "wg0 && echo", "wg/1"]] + [
                        dict(SERVER, port=True), dict(SERVER, port=65536), dict(SERVER, port=0),
                        dict(SERVER, ssh="-o"), dict(SERVER, ssh="user@host"),
                        dict(ROUTER, host="a.invalid/else"), dict(ROUTER, host="a.invalid:443"),
                        dict(ROUTER, host="a.invalid?x"), dict(ROUTER, port=False)]:
                with self.subTest(src=src), self.assertRaises(ValueError):
                    runner.ADAPTERS[src["kind"]].collect(src, Path.cwd())
            https.assert_not_called()
            popen.assert_not_called()


    def test_controller_only(self):
        for raw in ["(config)> show mws member\n member:\n system:\n"
                    "  cpuload: 4\n  uptime: 9\n  memory: 12/24",
                    SYSTEM[:-1] + ',"status":[{"status":"error"}]}',
                    '[{"status":"error","show":{"system":' + SYSTEM + '}}]']:
            with self.assertRaises(ValueError):
                keenetic.parse(raw)


class Integration(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()
        self.config = self.folder / "config.json"
        self.output = self.folder / "out.json"
        self.file = self.folder / "system.json"
        self.file.write_text(SYSTEM)
        self.source = {"kind": "keenetic", "slot": "router1", "file": "system.json"}
        self.config_args = ["--config", str(self.config)]
        self.configure([self.source])
        for path in ["collectors.common.subprocess.Popen", "collectors.keenetic.http.client.HTTPSConnection"]:
            guard = patch(path, side_effect=AssertionError("unexpected external action"))
            guard.start()
            self.addCleanup(guard.stop)

    def configure(self, sources):
        self.config.write_text(json.dumps({"version": 1, "sources": sources}))
        self.config.chmod(0o600)

    def run_cli(self, *args, output=None):
        log = io.StringIO()
        with contextlib.redirect_stderr(log), contextlib.redirect_stdout(log):
            try:
                code = main([*args, "--output", str(output or self.output)])
            except SystemExit as error:
                code = error.code
        self.assertNotIn("omit-me", log.getvalue())
        self.assertNotIn(str(self.folder), log.getvalue())
        return code

    def snapshot(self):
        self.assertLessEqual(self.output.stat().st_size, 65536)
        self.assertEqual(stat.S_IMODE(self.output.stat().st_mode), 0o600)
        content = self.output.read_text()
        self.assertNotIn("omit-me", content)
        data = json.loads(content)
        self.assertEqual(data["version"], 1)
        return data["nodes"]

    def test_offline_demo_and_separation(self):
        self.assertEqual(self.run_cli("--demo"), 0)
        self.assertEqual(self.run_cli("--demo"), 0)
        self.assertEqual({n["id"] for n in self.snapshot()}, {"tunnel", "router1", "server1"})
        prior = self.output.read_bytes()
        self.assertEqual(self.run_cli(*self.config_args), 2)
        self.assertEqual(self.run_cli("--demo", *self.config_args), 2)
        self.assertEqual(self.output.read_bytes(), prior)

    def test_six_slots(self):
        sample = common.decode(Path("Examples/collectors.example.json").read_text())
        router, tunnel, server = sample["sources"]
        self.configure([router, dict(router, slot="router2"), tunnel, server,
                        dict(server, slot="server2"), dict(server, slot="server3")])
        (self.folder / "stats.json").write_text(STATS)
        (self.folder / "handshakes.tsv").write_text("omit-me\t%d" % (int(time.time()) - 25))
        (self.folder / "transfer.tsv").write_text("omit-me\t5000\t1000")
        self.assertEqual(self.run_cli(*self.config_args), 0)
        values = {row["id"]: row for row in self.snapshot()}
        self.assertEqual(len(values), 6)
        self.assertTrue(all(row["status"] == "ok" for row in values.values()))
        self.assertEqual(values["tunnel"]["rxKB"], 5)
        self.assertEqual(values["server3"]["ramMB"], 9.5)
        self.assertEqual(values["router2"]["uptime"], 314)

    def test_partial_failure_then_recovery(self):
        self.configure([self.source, {"kind": "xray", "slot": "server2", "file": "omit-me.json"}])
        self.assertEqual(self.run_cli(*self.config_args), 1)
        self.assertEqual([row["id"] for row in self.snapshot()], ["router1"])
        (self.folder / "omit-me.json").write_text(STATS)
        self.assertEqual(self.run_cli(*self.config_args), 0)
        self.assertEqual(len(self.snapshot()), 2)
        self.file.write_text("bad-omit-me")
        self.assertEqual(self.run_cli(*self.config_args), 1)
        self.assertEqual([row["id"] for row in self.snapshot()], ["server2"])

    def test_time_and_no_rejuvenation(self):
        os.utime(self.file, (AT, AT))
        for elapsed, code in [(-1, 1), (10, 0), (7199, 0), (7200, 1)]:
            with patch("time.time", return_value=AT + elapsed):
                self.assertEqual(self.run_cli(*self.config_args), code)
                rows = self.snapshot()
                if elapsed < 0:
                    self.assertEqual(rows, [])
                else:
                    self.assertEqual(rows[0]["at"], AT)
                    self.assertEqual(rows[0]["status"], "unknown" if code else "ok")

    def test_both_tunnel_files_must_be_fresh(self):
        self.configure([{"kind": "wireguard", "slot": "tunnel",
                         "handshakes": "h.tsv", "transfer": "t.tsv"}])
        h, t = self.folder / "h.tsv", self.folder / "t.tsv"
        h.write_text("a\t%d" % AT)
        t.write_text("a\t10\t100")
        os.utime(h, (AT, AT))
        with patch("time.time", return_value=AT + 7199):
            for delay, code in [(-2, 1), (11, 1), (0, 0)]:
                os.utime(t, (AT + delay, AT + delay))
                self.assertEqual(self.run_cli(*self.config_args), code)
            row = self.snapshot()[0]
            self.assertEqual(row["handshake"], 0)
            self.assertEqual(row["status"], "warning")

    def test_errors_are_redacted(self):
        self.configure([self.source, SERVER])
        for error in [OSError("omit-me"), subprocess.TimeoutExpired("omit-me", 1),
                      TimeoutError("omit-me"), RecursionError("omit-me")]:
            with patch("collectors.xray.command", side_effect=error):
                self.assertEqual(self.run_cli(*self.config_args), 1)
                self.assertEqual(len(self.snapshot()), 1)
        self.assertEqual(self.run_cli("--omit-me"), 2)

    def test_config_validation(self):
        for sources in [[], [self.source, self.source], [dict(self.source, slot="server1")],
                        [dict(ROUTER, file="system.json")], [dict(SERVER, name="omit-me")],
                        [dict(TUNNEL, kind="omit-me")], [dict(TUNNEL, interface="all")]]:
            self.configure(sources)
            self.assertEqual(self.run_cli(*self.config_args), 2)
            self.assertFalse(self.output.exists())
        self.config.write_text('{"version":1,"version":1,"sources":[]}')
        self.assertEqual(self.run_cli(*self.config_args), 2)
        self.configure([self.source])
        self.config.chmod(0o666)
        self.assertEqual(self.run_cli(*self.config_args), 2)

    def test_output_conflicts(self):
        self.output.write_text('{"other":"omit-me"}')
        for path in [self.output, self.config, self.file]:
            prior = path.read_bytes()
            self.assertEqual(self.run_cli(*self.config_args, output=path), 2)
            self.assertEqual(path.read_bytes(), prior)
        self.output.unlink()
        self.output.symlink_to(self.file)
        self.assertEqual(self.run_cli(*self.config_args), 2)
        self.output.unlink()
        os.link(self.file, self.output)
        self.assertEqual(self.run_cli(*self.config_args), 2)
        self.assertEqual(self.file.read_text(), SYSTEM)

    def test_output_cannot_be_in_checkout(self):
        checkout = self.folder / "MockRepo"
        checkout.mkdir()
        with patch("collectors.runner.ROOT", checkout):
            for spelling in ("MockRepo", "mockrepo"):
                target = self.folder / spelling / "out.json"
                self.assertEqual(self.run_cli("--demo", output=target), 2)
                self.assertFalse(target.exists())

    def test_missing_input_cannot_alias_output(self):
        (self.folder / "link.json").symlink_to("OUT.JSON")
        for name in ("out.json", "OUT.JSON", "link.json"):
            self.configure([dict(self.source, file=name)])
            self.assertEqual(self.run_cli(*self.config_args), 2)
            self.assertFalse(self.output.exists())

    def test_bad_file_inputs(self):
        self.file.write_bytes(b"z" * (common.MAX_INPUT + 1))
        self.assertEqual(self.run_cli(*self.config_args), 1)
        self.file.unlink()
        os.mkfifo(self.file)
        self.assertEqual(self.run_cli(*self.config_args), 1)
        self.file.unlink()
        self.file.symlink_to(self.config)
        self.assertEqual(self.run_cli(*self.config_args), 1)
        loop = self.folder / "loop"
        loop.symlink_to(loop)
        self.configure([dict(self.source, file="loop/omit-me.json")])
        self.assertIn(self.run_cli(*self.config_args), (1, 2))

    def test_atomic_failure(self):
        self.assertEqual(self.run_cli(*self.config_args), 0)
        prior = self.output.read_bytes()
        self.file.write_text(SYSTEM.replace("314", "333"))
        with patch("collectors.runner.os.replace", side_effect=OSError("omit-me")):
            self.assertEqual(self.run_cli(*self.config_args), 2)
        self.assertEqual(self.output.read_bytes(), prior)
        self.assertFalse(list(self.folder.glob(".vnm-*")))

    def test_watch_is_explicit(self):
        for interval in ("29", "86401", "oops"):
            self.assertEqual(self.run_cli("--demo", "--watch", interval), 2)
        for seconds in (30, 86400):
            with patch("time.sleep", side_effect=KeyboardInterrupt) as pause:
                self.assertEqual(self.run_cli("--demo", "--watch", str(seconds)), 130)
                pause.assert_called_once_with(seconds)


if __name__ == "__main__":
    unittest.main()
