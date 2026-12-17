# uxuist 0.2.3 Beta — ручная публикация на GitHub

## Что лежит в архивах

- `uxuist-github-0.2.3.zip` — комплект для обновления **существующего репозитория**: исходники, скрипты, README, тесты, `docs/` (весь статический сайт), демо и готовый ZIP для скачивания.
- `uxuist-0.2.3-beta.zip` — архив исходников приложения со скриптами сборки, не готовый исполняемый файл. Этот же файл лежит в `docs/assets/` и подходит для прикрепления к GitHub Release.

Не загружай в репозиторий личные IPA, логи, Apple Account, токены, локальные данные или старые папки Build. Версия 0.2.3 выбрана для следующей беты; это не подтверждение её сборки на Mac. Проверка Swift и устройств должна быть выполнена на твоём Mac.

## 1. Собери и проверь новую версию на Mac

1. Распакуй комплект или исходный ZIP в отдельную папку, например `~/Downloads/uxuist-0.2.3/uxuist`. Внутри должны быть Build.command, Setup.command, Sources, Helpers, Resources.
2. Закрой предыдущий uxuist. Открой Terminal, введи `cd ` (с пробелом), перетащи папку uxuist из Finder и нажми Enter.
3. Если всё уже было установлено, выполни:
   ```bash
   bash Build.command
   ```
   Если зависимости отсутствуют, используй `bash Setup.command` и следуй запросам.
4. После успешной сборки окно откроется, а файл появится в `Build/uxuist.app`.
5. Проверь версию и подпись:
   ```bash
   /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Build/uxuist.app/Contents/Info.plist
   codesign --verify --deep --strict --verbose=2 Build/uxuist.app
   ```
   Ожидается версия 0.2.3; подпись локальная ad hoc, не нотарифицирована.
6. Проверь офлайн-диагностику и основные функции:
   ```bash
   python3 -m unittest discover -s Tests -p 'test_*.py'
   ```
   Проверь вход в существующую сессию, наличие старого архива (`~/Library/Application Support/AppRestore/IPA`), выбор полного IPA с Watch-компонентом, основной маршрут через iPhone и запуск Watch-приложения. Для дополнительного режима проверь список часов и кнопку «Проверить запуск». Не заменяй рабочее приложение без резервной копии и необходимости.
7. Открой `docs/index.html` из полного комплекта. Проверь демо, переход на инструкцию и скачивание ZIP.

### Опционально: упаковать собранный .app

Основной релиз — архив исходников, который пользователи могут собрать на своём Mac. Если дополнительно нужен именно готовый Mac-билд, на своём Mac после успешной сборки:
```bash
ditto -c -k --sequesterRsrc --keepParent Build/uxuist.app "$HOME/Downloads/uxuist-0.2.3-macos-$(uname -m).zip"
```
Это собранный `.app` для архитектуры текущего Mac (на M4 — arm64). Он не включает Homebrew-зависимости, имеет ad hoc подпись, не нотарифицирован. Для Intel нужна отдельная сборка на подходящей архитектуре; для публичной бинарной дистрибуции предпочтительны Developer ID, hardened runtime и нотарификация. Не выдавай локально собранный архив за универсальный/нотарифицированный.

## 2. Обнови репозиторий (через браузер, вручную)

1. Открой существующий репозиторий GitHub. В прежних файлах указан `https://github.com/goyongsu/uxuist`; проверь адрес и ветку — публикация не была подтверждена.
2. На вкладке **Code** выбери ветку `main` (или фактическую основную ветку).
3. Нажми **Add file → Upload files**.
4. Перетащи **содержимое** распакованной папки `uxuist` из полного комплекта (не ZIP и не саму внешнюю папку). В корне должны находиться `Sources/`, `Helpers/`, `Resources/`, `Tests/`, `assets/`, `docs/`, Build.command, Setup.command, README.md, README.ru.md, CHANGELOG.md, RELEASE-GUIDE.ru.md и .gitignore. На Mac скрытые файлы видны после Cmd+Shift+точка; убедись, что `docs/.nojekyll` тоже существует в репозитории. Не добавляй Build, локальные IPA и логи.
5. Если браузер не перенёс вложенные папки или скрытые файлы, проверь их отдельно либо воспользуйся вариантом с git ниже. Не создавай второй уровень `uxuist/uxuist/`. Старый LICENSE, настройки CI и другие файлы репозитория сохраняй.
6. В поле commit message введи `Release uxuist 0.2.3 beta — iPhone-first Watch restore`.
7. Нажми **Commit changes**. Если ветка защищена, создай ветку и pull request, проверь diff и объедини PR в основную ветку.
8. После коммита проверь, что корень репозитория и `docs/` обновились, что актуальный Info.plist содержит 0.2.3, а ZIP доступен в `docs/assets/uxuist-0.2.3-beta.zip`.

