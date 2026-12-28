# Time Machine on a shared disk

[Overview](../README.md) · [По-русски](backups.ru.md) · [JSON fields](snapshots.md#optional-backup-volume)

Check **when each Mac last finished a backup** and **how much room is left on the share**. The measurement time in the heading tells you when the collector last checked. A fresh measurement can show an old backup.

## Try it without a disk

Choose **Try the demo** in the app. In the example, Studio has 42 retained copies. Mobile already occupies 28.5 GB with no completion recorded. Spare has no assigned archive. To test the separate Python collector with the same four synthetic rows, run this from the source directory.

```sh
folder="$(mktemp -d)" || exit 1
python3 -B -m collectors --demo --output "$folder/demo.json" &&
  printf '%s\n' "$folder/demo.json"
```

Choose **Open a JSON snapshot…**, press **⌘⇧G** and paste the printed path. These dates stay fixed. Only the built-in Demo keeps simulated values current.

## Connect a mounted share

1. On the Mac running the collector, use Finder to connect to a trusted Time Machine share over SMB or AFP. A Time Capsule works if macOS can already mount it. Use the share root, with the backup packages visible directly inside it. Leave the packages closed.
2. Create a private local folder such as `~/Library/Application Support/VNM`. Save this example as `config.json` there and replace the invented names. For an existing [network configuration](collectors.md), append only the `timemachine` entry to `sources`. Use one writer per output.
3. Give each Mac a short, neutral label. Only these labels and measurements appear in the summary. Configure one to four rows in display order. Remove unused rows or reserve one with `null`.

```json
{
  "version": 1,
  "sources": [
    {
      "kind": "timemachine",
      "slot": "backups",
      "mount": "/Volumes/Backups",
      "archives": {
        "Studio": "Workstation.sparsebundle",
        "Workshop": "Office.sparsebundle",
        "Mobile": "Notebook.backupbundle",
        "Spare": null
      }
    }
  ]
}
```

Use the full, actual mount path. Each package must be a distinct direct child ending in `.sparsebundle` or `.backupbundle`. Symlinks and subpaths are rejected. Labels must be unique ignoring case, printable and at most 32 UTF-8 bytes. Avoid surrounding whitespace, slashes and package names as labels.

Run from the checkout using Python 3.9+ on macOS. The configuration must belong to you. Choose a new local output outside the checkout and the backup disk.

```sh
folder="$HOME/Library/Application Support/VNM"
chmod 600 "$folder/config.json"
python3 -B -m collectors --config "$folder/config.json" --output "$folder/status.json" --watch 60
```

Open `status.json` in the panel. Omit `--watch 60` for one pass. Stop with **Ctrl+C**. Restart the command after changing the mapping. A second Mac can display a private local copy of the same JSON with timestamps preserved. It needs no credentials for the backup disk. Transport and login startup are up to you.

## Read the numbers

| Display | Source and limits |
| --- | --- |
| Used and free | Capacity minus available space, and space available to this user. Other files and filesystem overhead can account for the difference between used space and the listed archives. |
| Archive | Space allocated to the entire package, measured with `du`. This is independent of the amount copied during the last run. Units are decimal. |
| Copies and last completed | Count and latest date of distinct completion timestamps in `com.apple.TimeMachine.SnapshotHistory.plist`. The app uses the viewing Mac’s local time. Pruning can reduce the count. |
| None completed | A measured package has an empty completion history. This does not tell you whether it is running now. |
| No archive | A deliberately unassigned row. A missing configured package is a measurement failure. |

The collector reads volume statistics, package allocation metadata and the history file, up to 8 MiB per package. It does not open the disk image, read backed-up documents, mount shares, run a backup or change settings. The history format may vary. A count alone cannot verify that files can be restored.

## When a date looks wrong

- **Stale measurement.** In watch mode a new scan is due one hour after the last attempt finishes, including a failed scan. The panel marks the measurement stale at two hours. Refreshing the panel rereads JSON without starting a scan.
- **Missing block.** Check the mount path, package names, access and readable history for every assigned row. A missing package, unsupported history, inconsistent size or worker timeout (180 seconds) rejects the whole reading. Watch mode keeps the previous success in memory with its original time. With no success yet, the section stays hidden. Network rows still refresh. A malformed block in otherwise valid JSON shows a separate warning.
- **Old backup, fresh measurement.** Check the source Mac’s Time Machine menu. The date on that Mac and the package modification time answer different questions. Check actual completion events before changing the schedule.

### Why “daily” can skip a day

On the Mac that writes the backup, compare requests, cancellations and completions in the local log. Keep the output private. Retention and access vary.

```sh
/usr/bin/log show --last 3d --style compact --info \
  --predicate 'process == "backupd" OR process == "backupd-helper"' |
  grep -Ei 'starting backup|backup succeeded|backup failed|cancelled backup attempt|skipping scheduled|elapsed time|last auto backup attempt'
```

For example, a long backup might finish at 18:00. A request at noon the next day arrives only 18 hours later. In one observed scheduling pattern, `backupd` deferred requests below 95% of the daily interval (22 h 48 min) with `BACKUP_DELAYED_NOT_ENOUGH_ELAPSED_TIME` (107). The helper then counted its next 24 hours from the **attempt**. That can leave a calendar day without a completion. Look for both events before attributing a gap to this pattern. A disconnect or unavailable disk needs a different diagnosis.

For recovery checks, use Time Machine itself to restore a test file to a safe location. The monitor only reports measurements.
