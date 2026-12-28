"""Compose a single bounded snapshot without copying any raw source fields."""

import http.client
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import time
import unicodedata

from . import keenetic, timemachine, wireguard, xray
from .common import MAX_AGE, decode, file_path, read_file, require

ADAPTERS = {"keenetic": keenetic, "wireguard": wireguard, "xray": xray,
            "timemachine": timemachine}
EXPECTED = (OSError, ValueError, TypeError, KeyError, RecursionError, OverflowError,
            subprocess.SubprocessError, http.client.HTTPException)
ROOT = Path(__file__).resolve().parents[1]
MAX_SNAPSHOT = 65536


def configure(config):
    raw, _ = read_file(config, trusted=True)
    data = decode(raw)
    require(isinstance(data, dict) and set(data) == {"version", "sources"})
    require(type(data["version"]) is int and data["version"] == 1)
    sources = data["sources"]
    require(isinstance(sources, list) and 1 <= len(sources) <= 7)
    inputs, slots = [config], set()
    for source in sources:
        require(isinstance(source, dict))
        adapter = ADAPTERS[source["kind"]]
        slot = source["slot"]
        require(slot in adapter.SLOTS and slot not in slots)
        slots.add(slot)
        inputs.extend(adapter.validate(source, config.parent))
    return sources, inputs


def collect(sources, folder):
    nodes, failed = [], []
    for source in sources:
        slot = source["slot"]
        try:
            values = ADAPTERS[source["kind"]].collect(source, folder)
            at = values["at"]
            now = int(time.time())
            require(1 <= at <= min(now, 4_102_444_800))
            if now - at >= MAX_AGE:
                nodes.append({"id": slot, "at": at, "status": "unknown"})
                failed.append(slot)
            else:
                if slot == "tunnel" and "handshake" in values:
                    if values["handshake"] + (now - at) > 180:
                        values["status"] = "warning"
                nodes.append({"id": slot, **values})
        except EXPECTED:
            # Missing rows are "No data" in the panel. Never invent a measurement time.
            failed.append(slot)
    return nodes, failed


def demo():
    """Exercise all three real parsers entirely offline."""
    at = int(time.time())
    router = keenetic.parse('{"cpuload":17,"uptime":"8420","memory":"32000/128000"}')
    wg = wireguard.parse("demo-a\t%d\ndemo-b\t%d" % (at - 8, at - 52),
                         "demo-b\t20500\t31000\ndemo-a\t1000\t3000", at)
    server = xray.parse('{"Uptime":7200,"Alloc":"24700000"}')
    return [{"id": "router1", "title": "Demo R", "at": at, **router},
            {"id": "tunnel", "title": "Demo WG", "at": at, **wg},
            {"id": "server1", "title": "Demo X", "at": at, **server}]


def normalized(path):
    # Include aliases of a file that has not been created yet.
    return unicodedata.normalize("NFC", os.path.realpath(path)).casefold()


def check_output(path, inputs, marker, backup=None):
    timemachine.check_output(path, backup)
    require(os.path.realpath(path.parent) == str(path.parent))
    require(path.suffix == ".json" and path not in inputs and path.parent.is_dir())
    # Also handle volumes where different letter cases refer to the same folder.
    require(not any(parent.samefile(ROOT) for parent in path.parents))
    target = normalized(path)
    require(all(normalized(entry) != target for entry in inputs))
    try:
        info = path.lstat()
    except FileNotFoundError:
        return
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_uid == os.getuid())
    require(info.st_size <= MAX_SNAPSHOT)
    for entry in inputs:
        try:
            require(not entry.samefile(path))
        except FileNotFoundError:
            pass
    raw, _ = read_file(path, trusted=True)
    previous = decode(raw)
    require(isinstance(previous, dict) and previous.get("generator") == marker
            and previous.get("version") == 1 and isinstance(previous.get("nodes"), list))


def write_snapshot(path, inputs, marker, nodes, backup=None, summary=None):
    payload = {"version": 1, "generator": marker, "nodes": nodes}
    if summary is not None:
        payload["backups"] = summary
    buf = (json.dumps(payload, allow_nan=False, separators=(",", ":")) + "\n").encode()
    require(len(buf) <= MAX_SNAPSHOT)
    check_output(path, inputs, marker, backup)
    fd, temporary = tempfile.mkstemp(dir=path.parent, prefix=".vnm-")
    try:
        with os.fdopen(fd, "wb") as stream:
            os.fchmod(fd, 0o600)
            stream.write(buf)
            stream.flush()
            os.fsync(fd)
        os.replace(temporary, path)
    finally:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass


def prepare(config_name, output_name):
    root = Path.cwd()
    output = file_path(root, output_name)
    if config_name is None:
        folder, sources, inputs = root, [], []
        marker = "vnm-collectors/demo"
    else:
        config = file_path(root, config_name)
        folder = config.parent
        sources, inputs = configure(config)
        marker = "vnm-collectors/live"
    backup = next((s for s in sources if s["kind"] == "timemachine"), None)
    network = [s for s in sources if s is not backup]
    check_output(output, inputs, marker, backup)
    next_scan, summary, scan_failed = 0, None, False

    def update(interval=None):
        nonlocal next_scan, summary, scan_failed
        latest = None

        def refresh():
            nonlocal latest
            latest = collect(network, folder)
            write_snapshot(output, inputs, marker, latest[0], backup, summary)

        if backup and time.monotonic() >= next_scan:
            # Keep publishing good network readings even when the share stalls.
            repeat = bool(interval and network)
            if repeat:
                refresh()
            try:
                if repeat:
                    summary = timemachine.collect(backup, folder, interval=interval, refresh=refresh)
                else:
                    summary = timemachine.collect(backup, folder)
                scan_failed = False
            except EXPECTED:
                # Preserve the last successful measurement with its original timestamp.
                scan_failed = True
            next_scan = time.monotonic() + timemachine.INTERVAL
        if sources:
            nodes, failed = latest or collect(network, folder)
            if summary and summary["at"] > int(time.time()):
                summary, scan_failed = None, True
            if scan_failed or (summary and int(time.time()) - summary["at"] >= MAX_AGE):
                failed.append("backups")
        else:
            nodes, failed = demo(), []
            summary = timemachine.demo(nodes[0]["at"])
        write_snapshot(output, inputs, marker, nodes, backup, summary)
        return failed

    return update
