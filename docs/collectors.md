# Read-only collectors

[Overview](../README.md) · [По-русски](collectors.ru.md) · [Snapshot v1](snapshots.md)

One foreground command turns local exports or live queries into one small JSON file. Choose any subset of the six network slots, the optional [Time Machine source](backups.md) on macOS, or both. The four local rows stay empty in this file. The panel’s **This Mac** mode is a separate source. If you already have a writer for all ten rows, use the parser functions below inside that writer.

Run from the checkout with Python 3.9+ on macOS or Linux. Only the standard library is needed for file input. The desktop panel runs on macOS. The collector never registers a login item. It contacts devices only when you configure and run a live source.

## Try a complete file-based setup

The example uses invented measurements in a new private temporary directory. It exercises the same import path used for real files.

```sh
folder="$(mktemp -d)" || exit 1
cp Examples/collectors.example.json "$folder/config.json"
chmod 600 "$folder/config.json"
printf '%s\n' '{"cpuload":17,"uptime":"8420","memory":"32000/128000"}' > "$folder/system.json"
printf 'sample\t%s\n' "$(date +%s)" > "$folder/handshakes.tsv"
printf 'sample\t21500\t34000\n' > "$folder/transfer.tsv"
printf '%s\n' '{"Uptime":7200,"Alloc":"24700000"}' > "$folder/stats.json"
python3 -B -m collectors --config "$folder/config.json" --output "$folder/status.json" &&
  printf '%s\n' "$folder/status.json"
```

