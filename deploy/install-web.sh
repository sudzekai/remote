#!/bin/sh
set -eu
cd "$(dirname "$0")"
version=$(cat VERSION)
echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
test "$(wc -l < VERSION)" -eq 1
sha256sum -c SHA256SUMS
base=/srv/remote-web
dest="$base/releases/$version"
install -d -m755 "$base" "$base/releases" "$dest"
for asset in Remote-Windows-x64.zip Remote-Linux-arm64.tar.gz latest.json CHANGELOG.md; do
    if test -f "$dest/$asset"; then cmp "$asset" "$dest/$asset"; else install -m644 "$asset" "$dest/$asset"; fi
done
install -m755 remote-web "$dest/web.next"
"$dest/web.next" -dir "$base/releases" -version "$version" -check
mv "$dest/web.next" "$dest/remote-web"
printf 'VERSION=%s\n' "$version" > "$dest/version.env"
chmod 644 "$dest/version.env"
old=$(readlink "$base/current" || true)
activate(){
    ln -sfn "$1" "$base/active.next"
    mv -Tf "$base/active.next" "$base/current"
}
rollback(){
    if test -n "$old"; then activate "$old"; systemctl restart remote-web; else systemctl stop remote-web; fi
}
install -m644 remote-web.service /etc/systemd/system/remote-web.service
systemctl daemon-reload
trap rollback EXIT
activate "$dest"
systemctl restart remote-web
curl --retry 6 --retry-connrefused --retry-delay 1 -fsS http://127.0.0.1:8784/api/updates/v1/latest | cmp - latest.json
systemctl enable remote-web
trap - EXIT
if test -n "${1:-}"; then
    conf=$(readlink -f "$1")
    test -f "$conf"
    backup=$(mktemp -d /var/backups/remote-web-XXXXXXXX)
    cp -p "$conf" "$backup/nginx.conf"
    snippet=/etc/nginx/snippets/remote-web.conf
    if test -f "$snippet"; then cp -p "$snippet" "$backup/snippet.conf"; fi
    revert_nginx(){
        cp -p "$backup/nginx.conf" "$conf"
        if test -f "$backup/snippet.conf"; then cp -p "$backup/snippet.conf" "$snippet"; fi
        nginx -t && systemctl reload nginx
    }
    trap revert_nginx EXIT
    install -m644 remote-web.conf "$snippet"
    if ! grep -qF "include $snippet;" "$conf"; then
        sed -i "/^[[:space:]]*listen 443 ssl;/a\    include $snippet;" "$conf"
        grep -qF "include $snippet;" "$conf"
    fi
    nginx -t
    systemctl reload nginx
    trap - EXIT
    echo "nginx backup $backup"
fi
systemctl is-active remote-web nginx
echo "Remote web $version"
