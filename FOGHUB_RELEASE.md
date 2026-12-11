# Выпуск Foghub Cloud Play для Windows x64

Пользователь скачивает `FoghubCloudPlay-Setup.exe`. Velopack устанавливает клиент в профиль Windows, создаёт ярлыки на рабочем столе и в меню «Пуск». В комплект входят библиотеки клиента, VC Runtime, Qt и модули QML. [Постоянная ссылка после публикации первого стабильного релиза](https://github.com/dknz22/moonlight-qt-foghub/releases/latest/download/FoghubCloudPlay-Setup.exe)

## Один раз в GitHub

1. Оставьте репозиторий публичным, включите Actions, создайте environment `foghub-release` в Settings → Environments. Задание создания черновика запрашивает `contents: write` у встроенного `GITHUB_TOKEN`.
2. Задайте в этом environment секрет `FOGHUB_UPDATE_PRIVATE_KEY`. Его значение — полный многострочный PEM закрытого ключа Ed25519. Установщики содержат открытый ключ. Для следующих версий сохраняйте ту же пару и резервную копию закрытого ключа.
3. Для подписи EXE доверенным издателем настройте Microsoft Artifact Signing, федеративный доступ Azure для GitHub environment и роль Certificate Profile Signer. В переменных environment задайте `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` и `AZURE_SIGNING_METADATA`. Последняя содержит JSON с полями `Endpoint`, `CodeSigningAccountName`, `CertificateProfileName`. При такой настройке workflow проверяет Authenticode у готового Setup. Подпись манифеста обновления обязательна при каждой сборке. [Подпись Windows в Velopack](https://docs.velopack.io/packaging/signing)

Для собранного в этом рабочем каталоге установщика ключ уже создан. На машине сборки под той же учётной записью, после `gh auth login`, передайте его в GitHub через стандартный ввод. Команда читает защищённую DPAPI копию и сохраняет PEM непосредственно в секрете.

```powershell
$encrypted = Get-Content "$env:LOCALAPPDATA\FogHub\ReleaseSigning\update-key.dpapi"
$key = [pscredential]::new('release', ($encrypted | ConvertTo-SecureString))
$key.GetNetworkCredential().Password | gh secret set FOGHUB_UPDATE_PRIVATE_KEY --env foghub-release --repo dknz22/moonlight-qt-foghub
Remove-Variable key, encrypted
```

Для независимой первой сборки пару можно создать командой `openssl genpkey -algorithm ED25519` на машине подписи с выводом в защищённый файл вне репозитория. При замене ключа уже установленные клиенты продолжат доверять прежнему ключу.

## Следующая версия

1. Включите изменения в коммит, который хотите выпустить. Создайте и отправьте тег, например `git tag -a v1.2.1 -m "Foghub Cloud Play 1.2.1"` и `git push origin v1.2.1`.
2. Дождитесь окончания **FogHub Windows x64 release**. Workflow собирает зафиксированные подмодули, формирует Setup и полный nupkg, подписывает манифест и прикладывает все выходные файлы к черновику. Тег задаёт версию ресурса Windows, установленного клиента и пакета. [Workflow выпуска](.github/workflows/foghub-release.yml)
3. Откройте черновик. Проверьте тег, описание, наличие `FoghubCloudPlay-Setup.exe`, полного пакета `*-win-x64-full.nupkg` и `signed-win-x64.json`. Опубликуйте стабильный релиз как **Latest** с выключенным **Pre-release**. В приватном окне браузера проверьте скачивание Setup и пакета без входа. Установленные клиенты запросят манифест при запуске и затем раз в четыре часа.

Клиент читает подписанный манифест через `releases/latest/download`, а полный пакет берёт из конкретного тега `vX.Y.Z`. Канал `win-x64` связан с подписью и именем пакета. Адреса собраны в `releaseFile()`. Изменение хостинга касается этой функции. Для следующей платформы потребуется отдельный канал в том же релизе. [Клиент обновлений](app/backend/foghubupdater.cpp) · [Прямые ссылки GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)

## Переход с portable

Закройте portable-клиент. Перед первым запуском Setup выполните эти команды из репозитория под той же учётной записью Windows.

```powershell
.\scripts\import-foghub-portable.ps1 -PortableDir '.\build\preview-x64'
.\build\foghub-release-x64\FoghubCloudPlay-Setup.exe
```

Для другого расположения укажите папку с `portable.dat` и путь к скачанному Setup. Скрипт копирует `Moonlight Game Streaming Project\Moonlight.ini` в `%LOCALAPPDATA%\FogHub\Profiles\FoghubCloudPlay\Moonlight Game Streaming Project\Moonlight.ini`, проверяет SHA‑256 копии и отказывается перезаписывать существующий профиль. В INI находятся настройки, сохранённые ПК, ключ и сертификат сопряжения, привязки FogHub и защищённый DPAPI токен. Расшифровка токена привязана к пользователю Windows и машине. Исходная папка остаётся доступной для разработки. [Скрипт переноса](scripts/import-foghub-portable.ps1)

## Локальная проверка

Соберите две версии в Qt/MSVC x64. Для qmake задайте `FOGHUB_VERSION=X.Y.Z` и `FOGHUB_VELOPACK_SDK` с путём к распакованному C/C++ SDK Velopack 1.2.161. Упакуйте каждую через `scripts/package-foghub.ps1` с `-TestChannel`, одним тестовым ключом, чистой папкой развёртывания и отдельным выходным каталогом. Совпадающую версию `vpk` устанавливает `dotnet tool install --global vpk --version 1.2.161`. Для упаковки нужен PowerShell 7.4+ и OpenSSL 3. [Упаковка](scripts/package-foghub.ps1)

Запустите `python tests/foghub-update/feed.py <папка-старой-версии> <папка-новой-версии> <файл-режима>`. Сервер слушает 127.0.0.1:18479. В файл режима запишите `current` для актуальной версии, `unsigned` для неверной подписи, `interrupt` для обрыва, `corrupt` для изменения байта или `valid` для обычной загрузки. Установите старый Setup. Для перехода между проверками манифеста перезапустите клиент, для повторной загрузки нажмите «Обновить» ещё раз. Тестовый ID, ярлыки и папка профиля имеют суффикс `Test`. Для проверки переноса используйте копию portable-папки и ключ `-TestChannel` скрипта импорта. [Локальный источник](tests/foghub-update/feed.py)
