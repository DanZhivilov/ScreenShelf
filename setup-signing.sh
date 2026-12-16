#!/bin/bash
# Запустить ОДИН раз: создаёт постоянный сертификат подписи «ScreenShelf Signing» в Связке ключей.
# Зачем: macOS запоминает разрешение «доступ к папке» по подписи приложения.
# С постоянной подписью у друзей после обновлений ничего не слетает.
#   ./setup-signing.sh
set -euo pipefail

NAME="ScreenShelf Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
BACKUP="$HOME/.screenshelf-signing"
OPENSSL="/usr/bin/openssl"   # системный: его формат .p12 macOS точно понимает

if security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$NAME\""; then
    echo "✓ Сертификат «${NAME}» уже есть — ничего делать не нужно."
    exit 0
fi

echo "▸ Создаю сертификат «${NAME}» (на 10 лет)..."
mkdir -p "$BACKUP"
chmod 700 "$BACKUP"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF

PASS="$("$OPENSSL" rand -hex 16)"
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
    -config "$TMP/cert.cnf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
"$OPENSSL" pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$NAME" -out "$BACKUP/ScreenShelf-signing.p12" -passout "pass:$PASS"
printf '%s\n' "$PASS" > "$BACKUP/password.txt"
chmod 600 "$BACKUP/ScreenShelf-signing.p12" "$BACKUP/password.txt"

echo "▸ Добавляю в Связку ключей..."
security import "$BACKUP/ScreenShelf-signing.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null

echo "▸ Проверяю подпись (macOS может спросить пароль от Мака — нажми «Разрешать всегда»)..."
cp /usr/bin/true "$TMP/check"
if codesign --force --sign "$NAME" "$TMP/check" 2>"$TMP/err.txt"; then
    echo "✓ Готово! Теперь ./build.sh и ./release.sh подписывают ScreenShelf этим сертификатом."
    echo ""
    echo "  ВАЖНО: копия ключа лежит в $BACKUP"
    echo "  Сохрани эту папку (например, на флешку). Без неё с нового Мака"
    echo "  обновления у друзей не установятся — подпись будет другой."
else
    echo "✗ Сертификат создан, но подписать не получилось:"
    cat "$TMP/err.txt"
    exit 1
fi
