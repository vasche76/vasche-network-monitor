# Bringing your own measurements

[English overview](../README.md) · [Описание по-русски](../README.ru.md)

The panel reads a single JSON file. Use the included [Keenetic, WireGuard and Xray collectors](collectors.md) ([по-русски](collectors.ru.md)) or your own writer. Keep the file outside your checkout.

## One-minute example

The following command creates a **synthetic** server reading in a new temporary directory and prints the path. Choose **Open JSON file…** in the panel. In the file chooser, press **⌘⇧G** and paste the printed path.

```sh
folder="$(mktemp -d)" || exit 1
printf '{"version":1,"nodes":[{"id":"server1","title":"Example","at":%s,"status":"ok","cpu":12,"service":"Web"}]}\n' "$(date +%s)" > "$folder/status.json"
printf '%s\n' "$folder/status.json"
```

Only **Example** lights up. Change `"ok"` to `"down"` in the same file and the next refresh will turn the row red. To see the complete format, read [demo.json](../Examples/demo.json). Its fixed timestamps are deliberately old. Only the built-in Demo source shifts them to the present.

**По-русски.** Команды выше создают временный файл с вымышленным замером одного сервера. Выбери «Открыть файл JSON…», нажми **⌘⇧G** и вставь путь из Терминала. Замени `"ok"` на `"down"` в том же файле. При следующем чтении строка станет красной. Для реальных данных сборщик должен обновлять этот файл с исходным временем каждого замера. В [демофайле](../Examples/demo.json) даты специально оставлены старыми.

## Contract

Use UTF-8 JSON with `version` equal to `1` and a `nodes` array. The file must be regular, at most 65,536 bytes, with no symlink as the final path component. An empty array is valid. Omit unused nodes. Duplicate or unrecognized IDs reject the snapshot.

Each node needs three fields.

| Field | Meaning |
| --- | --- |
| `id` | One slot from the table below |
| `at` | Integer Unix time in **seconds** of the original measurement |
| `status` | `ok`, `warning`, `down` or `unknown` |

Optional `title` overrides the row label. Short labels work best. Text must be nonempty, free of control characters and no more than 80 UTF-8 bytes. Percentage fields run from 0 to 100. Counts, durations and capacities are nonnegative. Durations are integer seconds except for probe latency in milliseconds.

| ID | Fresh for | Optional fields shown |
| --- | --- | --- |
| `router1`, `router2` | 2 h | `cpu`, `ram`, `ramMB`, `uptime`, `primary`, `secondary`, `meshOnline`, `meshTotal` |
| `server1`, `server2`, `server3` | 2 h | `cpu`, `ram`, `ramMB`, `freeGB`, `uptime`, `service` |
| `tunnel` | 2 h | `handshake` (age), `txKB`, `rxKB` |
| `web` | 3 min | `platform`, `http` (`up` or `down`), `cpu`, `ram`, `disk`, `freeGB`, `totalGB`, `uptime` |
| `lab` | 8 min | `queue`, `failed` |
| `mac` | 5 min | `cores`, `uptime` |
| `disk` | 5 min | `freeGB`, `totalGB`, `disk` (percent used) |

- Each probe is an object such as `{"name":"DNS","status":"ok","ms":12}`. Latency is optional. Supply both mesh counts together.
- `handshake` is the age in seconds **at the time of the sample**. The panel adds elapsed time on every refresh. The included WireGuard collector reports aggregate decimal KB. For `service` equal to `Xray API`, `ramMB` is Go heap allocation in decimal MB and `uptime` is StatsService uptime.
- The optional top-level `generator` string identifies the collector's own output. The panel ignores it and accepts older files without this field.
- Stale, future, missing and unknown readings show **No data**. The app preserves file timestamps. A new measurement on one node never renews the others.
- Incomplete mesh coverage, a warning or failed probe, a handshake older than 180 seconds, HTTP down or failed jobs can raise an otherwise healthy row to warning. A supplied `down` status takes priority.
- Write a temporary file in the same directory and rename it over the snapshot. The app reopens it every 15 seconds and after wake. If the file cannot be read or validated, the panel shows an error and clears the displayed values.
- Keep credentials, identifying URLs and private logs out of the snapshot. The app needs only display values.