### Альтернатива: обновить репозиторий через Terminal

В уже существующем клоне (не в распакованном архиве) проверь чистый рабочий каталог, адрес и ветку:
```bash
git status
git remote -v
git branch --show-current
git pull --ff-only
```
Если есть незакоммиченные правки, сначала сохрани их. Затем, находясь в корне клона, скопируй **содержимое** полного комплекта (замени путь на свой):
```bash
ditto "$HOME/Downloads/uxuist-0.2.3/uxuist" "$PWD"
git status --short
git diff --stat
git add Sources Helpers Resources Tests assets docs Build.command Setup.command README.md README.ru.md CHANGELOG.md RELEASE-GUIDE.ru.md .gitignore
git diff --cached --stat
git commit -m "Release uxuist 0.2.3 beta — iPhone-first Watch restore"
git push origin main
```
Убедись, что нет IPA, логов, токенов, Build и посторонних файлов. Замени main на реальную рабочую ветку; при защищённой ветке создай PR.

## 3. Обновление GitHub Pages

1. Репозиторий → **Settings → Pages**.
2. В Build and deployment выбери **Source: Deploy from a branch**, затем **main → /docs → Save**. Если Pages уже настроен на эту папку, менять настройки не нужно. Если существующий сайт развёртывается другим способом, сохрани его конфигурацию и перенеси обновлённые docs в фактический источник.
3. Открой **Actions** и дождись успешного Pages deployment.
4. Перейди по адресу, показанному в Pages. Для goyongsu/uxuist предполагаемый адрес: https://goyongsu.github.io/uxuist/.
5. Проверь главную, секцию Apple Watch, install.html, воспроизведение нового демо и кнопку скачивания (должен скачиваться uxuist-0.2.3-beta.zip). Если видна прошлая версия, обнови без кеша (Cmd+Shift+R). Скачанный ZIP должен содержать один корневой каталог uxuist.

## 4. Создай GitHub Release вручную

1. На странице репозитория нажми **Releases → Draft a new release** (или **Create a new release**).
2. В **Choose a tag** введи `v0.2.3-beta` → **Create new tag**. Если такой тег уже существует, не перезаписывай его, прежде проверь его содержимое.
3. В **Target** выбери main (или нужный коммит, где находилась проверенная версия 0.2.3). Не выбирай старую ветку.
4. Заголовок: **uxuist 0.2.3 Beta — Apple Watch**.
5. В описание вставь текст из раздела «Release notes» ниже.
6. В блоке загрузки **Attach binaries** прикрепи `uxuist-0.2.3-beta.zip` — не полный комплект сайта. При необходимости дополнительно прикрепи локально собранный и проверенный `uxuist-0.2.3-macos-arm64.zip` с указанием архитектуры и ограничения. GitHub сам добавит «Source code (zip)» и «Source code (tar.gz)» из тега; это отдельные автоматически формируемые архивы.
7. Отметь **Set as a pre-release**, поскольку это Beta, и создай черновик (**Save draft**), если ещё тестируешь. Когда готово — **Publish release**.
8. Проверь тег, прикреплённые файлы и скачивание под новой версией. Прежние релизы и теги не удаляй.

## Release notes (готовый текст)

### Apple Watch Beta

- Основной способ восстановления встроенного Watch-приложения — установка полного оригинального IPA на сопряжённый iPhone. Watch-компонент затем устанавливается штатно через iPhone.
- Прямой режим Xcode перенесён в дополнительный раздел.
- Добавлена проверка запроса запуска через CoreDevice и понятное сообщение при отказе FairPlay.
- Обновлены инструкции, сайт и иллюстративное демо.

На Apple Watch Series 11 предыдущая бета 0.2.2 успешно восстановила приложение через полную переустановку IPA на iPhone после отказа FairPlay при прямом запуске. Совместимость всех приложений не гарантируется. Новая версия должна пройти проверку на macOS и устройствах перед публикацией. Используются оригинальные пакеты и действующие лицензии; DRM не обходится.

**Скачивание:** архив исходников для macOS, сборка через `bash Setup.command` или `bash Build.command`.

## Официальные инструкции GitHub

- https://docs.github.com/en/repositories/working-with-files/managing-files/adding-a-file-to-a-repository
- https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository
- https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site
