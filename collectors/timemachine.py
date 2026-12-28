"""Read metadata for explicitly named Time Machine packages on a mounted Mac share."""

from contextlib import contextmanager, suppress
import datetime
import json
import os
from pathlib import Path
import plistlib
import re
import signal
import stat
import subprocess
import sys
import time
import unicodedata

from .common import command, decode, require

SLOTS = ("backups",)
SUFFIXES = (".sparsebundle", ".backupbundle")
HISTORY = "com.apple.TimeMachine.SnapshotHistory.plist"
MAX_HISTORY = 8 * 1024 * 1024
MAX_BYTES = 10**15
MAX_COUNT = 1_000_000
MAX_TIME = 4_102_444_800
TIMEOUT = 180
INTERVAL = 3600


def folded(text):
    return unicodedata.normalize("NFC", text).casefold()


def validate(source, folder):
    # No filesystem I/O here. Even stat() can block on a disconnected share.
    require(set(source) == {"kind", "slot", "mount", "archives"})
    require(source["kind"] == "timemachine" and source["slot"] in SLOTS)
    mount = source["mount"]
    require(isinstance(mount, str) and mount.isprintable() and len(mount.encode()) <= 1024)
    path = Path(mount)
    require(path.anchor == "/" and path.name and ".." not in path.parts and str(path) == mount)
    archives = source["archives"]
    require(isinstance(archives, dict) and 1 <= len(archives) <= 4)
    titles, packages = set(), set()
    for title, name in archives.items():
        require(isinstance(title, str) and title.isprintable() and title.strip() == title
                and 0 < len(title.encode()) <= 32 and folded(title) not in titles)
        require(not folded(title).endswith(SUFFIXES) and "/" not in title and "\\" not in title)
        titles.add(folded(title))
        if name is None:
            continue
        require(isinstance(name, str) and name.isprintable() and len(name.encode()) <= 255)
        require(Path(name).name == name and "\\" not in name and ":" not in name
                and Path(name).suffix.lower() in SUFFIXES and folded(name) not in packages)
        packages.add(folded(name))
    return []


def check_output(path, source):
    # Do not place the snapshot inside any backup package or on the measured share.
    require(not any(folded(p).endswith(SUFFIXES) for p in path.parts))
    if source:
        require(Path(folded(source["mount"])) not in Path(folded(str(path))).parents)


def history(raw):
    """Count distinct completion dates, not start dates or package modification times."""
    require(0 < len(raw) <= MAX_HISTORY)
    snapshots = plistlib.loads(raw)["Snapshots"]
    require(isinstance(snapshots, list) and len(snapshots) <= MAX_COUNT)
    dates = set()
    for row in snapshots:
        date = row["com.apple.backupd.SnapshotCompletionDate"]
        require(isinstance(date, datetime.datetime))
        dates.add(date.replace(tzinfo=datetime.timezone.utc))
    if not dates:
        return 0, None
    require(min(dates).timestamp() >= 1)
    return len(dates), int(max(dates).timestamp())


@contextmanager
def directory(name, parent=None):
    fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    try:
        yield fd
    finally:
        os.close(fd)


def mounted(path):
    # Require both a live network filesystem in the mount table and a device boundary.
    listing = command({}, ["/sbin/mount"])
    pattern = r".+ on " + re.escape(str(path)) + r" \((?:smbfs|afpfs)(?:, [^\n]*)?\)"
    require(sum(bool(re.fullmatch(pattern, line)) for line in listing.splitlines()) == 1)
    require(path.resolve(strict=True) == path)
    info = path.lstat()
    require(stat.S_ISDIR(info.st_mode) and info.st_dev != path.parent.stat().st_dev)
    return info


def read_history(fd):
    flags = os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW
    with os.fdopen(os.open(HISTORY, flags, dir_fd=fd), "rb") as stream:
        info = os.fstat(stream.fileno())
        require(stat.S_ISREG(info.st_mode) and 0 < info.st_size <= MAX_HISTORY)
        require(info.st_dev == os.fstat(fd).st_dev)
        raw = stream.read(MAX_HISTORY + 1)
        after = os.stat(HISTORY, dir_fd=fd, follow_symlinks=False)
        require(os.path.samestat(info, after) and len(raw) == info.st_size == after.st_size
                and info.st_mtime_ns == after.st_mtime_ns)
    return history(raw)


