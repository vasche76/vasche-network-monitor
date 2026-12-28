# Privacy and release checks

[English overview](../README.md) · [Обзор по-русски](../README.ru.md) · [По-русски](#приватность-и-проверка-архива)

## What the app reads

The desktop panel has three modes. Demo reads only bundled synthetic data. This Mac reads uptime, CPU core count and capacity of the home volume. File mode reads the selected JSON snapshot on a timer and after wake. Local preferences include the source, selected file path, panel position and display options. Changing to Demo or This Mac removes the saved path.

The panel has no telemetry, updater or automatic network discovery. It does not start collectors or install a login item. Anyone who can see your screen can see the displayed data. Keep real files outside the source tree and away from shared or synchronized folders. A public issue should use only synthetic data.

Optional [Python collectors](collectors.md) run separately from the source checkout. They can contact explicitly configured endpoints when you run them. Keep tokens out of files and command lines. Use a trusted configuration, verified HTTPS certificates and previously authenticated SSH destinations. Do not send raw exports, keys, logs or personal screenshots to this project.

The optional [Time Machine source](backups.md) reads allocation data and completion metadata from explicitly mapped packages. A scan can generate traffic on the mounted share. Package names and mount paths remain in your local configuration. Display labels, timestamps, sizes and counts are visible in the JSON file. Use neutral labels, keep the output private and place it on a separate local volume. A second viewer only needs the snapshot.

## Check the download

Download both the ZIP and `SHA256SUMS.txt` from the same [GitHub release](https://github.com/vasche76/vasche-network-monitor/releases/tag/v0.4.0). In that folder run this optional integrity check.

```sh
shasum -a 256 -c SHA256SUMS.txt
```

The result should show the archive name followed by `OK`. A mismatch means you should stop and obtain a fresh copy. A matching checksum confirms the downloaded bytes match the listed digest. It does not establish developer identity.

The ZIP contains a Universal 2 launcher and its signed panel, their icons, property lists, signature data and one synthetic JSON file. The launcher checks the embedded panel identifier and code hashes. The release script validates both CPU architectures, signs locally and verifies a freshly extracted copy. The signature is ad hoc. There is no Developer ID signature or Apple notarization. macOS may block the app. Keep Gatekeeper enabled and read [Apple's advice](https://support.apple.com/en-us/102445).

## Приватность и проверка архива

В режиме «Демо» панель читает вымышленные показания. Режим «Этот Mac» использует время работы, число ядер и объём домашнего тома. В файловом режиме панель читает выбранный JSON. Источник, путь к файлу, позиция и параметры окна сохраняются на Mac. При выборе деморежима или «Этот Mac» сохранённый путь удаляется.

В приложении нет телеметрии, автоматического поиска устройств и фонового обновления программы. Оно не добавляет объекты входа и не запускает сборщики. [Модули на Python](collectors.ru.md) запускаются отдельно. При прямом опросе они обращаются к указанным устройствам. Держи конфигурацию и выгрузки в личной папке вне проекта и облачных каталогов. Для сообщений об ошибках используй демо. Не публикуй свои ключи, журналы и снимки реальной панели.

[Модуль Time Machine](backups.ru.md) читает сведения о занятом месте и завершённых копиях только для указанных пакетов. Проверка может создавать трафик на подключённом томе. Реальные имена пакетов и путь подключения остаются в локальной конфигурации. В JSON видны подписи, время, размеры и количество копий. Выбирай нейтральные подписи, а сводку храни в личной папке на отдельном локальном томе. Второму Mac достаточно самой сводки.

Скачай ZIP и `SHA256SUMS.txt` из [одного релиза](https://github.com/vasche76/vasche-network-monitor/releases/tag/v0.4.0). Для проверки можно выполнить в папке загрузки команду из блока выше. После имени архива должно появиться `OK`. При несовпадении суммы не открывай архив. Сумма подтверждает совпадение байтов с опубликованным значением. Подлинность разработчика она не удостоверяет.

Программа запуска проверяет идентификатор и подпись встроенной панели. При сборке проверяются обе архитектуры, а затем копия, распакованная из ZIP. Подпись локальная, без Developer ID и нотариализации Apple. macOS может запретить запуск. Оставь защиту включённой и ознакомься с [рекомендациями Apple](https://support.apple.com/ru-ru/102445).
