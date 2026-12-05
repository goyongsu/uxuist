#!/bin/bash
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
if ! command -v ipatool >/dev/null; then
  echo 'ipatool не найден. Запусти Setup.command.'
  exit 1
fi
echo 'uxuist — вход в Apple Account'
echo 'Вводи пароль и код только здесь. Пароль не отображается.'
ipatool auth login
status=$?
if [ "$status" -eq 0 ]; then
  echo 'Вернись в uxuist и нажми «Проверить вход».'
else
  echo 'Вход не выполнен. Проверь сообщение выше.'
fi
exit "$status"
