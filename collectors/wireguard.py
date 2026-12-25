"""Aggregate read-only counters for exactly one WireGuard interface."""

import re
import time

from .common import MAX_AGE, check_ssh, command, file_path, read_file, require, uint

SLOTS = ("tunnel",)


def validate(source, folder):
    if "handshakes" in source or "transfer" in source:
        require(set(source) == {"kind", "slot", "handshakes", "transfer"})
        return [file_path(folder, source[name]) for name in ("handshakes", "transfer")]
    require(set(source) <= {"kind", "slot", "interface", "ssh"})
    name = source.get("interface")
    require(isinstance(name, str) and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,14}", name))
    require(name not in ("all", "interfaces"))
    check_ssh(source)
    return []


def table(text, count):
    rows = {}
    for line in text.splitlines():
        peer, *values = line.split("\t")
        require(peer and len(peer) <= 128 and peer.isprintable() and not peer.isspace())
        require(peer not in rows and len(values) == count)
        rows[peer] = [uint(value, 2**64 - 1) for value in values]
    require(rows)
    return rows


def parse(handshakes, transfer, at):
    times, totals = table(handshakes, 1), table(transfer, 2)
    require(times.keys() == totals.keys())
    require(all(stamp <= at for stamp, in times.values()))
    rx, tx = (sum(pair[i] for pair in totals.values()) for i in (0, 1))
    require(max(rx, tx) <= 10**15)
    result = {"rxKB": rx / 1000, "txKB": tx / 1000, "status": "warning"}
    # A peer that has never exchanged a handshake has no age to display.
    oldest = min(stamp for stamp, in times.values())
    if oldest:
        result["handshake"] = uint(at - oldest)
        if result["handshake"] <= 180:
            result["status"] = "ok"
    return result


def collect(source, folder):
    paths = validate(source, folder)
    if paths:
        handshakes, at = read_file(paths[0])
        transfer, counter_time = read_file(paths[1])
        require(abs(counter_time - at) <= 10)
        require(0 <= int(time.time()) - counter_time < MAX_AGE)
    else:
        prefix = ["wg", "show", source["interface"]]
        handshakes = command(source, [*prefix, "latest-handshakes"])
        at = int(time.time())
        transfer = command(source, [*prefix, "transfer"])
    return {**parse(handshakes, transfer, at), "at": at}
