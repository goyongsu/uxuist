#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo 'Нужна macOS.'; exit 1; fi
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
if ! command -v brew >/dev/null; then
  echo 'Установи Homebrew с официального сайта https://brew.sh/ и повтори запуск.'
  /usr/bin/open https://brew.sh/
  exit 1
fi
echo 'Установим ipatool, libimobiledevice и ideviceinstaller через Homebrew.'
read -r -p 'Продолжить? [y/N] ' answer
case "$answer" in y|Y|yes|YES|д|Д) ;; *) echo 'Отменено.'; exit 0;; esac
brew install ipatool libimobiledevice ideviceinstaller pkg-config libplist
ipatool --version
if ! ipatool list-purchases --help >/dev/null 2>&1; then
  echo 'Нужна свежая версия ipatool (рекомендуется 2.8.1+): brew upgrade ipatool'
  exit 1
fi
if ! ideviceinstaller --help 2>&1 | grep -q 'install PATH'; then
  echo 'Проверь, что ideviceinstaller поддерживает подкоманду install (версия 1.2+).'
fi
exec /bin/bash ./Build.command
