# Vasche Network Monitor

**A desktop dashboard for your Mac and home network.** See when each router, server and tunnel last reported. Old measurements fade to “No data” so you can tell a quiet network from a stalled collector.

[**Download v0.3.0 for Mac**](https://github.com/vasche76/vasche-network-monitor/releases/download/v0.3.0/Vasche-Network-Monitor-0.3.0-universal.zip) · [Release notes and checksum](https://github.com/vasche76/vasche-network-monitor/releases/tag/v0.3.0) · [Читать по-русски](README.ru.md)

macOS 15+ · Intel and Apple Silicon · English and Russian · **Free for non-commercial use**

<p align="center">
  <img src="docs/preview.png" width="510" alt="Offline demo showing two routers, three servers, WireGuard, web and lab services, a Mac and its disk. Workshop reports two of three mesh nodes.">
</p>

The amber dot beside **Workshop** means only two of its three mesh nodes are reporting. Both probes still pass. All readings here are fictional.

## Install in three steps

1. Download the **Universal ZIP** above. It contains the same app for both Mac processors. Quit the old version before replacing it.
2. Unzip it and drag **Vasche Network Monitor.app** into **Applications**. Open the app. No installer, account, Python or Xcode is required for the packaged panel.
3. Choose a source. **Try the demo** shows ten simulated devices immediately. **This Mac** shows uptime, CPU cores and available disk space. **Open a JSON snapshot** reads a file supplied by your own collector.

**First launch on macOS.** The app has an ad hoc signature and has not been notarized by Apple. Gatekeeper may block the download. Check the [release checksum](https://github.com/vasche76/vasche-network-monitor/releases/tag/v0.3.0) and review [Apple’s guidance](https://support.apple.com/en-us/102445) before deciding whether to open it. You can also [build from source](#build-from-source). Keep system security protections enabled.

<p align="center">
  <img src="docs/setup.png" width="455" alt="Choose a data source on first launch, with a choice of Demo, This Mac and a local JSON file">
</p>

Click the waveform in the menu bar or right-click the panel to reopen the chooser. Closing it leaves Demo active on a new installation. Upgrades remember your previous source. An invalid file will not replace the current one.

## Connect your network

The app reads [snapshot v1](docs/snapshots.md) every 15 seconds and after wake. You can use an existing writer or the optional [Python collectors](docs/collectors.md) from the source repository. They run separately on macOS or Linux with Python 3.9+. They never start automatically with the panel.

| Module | What you see | Inputs |
| --- | --- | --- |
| Keenetic | CPU, memory and uptime for up to two routers | HTTPS RCI or a local export |
| WireGuard | Oldest handshake age and aggregate traffic on one interface | Two limited `wg show` queries or two TSV exports |
| Xray-core | Stats API availability, uptime and allocated Go heap for up to three servers | Local `xray api statssys` or JSON exports |

[Try all three offline in one minute](docs/collectors.md#try-a-complete-file-based-setup). The four local rows can be supplied by your own writer. Only Demo populates all ten automatically. The application stores the chosen mode, local file path and window preferences on your Mac. Switching to Demo or This Mac clears the saved file path. [Privacy and release checks](docs/security.md)

### Keenetic, WireGuard and Xray

For a quick offline test of the parsers, run this from the source directory. Open the printed path in the panel to see three synthetic readings.

```sh
folder="$(mktemp -d)" || exit 1
python3 -B -m collectors --demo --output "$folder/demo.json" &&
  printf '%s\n' "$folder/demo.json"
```

## Day to day

- Click to refresh, drag to move and use the menu to change the size, float over windows or reset the position.
- **Hide panel** keeps it running. **Quit Vasche Monitor** stops the launcher too. After a crash it retries after 6, 20 and 60 seconds. A fourth failure in five minutes pauses retries.
- Optional startup is under **System Settings → General → Login Items & Extensions**. Choose the app in Applications. Nothing is registered automatically. To uninstall, quit, remove any login item you added and move the app to Trash.

## Build from source

Use macOS 15+, Xcode Command Line Tools and Swift 6.1 or later. These commands build for your Mac.

```sh
git clone https://github.com/vasche76/vasche-network-monitor.git
cd vasche-network-monitor
bash script/build_and_run.sh
```

For local checks without opening windows, run the following commands in the repository.

```sh
bash script/build_and_run.sh --verify
python3 -B -m unittest discover -s Tests -p 'test_collectors.py'
```

Use `--build-only` for a native build without tests, `--preview` to render the synthetic screenshots or `--release` to build and validate the universal ZIP and checksum in `.build/release/`. Packaging requires system Python 3.9+.

## Use and feedback

You may download, build and run this project free of charge for **non-commercial use only**. No license key is required.

[Report an issue](https://github.com/vasche76/vasche-network-monitor/issues) with your macOS version, processor family and steps to reproduce using Demo. Keep personal screenshots, logs and network configuration private.
