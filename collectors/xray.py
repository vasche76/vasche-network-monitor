"""Xray-core StatsService process metrics. No per-user counters or reset calls."""

import time

from .common import check_ssh, command, decode, file_path, port, read_file, require, uint

SLOTS = ("server1", "server2", "server3")


def validate(source, folder):
    if "file" in source:
        require(set(source) == {"kind", "slot", "file"})
        return [file_path(folder, source["file"])]
    require(set(source) <= {"kind", "slot", "port", "ssh"})
    port(source.get("port"))
    check_ssh(source)
    return []


def parse(text):
    data = decode(text)
    require(isinstance(data, dict))

    def stat(key):
        variants = [k for k in (key, key.lower()) if k in data]
        require(len(variants) == 1)
        return data[variants[0]]

    uptime = uint(stat("Uptime"))
    allocated = uint(stat("Alloc"), 10**18)
    require(allocated > 0)
    return {"status": "ok", "service": "Xray API", "uptime": uptime,
            "ramMB": round(allocated / 1e6, 3)}


def collect(source, folder):
    paths = validate(source, folder)
    if paths:
        raw, at = read_file(paths[0])
    else:
        endpoint = "--server=127.0.0.1:" + str(source["port"])
        raw = command(source, ["xray", "api", "statssys", endpoint, "--timeout=3"])
        at = int(time.time())
    return {**parse(raw), "at": at}
