# Vasche Network Monitor 0.4.0

28 December 2026 · [English](README.md) · [По-русски](README.ru.md) · [0.3.0](https://github.com/vasche76/vasche-network-monitor/releases/tag/v0.3.0)

- View capacity, available space and up to four Time Machine archives below the ten original rows. Separate last measurement and last completion times help explain an old backup on a reachable disk.
- Add an optional [read-only macOS collector](docs/backups.md) for a mounted network share. A failed scan keeps the previous measurement in the same watch session. Its timestamp stays unchanged.
- Open an existing snapshot v1 without any migration. The panel adapts to the available screen space and uses the original layout when the optional section is absent.
- Use the same universal package on Intel and Apple Silicon, targeting macOS 14 and later. The built-in demo and setup screen are available in English and Russian.

## По-русски

- Под десятью прежними строками появились ёмкость, свободное место и до четырёх архивов Time Machine. Время замера и дата последней завершённой копии видны отдельно.
- [Сборщик для macOS](docs/backups.ru.md) читает подключённый сетевой том. При сбое в том же сеансе наблюдения сохраняется последний удачный замер с исходной датой.
- Формат JSON v1 сохранился. Панель подстраивается под экран. Если данных о диске нет, размер остаётся прежним.
- Один архив для Intel и Apple Silicon рассчитан на macOS 14 и новее. Демо и окно выбора источника доступны на русском и английском языках.

[Privacy and verification · Приватность и проверка архива](docs/security.md)
