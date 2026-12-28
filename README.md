# Vasche Network Monitor

**See which devices are online and when each Mac last backed up.** Vasche Network Monitor brings ten network and local readings together with an optional Time Machine panel. Check the free space on a shared disk and the size of each archive at a glance.

[**Download v0.4.0 for Mac**](https://github.com/vasche76/vasche-network-monitor/releases/download/v0.4.0/Vasche-Network-Monitor-0.4.0-universal.zip) · [Release notes and checksum](https://github.com/vasche76/vasche-network-monitor/releases/tag/v0.4.0) · [Читать по-русски](README.ru.md)

macOS 14+ · Intel and Apple Silicon · English and Russian · **Free for non-commercial use**

<p align="center">
  <img src="docs/preview.png" width="510" alt="Demo panel with ten network and local readings, volume capacity and four backup rows. Mobile has an archive but no completed copy.">
</p>

**Read the demo.** Workshop has two of three mesh nodes online. Mobile already occupies 28.5 GB, but its history contains no completed backup. Spare is reserved for another Mac. All figures are fictional.

**New in 0.4.0** · [Time Machine and Time Capsule setup](docs/backups.md) · [Why daily backups may skip a day](docs/backups.md#why-daily-can-skip-a-day) · [Changes](CHANGELOG.md)

## Install in three steps

1. Download the **Universal ZIP** above. It contains the same app for both Mac processors. Quit the old version before replacing it.
2. Unzip it and drag **Vasche Network Monitor.app** into **Applications**. Open the app. No installer, account, Python or Xcode is required for the packaged panel.
3. Choose a source. **Try the demo** shows ten simulated devices and a sample backup disk. **This Mac** shows uptime, CPU cores and available disk space. **Open a JSON snapshot** reads a file supplied by your own collector.

**First launch on macOS.** The app has an ad hoc signature and has not been notarized by Apple. Gatekeeper may block the download. Check the [release checksum](https://github.com/vasche76/vasche-network-monitor/releases/tag/v0.4.0) and review [Apple’s guidance](https://support.apple.com/en-us/102445) before deciding whether to open it. You can also [build from source](#build-from-source). Keep system security protections enabled.

<p align="center">
  <img src="docs/setup.png" width="455" alt="Choose a data source on first launch, with a choice of Demo, This Mac and a local JSON file">
</p>

Click the waveform in the menu bar or right-click the panel to reopen the chooser. Closing it leaves Demo active on a new installation. Upgrades remember your previous source. An invalid file will not replace the current one.

## Monitor a shared backup disk

The [optional macOS collector](docs/backups.md) reads one already mounted SMB or AFP share. Give up to four Macs short labels. Each row shows the archive size, the number of retained completions and the latest one. A separate timestamp tells you how fresh the measurement is. The panel flags readings two hours old and keeps the ten network and local rows independent.

The collector leaves Time Machine and its schedule untouched. A second Mac can use a private local copy of the JSON. Sharing the backup disk with it is optional. Existing v1 snapshots without `backups` keep their original layout.

## Connect your network

The app reads [snapshot v1](docs/snapshots.md) every 15 seconds and after wake. You can use an existing writer or the optional [Python collectors](docs/collectors.md) from the source repository. The network modules run separately on macOS or Linux with Python 3.9+. They never start automatically with the panel.

| Module | What you see | Inputs |
| --- | --- | --- |
| Keenetic | CPU, memory and uptime for up to two routers | HTTPS RCI or a local export |
| WireGuard | Oldest handshake age and aggregate traffic on one interface | Two limited `wg show` queries or two TSV exports |
| Xray-core | Stats API availability, uptime and allocated Go heap for up to three servers | Local `xray api statssys` or JSON exports |
| [Time Machine](docs/backups.md) | Used and free space, archive sizes, completion counts and dates | Named backup packages on a mounted Mac share |

[Try the three network modules offline in one minute](docs/collectors.md#try-a-complete-file-based-setup). The four local rows can be supplied by your own writer. Only Demo populates all ten automatically. The application stores the chosen mode, local file path and window preferences on your Mac. Switching to Demo or This Mac clears the saved file path. [Privacy and release checks](docs/security.md)

### Offline example

For a quick offline test of the parsers, run this from the source directory. Open the printed path in the panel to see three synthetic network readings and the four sample backup rows.

```sh
folder="$(mktemp -d)" || exit 1
python3 -B -m collectors --demo --output "$folder/demo.json" &&
  printf '%s\n' "$folder/demo.json"
```

## Day to day

- Click to refresh, drag to move and use the menu to change the size, float over windows or reset the position.
- **Hide panel** keeps it running. **Quit Vasche Monitor** stops the launcher too. After a crash it retries after 6, 20 and 60 seconds. A fourth failure in five minutes pauses retries.
- Optional startup is under **System Settings → General → Login Items** (or **Login Items & Extensions**). The panel starts after you sign in. Choose the app in Applications. Nothing is registered automatically. To uninstall, quit, remove any login item you added and move the app to Trash.

## Build from source

Use macOS 14+, Xcode Command Line Tools and Swift 6.1 or later. When Command Line Tools include duplicate SwiftBridging definitions, the build applies a temporary compiler overlay and leaves the SDK unchanged. These commands build for your Mac.

```sh
git clone https://github.com/vasche76/vasche-network-monitor.git
cd vasche-network-monitor
bash script/build_and_run.sh
```

For local checks without opening windows, run the following commands in the repository.

```sh
bash script/build_and_run.sh --verify
python3 -B -m unittest discover -s Tests -p 'test*.py'
```

Use `--build-only` for a native build without tests, `--preview` to render the synthetic screenshots or `--release` to build and validate the universal ZIP and checksum in `.build/release/`. Packaging requires system Python 3.9+.

## Use and feedback

You may download, build and run this project free of charge for **non-commercial use only**. No license key is required.

[Report an issue](https://github.com/vasche76/vasche-network-monitor/issues) with your macOS version, processor family and steps to reproduce using Demo. Keep personal screenshots, logs and network configuration private.
