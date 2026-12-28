"""Validation and bounded I/O shared by the adapters."""

import json
import os
from pathlib import Path
import re
import selectors
import stat
import subprocess
import time

MAX_INPUT = 256 * 1024
MAX_AGE = 7200
INT_MAX = 2**31 - 1
TIMEOUT = 8


def require(condition):
    if not condition:
        raise ValueError("invalid input")


def uint(value, limit=INT_MAX):
    if isinstance(value, str):
        require(re.fullmatch(r"[0-9]{1,20}", value))
        value = int(value)
    require(type(value) is int and 0 <= value <= limit)
    return value


def port(value):
    require(type(value) is int and 1 <= value <= 65535)
    return value


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result)
        result[key] = value
    return result


def decode(text):
    def invalid_number(_):
        raise ValueError("nonfinite number")

    return json.loads(text, object_pairs_hook=unique_object, parse_constant=invalid_number)


def read_file(path, *, trusted=False):
    """Use one descriptor for both bytes and timestamp. Never follow a final symlink."""
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(fd)
        require(stat.S_ISREG(info.st_mode) and 0 < info.st_size <= MAX_INPUT)
        if trusted:
            require(info.st_uid == os.getuid() and not info.st_mode & 0o022)
        raw = stream.read(MAX_INPUT + 1)
        require(len(raw) == info.st_size and os.fstat(fd).st_mtime_ns == info.st_mtime_ns)
        return raw.decode("utf-8"), info.st_mtime_ns // 1_000_000_000


def file_path(folder, value):
    require(isinstance(value, str) and value.strip() and "\x00" not in value)
    path = folder / Path(value)
    require(path.name not in ("", ".", ".."))
    try:
        return path.parent.resolve() / path.name
    except RuntimeError:
        # pathlib on older Python versions reports symlink loops this way.
        raise ValueError("invalid parent") from None


def check_ssh(source):
    if "ssh" in source:
        alias = source["ssh"]
        require(isinstance(alias, str) and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,62}", alias))


def command(source, args, *, timeout=TIMEOUT):
    """Only callers with fixed commands and validated parameters may use this helper."""
    check_ssh(source)
    env = {"PATH": os.environ.get("PATH", os.defpath), "LC_ALL": "C"}
    if "ssh" in source:
        # ssh joins trailing arguments into remote shell text. No untrusted syntax.
        require(all(re.fullmatch(r"[a-zA-Z0-9_=.:/-]+", arg) for arg in args))
        if "SSH_AUTH_SOCK" in os.environ:
            env["SSH_AUTH_SOCK"] = os.environ["SSH_AUTH_SOCK"]
        args = [
            "ssh", "-T", "-S", "none", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
            "-o", "StrictHostKeyChecking=yes", "-o", "UpdateHostKeys=no",
            "-o", "ClearAllForwardings=yes", "-o", "ForwardAgent=no", "-o", "ForwardX11=no",
            "-o", "ControlMaster=no", "-o", "PermitLocalCommand=no", source["ssh"], *args,
        ]
    with subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, env=env) as process:
        try:
            deadline = time.monotonic() + timeout
            result = bytearray()
            with selectors.DefaultSelector() as selector:
                selector.register(process.stdout, selectors.EVENT_READ)
                while True:
                    remaining = deadline - time.monotonic()
                    if remaining <= 0 or not selector.select(remaining):
                        raise TimeoutError
                    block = os.read(process.stdout.fileno(), 8192)
                    if not block:
                        break
                    result.extend(block)
                    require(len(result) <= MAX_INPUT)
            require(process.wait(timeout=max(0, deadline - time.monotonic())) == 0)
            return result.decode("utf-8")
        finally:
            if process.poll() is None:
                process.kill()
