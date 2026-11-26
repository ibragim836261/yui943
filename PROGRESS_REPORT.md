# LANControlKZ — промежуточное состояние (WIP)

ВАЖНО: в этом виде проект НЕ собирается, и IPA-файла здесь нет.
В моей среде нет ни Swift-компилятора, ни Xcode, поэтому ничего из написанного не компилировалось и не проверялось на реальном роутере.

## Что уже сделано
- NetControlKZ/Core/ (8 новых файлов): MACAddress, RouterAPIError, KeeneticAuth, HostClassifier, RouterHTTPClient, RouterFingerprint, RouterDiscovery, RouterDriver.
- NetControlKZ/Models/Models.swift — переписан: 92 модели (добавлены Netgear и Cisco), честные уровни поддержки, устойчивое чтение сохранённых настроек.
- NetControlKZ/Services/KeeneticAPI.swift — переписан: вход Keenetic через /auth (challenge-response), команды RCI с MAC в теле запроса, проверка результата, сохранение конфигурации роутера.
- NetControlKZ/Services/MikroTikAPI.swift — новый драйвер REST API RouterOS 7.1+.
- NetControlKZ/Services/KeychainStore.swift — пароль хранится только на этом устройстве, добавлено удаление.
- NetControlKZ/Views/ContentView.swift — исправлен autocorrectionDisabled (API iOS 16+ при цели iOS 15).

## Что НЕ сделано (из-за этого сборка падает)
1. Services/AppModel.swift — старый, вызывает старый API Keenetic. Нужно переписать под RouterDriver.
2. NetControlKZ.xcodeproj/project.pbxproj — новые файлы (Core/*, MikroTikAPI.swift) не добавлены в проект; ID объектов не hex; убрать CODE_SIGNING_ALLOWED = NO.
3. Views/ContentView.swift — WebView перезагружает страницу при каждом нажатии клавиши; NavigationView на iPad; иконка iphone.gen3 (только iOS 16+); подпись «(50)» вместо реального числа моделей; нет элементов поиска роутера, доверия сертификату и автозаполнения.
4. Info.plist — нет CFBundleExecutable и других обязательных ключей; нет ATS-исключения для веб-контента; нет ориентаций для iPad.
5. .github/workflows/ios-build.yml — ищет приложение в Release/, а для iPhone оно лежит в Release-iphoneos/; нет archive, тестов и сохранения логов.
6. scripts/package_ipa.sh — усилить проверки.
7. Services/Localization.swift — обновить текст only_keenetic, добавить новые ключи.
8. Package.swift и Tests/ — модульные тесты (swift test в CI) не созданы.
9. README_RU.md, Router_Compatibility.md, Testing_Report.md — описывают старое состояние.

## Как получить IPA
Только на macOS: GitHub Actions (runner macos-26) собирает неподписанный IPA, его ставят через SideStore/AltStore.
Пока пункты 1–5 не выполнены, workflow IPA не создаст.
