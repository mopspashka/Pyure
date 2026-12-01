# Публикация Pyure в F-Droid (и IzzyOnDroid)

Репозиторий **Pyure** подготовлен для включения в официальный каталог **F-Droid**.

## Что сделано в репозитории

1. **Product Flavor `fdroid` (`android/app/build.gradle.kts`)**:
   - `standard` — основная сборка для GitHub Releases и Obtainium: сохраняет встроенное самообновление (SHA-256 + `REQUEST_INSTALL_PACKAGES` + `FileProvider`).
   - `fdroid` — сборка для F-Droid:
     - не содержит разрешение `REQUEST_INSTALL_PACKAGES` и `FileProvider` (`android/app/src/main/AndroidManifest.xml` и `android/app/src/fdroid/AndroidManifest.xml`);
     - заменяет нативный мост обновлений заглушкой без вызовов установщика APK (`android/app/src/fdroid/kotlin/com/pyure/player/PlatformUpdaterBridge.kt`);
     - при сборке с `--dart-define=FDROID=true` полностью отключает фоновые запросы к GitHub Releases API, баннеры и кнопки проверки обновлений.
2. **Метаданные Fastlane (`fastlane/metadata/android/{en-US,ru-RU}/`)**:
   - Названия, короткое и полное описания на английском и русском языках;
   - Иконка `512x512` (`en-US/images/icon.png`), мобильные скриншоты (`en-US/images/phoneScreenshots/`) и журналы изменений (`changelogs/13.txt`, `changelogs/14.txt`).
3. **Сборка нативного `libmpv` из исходников**:
   - Зависимость `media_kit_libs_android_audio` по умолчанию пытается скачать готовые `.jar` с GitHub Releases, что запрещено политикой F-Droid.
   - Рецепт `com.pyure.player.yml` отключает `downloadDependencies` и собирает `mbedtls`, `libxml2`, `FFmpeg`, `libmpv` и `media-kit-android-helper` полностью из исходного кода с NDK `27.1.12297006` (по аналогии с рецептами Flutter-приложений на `media_kit` в `fdroiddata`).

---

## Как отправить заявку (Merge Request) в официальный F-Droid

1. **Убедитесь, что релизный тег опубликован на GitHub**:
   - Создайте и отправьте тег (например, `v0.2.1`, соответствующий `version: 0.2.1+14` в `pubspec.yaml`), дождитесь прохождения GitHub Actions (`Release`).
2. **Сделайте форк `fdroiddata` на GitLab**:
   - Зарегистрируйтесь/войдите в [GitLab](https://gitlab.com) и сделайте Fork репозитория <https://gitlab.com/fdroid/fdroiddata>.
3. **Скопируйте файлы рецепта в свой форк**:
   - `docs/fdroid/srclibs/media-kit-libmpv-android-audio-build.yml` -> `srclibs/media-kit-libmpv-android-audio-build.yml`
   - `docs/fdroid/com.pyure.player.yml` -> `metadata/com.pyure.player.yml`
4. **Проверьте рецепт через `fdroidlint` / `fdroid build` (при наличии Linux/Docker)**:
   ```bash
   pip install fdroidserver
   fdroid readmeta
   fdroid lint com.pyure.player
   ```
   *(CI самого `fdroid/fdroiddata` в Merge Request также автоматически прогонит `fdroid lint` и тестовую сборку).*
5. **Откройте Merge Request в `fdroid/fdroiddata`** (шаблон `New App`), указав:
   - App ID: `com.pyure.player`
   - License: `MIT`
   - Ссылка на тег `v0.2.1` и описание сборки `libmpv` из исходников via `media-kit-libmpv-android-audio-build`.

> **Примечание по Anti-Features (`NonFreeNet`)**:
> По умолчанию Pyure работает полностью офлайн с локальными файлами, но во вкладке «Поиск → Онлайн» среди 10 публичных каталогов присутствуют опциональные эндпоинты `iTunes (30с)` (`itunes.apple.com`) и `HearThis.at`. Во время ревью мейнтейнеры F-Droid могут попросить либо добавить в YAML секцию `AntiFeatures:\n  NonFreeNet: ...`, либо счесть их необязательным вспомогательным поиском. Это не препятствует принятию приложения в F-Droid.

---

## Быстрая альтернатива на время ожидания ревью: IzzyOnDroid

Официальное ревью в `fdroiddata` обычно занимает от нескольких недель до пары месяцев. Параллельно можно подать заявку в репозиторий **IzzyOnDroid**:
- Начиная с `v0.2.1`, GitHub Actions публикует раздельные облегчённые APK без самообновления (`Pyure-*-android-fdroid-arm64-v8a.apk`, `Pyure-*-android-fdroid-armeabi-v7a.apk`, `Pyure-*-android-fdroid-x86_64.apk`), которые укладываются в лимит IzzyOnDroid (`< 30 МБ` на APK) и не содержат `REQUEST_INSTALL_PACKAGES`.
- Чтобы подать заявку в IzzyOnDroid, достаточно открыть issue в [IzzyOnDroid RFP](https://gitlab.com/IzzyOnDroid/repo/-/issues) и указать репозиторий `https://github.com/mopspashka/Pyure`.
