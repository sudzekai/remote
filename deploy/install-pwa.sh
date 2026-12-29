#!/bin/sh
# Run in a private staging directory containing web/, remote-web.conf and SHA256SUMS.
set -eu
cd "$(dirname "$0")"
sha256sum --quiet -c SHA256SUMS
test -s web/index.html && test -s web/sw.js && test -s web/app.js
test ! -e web/socket && test ! -e web/session
test -z "$(find web ! -type d ! -type f -print -quit)"
base=/srv/remote-pwa
snippet=/etc/nginx/snippets/remote-web.conf
install -d -m755 "$base"
version=$(sha256sum SHA256SUMS | cut -c1-16)
dest="$base/$version"
if ! test -d "$dest"; then
    install -d -m755 "$dest"
    cp -R web "$dest/"
    chmod -R u=rwX,go=rX "$dest/web"
fi
diff -qr web "$dest/web"
backup=$(mktemp -d /var/backups/remote-pwa-XXXXXXXX)
cp -p "$snippet" "$backup/remote-web.conf"
previous=$(readlink "$base/current" || true)
printf '%s\n' "$previous" > "$backup/previous"
activate(){
    ln -sfn "$1" "$base/next"
    mv -Tf "$base/next" "$base/current"
}
rollback(){
    if test -n "$previous"; then activate "$previous"; else unlink "$base/current"; fi
    cp -p "$backup/remote-web.conf" "$snippet"
    nginx -t && systemctl reload nginx
}
activate "$dest"
trap rollback EXIT
if ! cmp -s remote-web.conf "$snippet"; then
    install -m644 remote-web.conf "$snippet"
    nginx -t
    systemctl reload nginx
fi
trap - EXIT
echo "PWA $version installed, backup $backup"
