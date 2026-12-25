# Vasche Network Monitor

[Читать по-русски](README.ru.md) · [Collectors](docs/collectors.md) · [Snapshot format](docs/snapshots.md)

A small SwiftUI panel for people who run a few routers, servers and services and want to see them from their Mac desktop. Each row has its own measurement time. When a collector stops updating a device, the panel stops showing that device as healthy.

<p align="center">
  <img src="docs/preview.png" width="520" alt="Demo panel with two routers, a mesh warning, three servers, WireGuard, a web service, a job queue, a Mac and storage">
</p>

The amber dot in **Workshop** means only two of its three mesh nodes are reporting. Both probes still pass. The example uses fictional data.

## Try it

Use macOS 15 or later with Xcode Command Line Tools and Swift 6.1 or later. The build targets the current Mac, either Intel or Apple Silicon.

```sh
git clone https://github.com/vasche76/vasche-network-monitor.git
cd vasche-network-monitor
bash script/build_and_run.sh
```

The first launch opens **Demo**. Right-click the panel or click the waveform in the menu bar to choose a source. The UI follows the Mac’s preferred language, with English and Russian included.

| Source | What you see |
| --- | --- |
| Demo | Ten simulated devices. Only this mode moves the sample dates forward. |
| This Mac | Uptime, active CPU cores and space on the home volume. The other eight rows stay empty. |
| Open JSON file… | A local snapshot from your collector, refreshed every 15 seconds and after wake. [Try one server in a minute](docs/snapshots.md). |

The panel reads measurements. It does not scan a network, sign in to a router, or upload data. No backend, account or third-party packages are required. The panel remembers the selected source, local file path and window preferences on your Mac. Switching to Demo or This Mac clears the saved file path.

## Keenetic, WireGuard and Xray

Version **0.2.0** adds three optional [Python collectors](docs/collectors.md). Run any combination with Python 3.9+ on macOS or Linux. The SwiftUI app still works on its own.

| Module | What it measures | Sources |
| --- | --- | --- |
| Keenetic | Router CPU, memory and uptime | HTTPS RCI or a local export |
| WireGuard | Oldest handshake and total sent and received bytes | Two selective `wg show` queries or two TSV exports |
| Xray-core | Stats API availability, uptime and Go heap size | `xray api statssys` on loopback or a JSON export |

Try all three offline from the project directory. This uses synthetic inputs and requires no device access.

```sh
folder="$(mktemp -d)" || exit 1
python3 -B -m collectors --demo --output "$folder/demo.json" &&
  printf '%s\n' "$folder/demo.json"
```

Choose **Open JSON file…** in the panel, press **⌘⇧G** and paste the printed path. You should see three demo rows. [Connect your own sources](docs/collectors.md) when ready.

## Day to day

- Click to refresh and drag to reposition. Use the menu to change the size, float over windows or reset the position.
- **Hide panel** keeps it running. **Quit Vasche Monitor** also stops the launcher. After a crash the launcher retries after 6, 20 and 60 seconds. A fourth failure within five minutes pauses retries.
- For optional startup at login, quit the panel, copy the **outer** app from `.build/<architecture>/Vasche Network Monitor.app` to Applications, and add that copy under **System Settings → General → Login Items & Extensions**. The build does not register a login item.
- Quit before rebuilding. To remove an installed copy, remove its login item if added and move the app to Trash.

## Verify the build

```sh
bash script/build_and_run.sh --verify
python3 -B -m unittest discover -s Tests -p 'test_collectors.py'
```

The first command checks the app and its signature without opening a window. With system Python 3.9+ it also passes the collector demo through the Swift decoder. The second runs the offline adapter tests. Use `--build-only` to skip tests or `--preview` to render the demo from the SwiftUI view.

The local build is ad hoc signed. This repository distributes source only. The project currently has no license.
