"""Synthetic packages and process doubles only. No shares, devices or credentials."""

import contextlib
import datetime
import io
import json
import os
from pathlib import Path
import plistlib
import signal
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from collectors import runner, timemachine as tm
from collectors.__main__ import main


AT = 1_700_003_400
SOURCE = {"kind": "timemachine", "slot": "backups", "mount": "/Volumes/Test Share",
          "archives": {"Studio": "private-one.sparsebundle",
                       "Workshop": "private-two.backupbundle",
                       "Mobile": "private-three.sparsebundle", "Spare": None}}


def history(*times, fmt=plistlib.FMT_BINARY):
    key = "com.apple.backupd.SnapshotCompletionDate"
    dates = [datetime.datetime.fromtimestamp(t, datetime.timezone.utc).replace(tzinfo=None)
             for t in times]
    return plistlib.dumps({"Snapshots": [{key: d} for d in dates]}, fmt=fmt)


class Validation(unittest.TestCase):
    def test_explicit_config(self):
        for archives in (SOURCE["archives"], {"Lab": None}, {"A" * 32: "example.sparsebundle"},
                         {"旅行": "Example laptop.backupbundle"}):
            self.assertEqual(tm.validate(dict(SOURCE, archives=archives), None), [])

    def test_bad_config(self):
        cases = [dict(ssh="host"), dict(slot="server1"), dict(kind="other")]
        cases.extend(dict(mount=p) for p in (False, "/", "share", "/a/../b", "/a\nb", "//a"))
        cases.extend(dict(archives=a) for a in (
            {}, [], {"A": None, "a": None}, {"Å": None, "A\u030a": None},
            {"a": "x.sparsebundle", "b": "X.SPARSEBUNDLE"},
            {str(i): None for i in range(5)}))
        cases.extend(dict(archives={k: None}) for k in (
            "", " ", " padded ", "a\tb", "a\u202eb", "字" * 11, "/path", "file.backupbundle"))
        cases.extend(dict(archives={"A": name}) for name in (
            False, 1, "", "a", ".sparsebundle", "x.zip", "../x.sparsebundle", "/x.sparsebundle",
            "x/y.backupbundle", "line\nbreak.sparsebundle", "a\0b.sparsebundle", "x" * 256))
        with patch.object(tm.subprocess, "Popen") as start:
            for changes in cases:
                with self.subTest(changes=changes), self.assertRaises(ValueError):
                    tm.collect(dict(SOURCE, **changes), None)
            start.assert_not_called()

    def test_history(self):
        for fmt in (plistlib.FMT_BINARY, plistlib.FMT_XML):
            self.assertEqual(tm.history(history(fmt=fmt)), (0, None))
            self.assertEqual(tm.history(history(AT, AT - 9, AT, fmt=fmt)), (2, AT))
        with self.assertRaises(ValueError):
            tm.history(plistlib.dumps({"Snapshots": [{"com.apple.backupd.SnapshotCompletionDate": 7}]}))
        with self.assertRaises(ValueError):
            tm.history(history(0))
        with patch.object(tm, "MAX_HISTORY", 1), self.assertRaises(ValueError):
            tm.history(history())
        with patch.object(tm, "MAX_COUNT", 1), self.assertRaises(ValueError):
            tm.history(history(AT, AT - 1))

    def test_demo_matches_snapshot(self):
        sample = json.loads(Path("Examples/demo.json").read_text())
        self.assertEqual(tm.demo(max(n["at"] for n in sample["nodes"])), sample["backups"])
        self.assertEqual(tm.checked(SOURCE, tm.demo(AT)), sample["backups"])

    def test_strict_worker_output(self):
        base = tm.demo(AT)
        bad = [dict(base, **change) for change in (
            {"at": False}, {"at": tm.MAX_TIME + 1}, {"at": 0}, {"totalBytes": 0},
            {"totalBytes": tm.MAX_BYTES + 1}, {"freeBytes": -1}, {"freeBytes": True},
            {"freeBytes": base["totalBytes"]}, {"archives": []}, {"path": "omit-me"})]
        for change in ({"count": -1}, {"count": 0}, {"count": True}, {"count": 1.5},
                       {"count": tm.MAX_COUNT + 1}, {"last": None}, {"last": AT}, {"last": 0},
                       {"title": "wrong"}, {"bytes": None}, {"bytes": False}, {"bytes": 0},
                       {"bytes": tm.MAX_BYTES + 1}, {"private": "omit-me"}):
            data = tm.demo(AT)
            data["archives"][0].update(change)
            bad.append(data)
        for change in ({"bytes": 5}, {"last": 10, "count": 1}):
            data = tm.demo(AT)
            data["archives"][-1].update(change)
            bad.append(data)
        for result in bad:
            with self.subTest(result=result), self.assertRaises(ValueError):
                tm.checked(SOURCE, result)


