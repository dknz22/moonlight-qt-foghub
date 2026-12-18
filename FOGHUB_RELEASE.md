# Выпуск Foghub Cloud Play для Windows x64 и macOS

Пользователь скачивает `FoghubCloudPlay-Setup.exe`. Velopack устанавливает клиент в профиль Windows, создаёт ярлыки на рабочем столе и в меню «Пуск». В комплект входят библиотеки клиента, VC Runtime, Qt и модули QML. [Постоянная ссылка после публикации первого стабильного релиза](https://github.com/dknz22/moonlight-qt-foghub/releases/latest/download/FoghubCloudPlay-Setup.exe)

## Микрофон в Windows x64

Официальные исходники [EchoWarp](https://github.com/lHumaNl/EchoWarp) хранятся в отдельном подмодуле [third_party/echowarp](third_party/echowarp). [Скрипт сборки](scripts/build-foghub-voice.ps1) извлекает две зафиксированные ревизии в `build/voice` и добавляет [код FogHub](tools/voice) через Go overlay. Сервер требует совпадения версии. Основной клиент собирается из тега 0.9.2, для сервера 0.9.1 в комплект входит второй клиент из истории того же подмодуля. Используйте полную историю подмодуля.

Для локальной сборки нужны PowerShell 7, Go 1.26 и MSYS2 UCRT64 с пакетами `mingw-w64-ucrt-x86_64-gcc`, `mingw-w64-ucrt-x86_64-pkgconf`, `mingw-w64-ucrt-x86_64-opus`, `mingw-w64-ucrt-x86_64-speexdsp`. В окружении Qt/MSVC x64 задайте путь к UCRT64 перед запуском обычного скрипта.

```powershell
git submodule update --init --recursive
$env:FOGHUB_UCRT64 = 'C:\msys64\ucrt64'
.\scripts\build-arch.bat Release x64
```

Для готовой папки с Qt-клиентом выполните `./scripts/build-foghub-voice.ps1 -DeployDir build/deploy-x64-release -Test`. Тесты проверяют обработку сигнала и передачу тестового тона через локальный сервер EchoWarp. Скрипт помещает оба EXE и лицензии в `tools/echowarp` рядом с клиентом. Сборка portable без переменной `FOGHUB_UCRT64` пропускает этот шаг. Упаковка установщика FogHub требует обоих EXE. Игроку не нужны Go или MSYS2.

[Контроллер](app/backend/foghubvoice.cpp) хранит параметры устройства, усиление, шумоподавление и клавиши. Флаги `pc.microphone` и `pc.streaming_microphone` определяют доступность переключателя. По [схеме Gamer API](https://foghub.ru/gamer/swagger/api) поле `url_microphone` находится в корне `PcPlaySuccessResponse` для `POST /gamer/pc/play` и `GET /gamer/pc/play-success`. Значение может быть `null`. Клиент проверяет ПК и сессию. Свежая ссылка `fogmic://user:пароль@IP:порт` из GET заменяет ссылку POST для той же аренды. При пустом GET ранее полученная ссылка этой аренды остаётся доступной до первого использования. Адрес игры из `url_moonlight` обрабатывается отдельно.

Данные для микрофона передаются через stdin дочерних процессов. Ссылка не попадает в журнал, настройки и аргументы запуска. Чтение буфера обмена требует нажатия кнопки в трее. При ручном вводе допускается и форма `user:пароль@IP:порт`.

Трей работает в отдельном процессе Qt на время трансляции. Закрытие канала с основным клиентом останавливает его и захват. Для Linux остаётся реализовать системный трей, горячие клавиши и контроль завершения процесса, добавить сборку и упаковку помощника. Общие QML-компоненты и обмен с Go изолированы от ядра Moonlight.

### Проверка микрофона

1. В настройках микрофона запустите локальную проверку. Индикатор должен реагировать на голос. При нулевом уровне проверьте устройство, кнопку отключения на гарнитуре и громкость. Отпущенная клавиша разговора во время игры штатно даёт тишину.
2. При выключенном микрофоне нажатие F9 до первого разрешения в этой трансляции не должно включать передачу. Разрешите микрофон через трей и проверьте F9. В режиме «Говорить по нажатию» удерживайте F8. После отпускания проверьте тишину на принимающем ПК.
3. После начала трансляции проверьте статус в трее. При ошибке входа нужна свежая ссылка. Если вход прошёл, но аудиосоединение не установлено, сбой произошёл на этапе WebRTC. Клиент делает до трёх автоматических повторов подряд. Кнопка «Повторить» в трее повторяет подключение микрофона в текущей аренде.
4. Для локальной проверки без аренды и доступа к устройству используйте `-Test` при сборке. Сервер декодирует Opus после прохождения тестового тона через обработку кадров и проверяет тишину после выключения передачи. Генератор тона в поставку не входит.

### Обновление зависимостей вручную

* **EchoWarp**. Выполните `git -C third_party/echowarp fetch origin --tags`. Проверьте изменения, выберите тег через `git -C third_party/echowarp checkout --detach <тег>`. Обновите закреплённый SHA и версию в скрипте сборки. Проверьте совместимость с версиями серверов, сборку с `-Test`, выбор версии, отключение микрофона и состав обоих пакетов. Сохраните изменение ссылки на подмодуль вместе с изменениями адаптера.
* **Moonlight Qt**. Для нового клона один раз выполните `git remote add upstream https://github.com/moonlight-stream/moonlight-qt.git`. Здесь этот источник уже настроен локально. Команда `git fetch upstream` обновляет ссылки на версии. Сравните выбранную версию с текущей веткой через `git diff --stat HEAD upstream/master`. Перенос изменений ядра и ревизий его подмодулей согласуйте отдельно согласно [AGENTS.md](AGENTS.md). Сборка не сливает изменения автоматически.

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

1. Создайте аннотированный тег на проверенном коммите. Например, для версии 1.4.0 выполните `git tag -a v1.4.0 -m "Foghub Cloud Play 1.4.0"`, затем `git push --atomic origin master refs/tags/v1.4.0`. Номер всех сборок задаёт тег. В файле `app/version.txt` остаётся версия Moonlight.
2. Дождитесь окончания [FogHub Windows and macOS release](.github/workflows/foghub-release.yml). Обе платформы собираются из одного тега с зафиксированными подмодулями. Для macOS workflow записывает номер тега в `app/version.txt` только в рабочей копии на runner.
3. Для тестирования скачайте из черновика релиза `FoghubCloudPlay-Setup.exe` и `FoghubCloudPlay-X.Y.Z-macos-universal.dmg`. Они также лежат в артефактах `foghub-win-x64` и `foghub-macos-universal` в [запуске Actions](https://github.com/dknz22/moonlight-qt-foghub/actions/workflows/foghub-release.yml). При успехе задания Legacy в черновике также появится `FoghubCloudPlay-X.Y.Z-macos-legacy.dmg`. Если Legacy завершится с ошибкой, выпуск Windows и Universal продолжится. Пока идёт проверка, оставьте релиз в черновиках.
4. Проверьте в черновике оба файла, полный пакет `*-win-x64-full.nupkg` и манифест `signed-win-x64.json`. Опубликуйте стабильный релиз как **Latest** с выключенным **Pre-release**. Проверьте скачивание файлов без входа.

Клиент Windows читает подписанный манифест через `releases/latest/download`, а полный пакет берёт из конкретного тега `vX.Y.Z`. Имя канала входит в подпись и имя пакета. [Клиент обновлений](app/backend/foghubupdater.cpp) · [Прямые ссылки GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)

## Установка на macOS

1. В [релизе FogHub](https://github.com/dknz22/moonlight-qt-foghub/releases) выберите `FoghubCloudPlay-X.Y.Z-macos-universal.dmg` для macOS 13 и новее или экспериментальный `FoghubCloudPlay-X.Y.Z-macos-legacy.dmg` для macOS 12 Monterey, если он доступен. Оба образа рассчитаны на Intel и Apple Silicon.
2. Откройте DMG и перетащите `Moonlight.app` в «Программы». Если там уже есть обычный Moonlight, сохраните обе копии, чтобы не заменить его. Извлеките образ.
3. Откройте приложение из «Программ». Сборка имеет локальную подпись без Apple Developer ID и нотариального заверения. Если macOS не удаётся проверить разработчика, убедитесь, что скачали файл из доверенного источника. В Monterey нажмите Control и щёлкните по приложению в Finder, выберите «Открыть» и подтвердите запуск. В более новых версиях macOS после первой попытки запуска откройте «Системные настройки» → «Конфиденциальность и безопасность», найдите сообщение о Moonlight и нажмите «Всё равно открыть». [Инструкция Apple](https://support.apple.com/ru-ru/102445)
4. Для обновления закройте клиент и установите новый DMG вручную.

### Сборка Mac без выпуска

Откройте [Actions → Build - macOS DMG](https://github.com/dknz22/moonlight-qt-foghub/actions/workflows/build-macos.yml) → **Run workflow**, выберите ветку и запустите сборку. В разделе **Artifacts** скачайте `foghub-macos-universal` или `foghub-macos-legacy`, распакуйте ZIP и откройте DMG. Такую же сборку создаёт обычный **Build** при push в ветку и в pull request к master. Имя тестового образа содержит первые шесть символов SHA коммита.

### Проверка Legacy

[Сборка Mac](.github/workflows/build-macos.yml) использует для Legacy Qt 6.7.3 и [пересобирает зависимости Moonlight v22](scripts/build-macos-legacy-deps.sh) с минимальной версией macOS 12.0. Первый запуск без кэша занимает больше времени. [Проверка внутри DMG](scripts/check-macos-legacy.sh) сверяет минимальную версию приложения и библиотек для обеих архитектур. Перед распространением запустите клиент на Monterey 12.7.6, откройте гостевой каталог и проверьте возврат из карточки. Проверку подключения и трансляции проводите отдельно с разрешения владельца аккаунта.

## Установка на Linux

Сборка AppImage и подпись обновления отключены по умолчанию. Чтобы вернуть их в обычный Build и релизы, в **Settings → Secrets and variables → Actions → Variables** создайте переменную репозитория `FOGHUB_BUILD_APPIMAGE` со значением `true`. Перед публикацией проверьте также `FoghubCloudPlay-X.Y.Z-linux-x64.AppImage` и `signed-linux-x64.json`. Без манифеста Linux в Latest установленный AppImage не получит это обновление.

Первый релизный AppImage со встроенным обновлением нужно скачать вручную. Сохраните его в своей папке, разрешите запуск через свойства файла или `chmod +x` и откройте. Для следующих версий нажмите «Обновить» в клиенте. Во время загрузки рядом с AppImage должно хватать места на полный новый образ. Ошибка загрузки или проверки оставляет текущий образ доступным. Успешное обновление сохраняет путь, права запуска и расположение настроек.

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