In the panel choose **Open JSON file…**, press **⌘⇧G**, and paste the printed path. Router A should show 17% CPU, WireGuard should show 21.5 KB received and Server A should show 24.7 MB of Go heap. The file timestamps stay fixed. For an even shorter offline test see [Demo](../README.md#offline-example).

## Choose sources

Start with [the file example](../Examples/collectors.example.json). Put your configuration and exports in a trusted, private directory outside the checkout. Relative filenames are resolved beside the configuration. The config must belong to you and deny group and other write access. Assign each slot once. Remove unused entries. Unsupported keys, duplicate slots and mixed file/live settings in one entry are rejected before polling.

The following **template** shows the live variants. Replace the reserved example host and SSH aliases only with trusted targets you administer. You can freely combine file and live entries for different slots.

```json
{
  "version": 1,
  "sources": [
    {"kind": "keenetic", "slot": "router1", "host": "router.example.invalid"},
    {"kind": "wireguard", "slot": "tunnel", "interface": "wg0", "ssh": "gateway-example"},
    {"kind": "xray", "slot": "server1", "port": 8080, "ssh": "server-example"}
  ]
}
```

### Keenetic

Use `router1` or `router2`. A `file` can contain the text of `show system`, its RCI JSON object or a single batched `show.system` result. Export the controller's own system data. Mesh member lists are outside this module's scope.

For direct HTTPS, use `host` (DNS name or IPv4, no URL or credentials) and optionally `port` (default 443). Supply the matching `VNM_ROUTER1_TOKEN` or `VNM_ROUTER2_TOKEN` through a trusted secret manager in the collector process environment. Keep the token out of command lines and configuration files. Check the hostname before supplying a token. The token can carry broader permissions than the single read performed here. If your device lacks token support or a trusted certificate, use the file adapter.

The client requests only `GET /rci/show/system` using `X-NDMA-TKN`. Certificate and hostname checks are enabled. Requests use no HTTP proxy or redirects. The socket timeout is eight seconds per blocking operation. The adapter reports CPU load, uptime in seconds and memory usage. It prefers `memory` in KiB and otherwise derives usage from total minus free, buffers and cache. The panel shows percent and decimal MB. A successful response says nothing about Internet reachability.

### WireGuard

Use `tunnel`. Specify one `interface` visible to the existing `wg` executable. Only two commands run.

```sh
wg show wg0 latest-handshakes
wg show wg0 transfer
```

For import, point `handshakes` and `transfer` at the two original tab-separated outputs. Their modification times must be within ten seconds of one another. Keep both exports private as they contain public peer keys. The collector uses them only to match rows in memory. It never requests a full interface dump.

The panel shows totals in decimal KB across peers on that interface, from the perspective of the machine running `wg`. The **oldest** handshake sets the displayed age. A peer with no handshake yet produces a warning and no age. An age over 180 seconds also warns. Quiet tunnels may be idle. An empty set, different peer sets or a future handshake yield no data.

### Xray-core

Use `server1`, `server2` or `server3`. For a live source set the numeric `port` of an existing local StatsService. The collector runs a single command on the Xray machine.

```sh
xray api statssys --server=127.0.0.1:8080 --timeout=3
```

Keep the API on loopback. A `file` can instead contain the command’s JSON response. A usable response includes `Uptime` in seconds for the stats service and `Alloc` in bytes of allocated Go heap. The panel labels this memory separately. No host CPU or system RAM percentage is inferred. A green row confirms that the stats API responded. Traffic routing is untested. No user counters are queried or reset.

### Time Machine on macOS

Use the single `backups` slot with a mounted SMB or AFP share. Choose one to four public-facing labels and map each to an archive name or `null` for a spare row. The [backup guide](backups.md) includes a complete example and explains how to distinguish a recent measurement from a recent backup.

### Local execution and SSH

Omit `ssh` for local WireGuard and Xray commands. Otherwise use a trusted noninteractive OpenSSH alias with a previously verified host key and sufficient read access. The remote executable must be on the noninteractive PATH. The adapter never runs `sudo`, prompts for a password, updates host keys or forwards the agent. Use only a trusted PATH and SSH configuration. The adapter supplies a minimal child environment without router tokens. A failed query shows no data for that slot.

## Run and refresh

After editing your own copy, run once or repeat in the foreground. In the example above the variable `folder` points to the temporary directory. For regular use set it to your private directory and arrange for exports to be refreshed at their source.

```sh
python3 -B -m collectors --config "$folder/config.json" --output "$folder/status.json" --watch 60
```

Omit `--watch` for a single pass. The interval is a delay of 30–86,400 seconds between passes. Stop with **Ctrl+C**. Restart to reload configuration. The Mac rereads the file every 15 seconds and after wake. If the collector runs elsewhere, arrange a private local copy on the Mac that preserves measurement times. The collector does not upload files.

- Give one writer a dedicated new `.json` path outside the checkout. Updates replace that file atomically with owner-only permissions (`0600`). An existing output must carry the same `generator` marker. Use different paths for demo and live output.
- Network inputs are limited to 256 KiB each. Exports must be regular files. Keep the original measurement time as the file modification time when copying. Retouching an old export would make it appear fresh.
- At two hours a network sample expires. Failed sources are omitted or marked `unknown`. Successful rows continue to update. Error messages use slot IDs and omit targets, raw data and command output.
- Single-pass exit codes are `0` for a complete snapshot (including warnings), `1` for missing or stale data and `2` for usage, configuration or output errors. Watch mode retries incomplete passes. Backup measurements have a separate hourly interval. A configuration or output error stops the process.

## Integrating into an existing writer

Use `keenetic.parse(text)`, `wireguard.parse(handshakes, transfer, at)` or `xray.parse(text)` from the `collectors` package. Each returns a dictionary of allowlisted display fields, including `status`. Supply `id` and the original integer Unix time `at` in seconds before writing. Handle invalid input as unavailable. Preserve the other rows in your own writer and follow the [snapshot contract](snapshots.md).

## References

[Keenetic access tokens](https://support.keenetic.com/explorer/kn-1621/en/145107-access-tokens.html) · [RCI system example](https://github.com/Eralde/rci-tools/blob/master/docs/RCI_API.md) · [WireGuard command output](https://git.zx2c4.com/wireguard-tools/tree/src/show.c) · [WireGuard idle behavior](https://www.wireguard.com/quickstart/) · [Xray system stats](https://github.com/XTLS/Xray-core/blob/main/main/commands/all/api/stats_sys.go) · [Go memory statistics](https://pkg.go.dev/runtime#MemStats)
