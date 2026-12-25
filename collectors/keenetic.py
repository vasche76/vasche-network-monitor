"""KeeneticOS show system via an export or a single authenticated HTTPS GET."""

import http.client
import os
import re
import ssl
import time

from .common import MAX_INPUT, TIMEOUT, decode, file_path, port, read_file, require, uint

SLOTS = ("router1", "router2")
KEYS = ("cpuload", "uptime", "memory", "memtotal", "memfree", "membuffers", "memcache")


def validate(source, folder):
    if "file" in source:
        require(set(source) == {"kind", "slot", "file"})
        return [file_path(folder, source["file"])]
    require(set(source) <= {"kind", "slot", "host", "port"})
    host = source.get("host")
    require(isinstance(host, str) and len(host) <= 253)
    require(all(re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?", part)
                for part in host.split(".")))
    port(source.get("port", 443))
    return []


def check_status(data):
    require(isinstance(data, dict))
    statuses = data.get("status", [])
    for entry in statuses if isinstance(statuses, list) else [statuses]:
        level = entry.get("status") if isinstance(entry, dict) else entry
        require(isinstance(level, str) and level.lower() in ("ok", "success", "info"))


def fields(text):
    if text.lstrip().startswith(("{", "[")):
        data = decode(text)
        if isinstance(data, list):
            require(len(data) == 1)
            data = data[0]
        check_status(data)
        if "show" in data:
            check_status(data["show"])
            data = data["show"].get("system")
            check_status(data)
        return data
    values = {}
    for line in text.splitlines():
        require(not re.search(r"(?i)\bshow\s+mws\b|^\s*member\s*:", line))
        key, sep, value = line.partition(":")
        key = key.strip()
        if sep and key in KEYS:
            require(key not in values)
            values[key] = value.strip()
    return values


def parse(text):
    data = fields(text)
    cpu = uint(data["cpuload"], 100)
    uptime = uint(data["uptime"])
    if "memory" in data:
        pair = data["memory"]
        require(isinstance(pair, str) and pair.count("/") == 1)
        used, total = [uint(x.strip()) for x in pair.split("/")]
    else:
        total = uint(data["memtotal"])
        used = total - sum(uint(data[k]) for k in ("memfree", "membuffers", "memcache"))
    require(0 <= used <= total and total > 0)
    return {"status": "ok", "cpu": cpu, "uptime": uptime,
            "ram": round(100 * used / total, 2), "ramMB": round(used * 1024 / 1e6, 3)}


def fetch(source):
    # No credentials in arguments, config, output or URLs. No redirects or HTTP proxy.
    require(source["slot"] in SLOTS)
    credential = os.environ["VNM_" + source["slot"].upper() + "_TOKEN"]
    require(re.fullmatch(r"[!-~]{1,4096}", credential))
    conn = http.client.HTTPSConnection(source["host"], source.get("port", 443),
                                       timeout=TIMEOUT, context=ssl.create_default_context())
    try:
        conn.request("GET", "/rci/show/system",
                     headers={"X-NDMA-TKN": credential, "Accept": "application/json"})
        response = conn.getresponse()
        require(response.status == 200)
        body = response.read(MAX_INPUT + 1)
        require(0 < len(body) <= MAX_INPUT)
        return body.decode("utf-8")
    finally:
        conn.close()


def collect(source, folder):
    paths = validate(source, folder)
    if paths:
        raw, at = read_file(paths[0])
    else:
        raw = fetch(source)
        at = int(time.time())
        require(raw.lstrip().startswith(("{", "[")))
    return {**parse(raw), "at": at}