class FakeShare(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.source = dict(SOURCE, mount=str(self.root))
        self.packages = []
        for name, dates in zip(SOURCE["archives"].values(), ((AT - 1, AT - 2), (AT - 8,), ())):
            folder = self.root / name
            folder.mkdir()
            (folder / tm.HISTORY).write_bytes(history(*dates))
            self.packages.append(folder)
        # This unconfigured package must never be enumerated or queried.
        (self.root / "other.sparsebundle").mkdir()
        for guard in (patch.object(tm.sys, "platform", "darwin"),
                      patch.object(tm, "command", return_value="10\t.\n"),
                      patch.object(tm, "mounted", return_value=self.root.stat()),
                      patch.object(tm.time, "time", return_value=AT),
                      patch.object(tm.os, "fstatvfs", return_value=SimpleNamespace(
                          f_blocks=100, f_bavail=20, f_frsize=1024)),
                      patch.object(tm.os, "listdir", side_effect=AssertionError),
                      patch.object(tm.os, "scandir", side_effect=AssertionError)):
            guard.start()
            self.addCleanup(guard.stop)

    def test_only_named_packages(self):
        prev = Path.cwd()
        visited = []

        def fake_command(config, args, timeout):
            self.assertEqual(config, {})
            self.assertEqual(args, ["/usr/bin/du", "-skxP", "."])
            self.assertEqual(timeout, 180)
            visited.append(Path.cwd())
            return "10\t.\n"

        tm.command.side_effect = fake_command
        doc = tm.checked(self.source, tm.measure(self.source))
        self.assertEqual(visited, self.packages)
        self.assertEqual(Path.cwd(), prev)
        self.assertEqual((doc["totalBytes"], doc["freeBytes"]), (102400, 20480))
        self.assertEqual([r["bytes"] for r in doc["archives"]], [10240] * 3 + [None])
        self.assertEqual([r["last"] for r in doc["archives"]], [AT - 1, AT - 8, None, None])
        self.assertEqual([r["count"] for r in doc["archives"]], [2, 1, 0, 0])
        self.assertNotIn("private", json.dumps(doc))
        self.assertNotIn(str(self.root), json.dumps(doc))

    def test_changed_mount(self):
        tm.mounted.side_effect = [self.root.stat(), self.root.parent.stat()]
        with self.assertRaises(ValueError):
            tm.measure(self.source)

    def test_no_package_or_history_symlinks(self):
        package = self.packages[0]
        real = self.root / "other"
        package.rename(real)
        package.symlink_to(real)
        with self.assertRaises(OSError):
            tm.measure(self.source)
        tm.command.assert_not_called()
        package.unlink()
        real.rename(package)
        metadata = package / tm.HISTORY
        metadata.rename(real)
        metadata.symlink_to(real)
        with self.assertRaises(OSError):
            tm.measure(self.source)
        metadata.unlink()
        os.mkfifo(metadata)
        with self.assertRaises(ValueError):
            tm.measure(self.source)

    def test_missing_package_or_invalid_du(self):
        for output in ("", "100\tother\n", "a\t.\n", "0\t.\n"):
            tm.command.return_value = output
            with self.assertRaises(ValueError):
                tm.checked(self.source, tm.measure(self.source))
        self.packages[0].rename(self.root / "renamed")
        with self.assertRaises(FileNotFoundError):
            tm.measure(self.source)

    def test_future_snapshot(self):
        (self.packages[0] / tm.HISTORY).write_bytes(history(AT + 1))
        with self.assertRaises(ValueError):
            tm.checked(self.source, tm.measure(self.source))


class Worker(unittest.TestCase):
    def test_mount_table_and_boundary(self):
        root = Path("/Volumes/Test Share")
        with patch.object(tm, "command") as command, \
                patch.object(Path, "resolve", return_value=root), \
                patch.object(Path, "lstat", return_value=SimpleNamespace(st_mode=0o40700, st_dev=11)), \
                patch.object(Path, "stat", return_value=SimpleNamespace(st_dev=10)) as parent:
            for fs in ("afpfs", "smbfs"):
                command.return_value = "//host/share on /Volumes/Test Share (%s, nodev)" % fs
                self.assertEqual(tm.mounted(root).st_dev, 11)
                command.assert_called_with({}, ["/sbin/mount"])
            valid = command.return_value
            for raw in ("", valid + "\n" + valid, valid.replace("smbfs", "apfs"),
                        valid.replace("Share", "Share-1")):
                command.return_value = raw
                with self.assertRaises(ValueError):
                    tm.mounted(root)
            command.return_value = valid
            parent.return_value.st_dev = 11
            with self.assertRaises(ValueError):
                tm.mounted(root)

    def test_timeout_and_environment(self):
        with patch.object(tm.sys, "platform", "darwin"), patch.object(tm.os, "killpg") as kill, \
                patch.object(tm.subprocess, "Popen") as start:
            child = start.return_value
            child.communicate.side_effect = subprocess.TimeoutExpired("omit-me", 180)
            child.wait.side_effect = subprocess.TimeoutExpired("omit-me", 1)
            with self.assertRaises(subprocess.TimeoutExpired):
                tm.collect(SOURCE, None)
            kill.assert_called_once_with(child.pid, signal.SIGKILL)
            child.wait.assert_called_once_with(timeout=1)
            self.assertNotIn("private-one", str(start.call_args))
            self.assertNotIn(SOURCE["mount"], str(start.call_args))
            self.assertEqual(set(start.call_args.kwargs["env"]), {"LC_ALL", "PATH"})
            self.assertTrue(start.call_args.kwargs["start_new_session"])
            self.assertEqual(start.call_args.kwargs["stderr"], subprocess.DEVNULL)
            self.assertEqual(json.loads(child.communicate.call_args.args[0]), SOURCE)
            self.assertLessEqual(child.communicate.call_args.kwargs["timeout"], tm.TIMEOUT)

    def test_unsupported_system(self):
        with patch.object(tm.sys, "platform", "linux"), patch.object(tm.subprocess, "Popen") as start:
            with self.assertRaises(ValueError):
                tm.collect(SOURCE, None)
            start.assert_not_called()


class Integration(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name).resolve()
        self.config = self.folder / "config.json"
        self.output = self.folder / "out.json"
        self.router = {"slot": "router1", "kind": "keenetic", "file": "system.json"}
        system = self.folder / "system.json"
        system.write_text('{"cpuload":50,"memory":"1/2","uptime":20}')
        os.utime(system, (AT, AT))
        self.configure([self.router, SOURCE])
        for guard in (patch.object(tm.time, "time", return_value=AT),
                      patch.object(tm.sys, "platform", "darwin"),
                      patch.object(tm.os, "killpg"),
                      patch.object(tm.subprocess, "Popen")):
            guard.start()
            self.addCleanup(guard.stop)
        self.child = tm.subprocess.Popen.return_value
        self.child.returncode = 0
        self.child.communicate.return_value = (json.dumps(tm.demo(AT)).encode(), None)

    def configure(self, sources):
        self.config.write_text(json.dumps({"version": 1, "sources": sources}))
        self.config.chmod(0o600)

    def snapshot(self):
        return json.loads(self.output.read_text())

    def test_compatible_output(self):
        self.configure([self.router])
        self.assertEqual(runner.prepare(str(self.config), str(self.output))(), [])
        old = self.snapshot()
        self.assertEqual(set(old), {"nodes", "generator", "version"})
        tm.subprocess.Popen.assert_not_called()
        self.configure([self.router, SOURCE])
        self.assertEqual(runner.prepare(str(self.config), str(self.output))(), [])
        fresh = self.snapshot()
        self.assertEqual(fresh.pop("backups"), tm.demo(AT))
        self.assertEqual(fresh, old)
        self.assertNotIn("private", self.output.read_text())
        self.configure([SOURCE])
        self.assertEqual(runner.prepare(str(self.config), str(self.output))(), [])
        self.assertEqual(self.snapshot()["nodes"], [])

    def test_all_seven_sources(self):
        servers = [{"slot": "server%d" % i, "kind": "xray", "file": "stats"} for i in (1, 2, 3)]
        tunnel = {"kind": "wireguard", "slot": "tunnel", "handshakes": "h", "transfer": "t"}
        self.configure([self.router, dict(self.router, slot="router2"), *servers, tunnel, SOURCE])
        for name, text in [("stats", '{"Alloc":42,"Uptime":1}'), ("h", "a\t%d" % AT), ("t", "a\t1\t2")]:
            path = self.folder / name
            path.write_text(text)
            os.utime(path, (AT, AT))
        self.assertEqual(runner.prepare(str(self.config), str(self.output))(), [])
        self.assertEqual(len(self.snapshot()["nodes"]), 6)
        self.assertEqual(self.snapshot()["backups"], tm.demo(AT))

    def test_partial_failure_is_redacted(self):
        for result in (OSError("private"), subprocess.TimeoutExpired("private", 180),
                       (b"{}", None), (b'{"private": 1}', None)):
            self.child.communicate.side_effect = [result]
            log = io.StringIO()
            with contextlib.redirect_stderr(log), contextlib.redirect_stdout(log):
                code = main(["--config", str(self.config), "--output", str(self.output)])
            self.assertEqual(code, 1)
            self.assertEqual(log.getvalue().strip(), "Missing or stale data for backups")
            self.assertEqual([n["id"] for n in self.snapshot()["nodes"]], ["router1"])
            self.assertNotIn("backups", self.snapshot())

    def test_output_exclusions(self):
        for dirname in ("case.sparsebundle", "case.BACKUPBUNDLE", "share"):
            folder = self.folder / dirname
            folder.mkdir()
            alias = self.folder / "redirect"
            alias.symlink_to(folder)
            self.configure([dict(SOURCE, mount=str(self.folder / "share"))])
            for output in (folder / "test.json", alias / "test.json"):
                with self.assertRaises(ValueError):
                    runner.prepare(str(self.config), str(output))
                self.assertFalse(output.exists())
            alias.unlink()
        tm.subprocess.Popen.assert_not_called()

    def test_watch_caches_success_and_failure(self):
        update = runner.prepare(str(self.config), str(self.output))
        with patch.object(tm.time, "monotonic", return_value=100) as now:
            self.assertEqual(update(30), [])
            now.return_value += 3599
            self.assertEqual(update(30), [])
            self.assertEqual(tm.subprocess.Popen.call_count, 1)
            self.child.returncode = 1
            now.return_value += 1
            self.assertEqual(update(30), ["backups"])
            now.return_value += 3599
            self.assertEqual(update(30), ["backups"])
            self.assertEqual(self.snapshot()["backups"], tm.demo(AT))
            self.assertEqual(tm.subprocess.Popen.call_count, 2)
            self.child.returncode = 0
            now.return_value += 1
            self.assertEqual(update(30), [])
            self.assertEqual(tm.subprocess.Popen.call_count, 3)

    def test_watch_keeps_publishing_during_scan(self):
        update = runner.prepare(str(self.config), str(self.output))
        self.child.communicate.side_effect = [subprocess.TimeoutExpired("private", 30),
                                              self.child.communicate.return_value]
        with patch.object(runner, "write_snapshot", wraps=runner.write_snapshot) as write:
            self.assertEqual(update(30), [])
            self.assertEqual(write.call_count, 3)
        self.assertEqual(tm.subprocess.Popen.call_count, 1)
        self.assertIsNone(self.child.communicate.call_args.args[0])
        self.assertEqual(self.snapshot()["backups"], tm.demo(AT))

    def test_demo_only(self):
        self.assertEqual(main(["--demo", "--output", str(self.output)]), 0)
        self.assertEqual(self.snapshot()["backups"], tm.demo(AT))
        tm.subprocess.Popen.assert_not_called()


if __name__ == "__main__":
    unittest.main()