def allocated(fd):
    # Only the isolated worker changes directory. Do not expose a path in du's argv.
    with directory(".") as previous:
        try:
            os.fchdir(fd)
            line = command({}, ["/usr/bin/du", "-skxP", "."], timeout=TIMEOUT)
        finally:
            os.fchdir(previous)
    match = re.fullmatch(r"([0-9]{1,16})\t\.\n", line)
    require(match)
    return int(match[1]) * 1024


def measure(source):
    require(sys.platform == "darwin")
    validate(source, None)
    root = Path(source["mount"])
    initial = mounted(root)
    rows, seen = [], set()
    with directory(root) as volume:
        require(os.path.samestat(initial, os.fstat(volume)))
        for title, name in source["archives"].items():
            size, count, last = None, 0, None
            if name is not None:
                with directory(name, volume) as fd:
                    info = os.fstat(fd)
                    require(info.st_dev == initial.st_dev and info.st_ino not in seen)
                    seen.add(info.st_ino)
                    size = allocated(fd)
                    count, last = read_history(fd)
                    require(os.path.samestat(info, os.stat(name, dir_fd=volume, follow_symlinks=False)))
            rows.append({"title": title, "bytes": size, "count": count, "last": last})
        space = os.fstatvfs(volume)
        require(os.path.samestat(initial, mounted(root)))
    return {"at": int(time.time()), "totalBytes": space.f_blocks * space.f_frsize,
            "freeBytes": space.f_bavail * space.f_frsize, "archives": rows}


def checked(source, result):
    """Reject partial, inconsistent or unexpected worker output as a single failed source."""
    require(type(result) is dict and set(result) == {"at", "totalBytes", "freeBytes", "archives"})
    at, total, free = result["at"], result["totalBytes"], result["freeBytes"]
    require(type(at) is int and 1 <= at <= min(int(time.time()), MAX_TIME))
    require(type(total) is int and type(free) is int and 0 < total <= MAX_BYTES and 0 <= free <= total)
    rows = result["archives"]
    require(type(rows) is list and len(rows) == len(source["archives"]))
    used = 0
    for (title, name), row in zip(source["archives"].items(), rows):
        require(type(row) is dict and set(row) == {"title", "bytes", "count", "last"})
        require(row["title"] == title)
        size, count, last = row["bytes"], row["count"], row["last"]
        require(type(count) is int and 0 <= count <= MAX_COUNT)
        require(last is None if count == 0 else type(last) is int and 1 <= last <= at)
        if name is None:
            require(size is None and count == 0)
        else:
            require(type(size) is int and 1 <= size <= total)
            used += size
    require(used <= total - free)
    return result


def collect(source, folder, *, interval=None, refresh=None):
    validate(source, folder)
    require(sys.platform == "darwin")
    # A timeout on du alone cannot bound stalled filesystem calls in the reader.
    # Run a fresh interpreter with no secrets, local config in a pipe, and no shell.
    process = subprocess.Popen(
        [sys.executable, "-BS", "-m", "collectors.timemachine"],
        cwd=Path(__file__).resolve().parents[1], start_new_session=True,
        env={"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"},
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    try:
        request = json.dumps(source).encode()
        deadline = time.monotonic() + TIMEOUT
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError
            pause = min(interval, remaining) if refresh else remaining
            try:
                data, _ = process.communicate(request, timeout=pause)
                break
            except subprocess.TimeoutExpired:
                if pause == remaining:
                    raise
                # Resume the same child after updating the other slots in watch mode.
                request = None
                refresh()
    except BaseException:
        # A context manager would wait indefinitely for an unresponsive mount.
        with suppress(ProcessLookupError):
            os.killpg(process.pid, signal.SIGKILL)
        with suppress(subprocess.TimeoutExpired):
            process.wait(timeout=1)
        raise
    finally:
        process.stdin.close()
        process.stdout.close()
    require(process.returncode == 0 and 0 < len(data) <= 4096)
    return checked(source, decode(data))


def demo(at):
    return {"at": at - 120, "totalBytes": 2_000_000_000_000, "freeBytes": 714_800_000_000,
            "archives": [
                {"title": "Studio", "bytes": 742_600_000_000, "last": at - 1500, "count": 42},
                {"title": "Workshop", "bytes": 374_200_000_000, "last": at - 62_700, "count": 17},
                {"title": "Mobile", "bytes": 28_500_000_000, "last": None, "count": 0},
                {"title": "Spare", "bytes": None, "last": None, "count": 0}]}


if __name__ == "__main__":
    try:
        config = decode(sys.stdin.buffer.read(16384))
        print(json.dumps(checked(config, measure(config))))
    except Exception:
        # Never pass parser errors, filenames or command output to the calling console.
        sys.exit(1)
