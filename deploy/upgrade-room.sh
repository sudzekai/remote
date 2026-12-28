#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")"
bin=/usr/local/bin/remote-room
data=/var/lib/private/remote-room
test -s "$data/remote.db"
install -d -m700 /var/backups/remote
backup=$(mktemp -d /var/backups/remote/pre-upgrade-XXXXXXXX)
install -m755 remote-api "$bin.next"
cp -p "$bin" "$backup/remote-room"
rollback() {
 systemctl stop remote || true
 cp -p "$backup/remote-room" "$bin.next"
 mv -f "$bin.next" "$bin"
 systemctl start remote
 echo "rollback active" >&2
}
trap rollback EXIT
systemctl stop remote
cp -a "$data" "$backup/state"
mv -f "$bin.next" "$bin"
systemctl start remote
sleep 2
curl -fsS http://127.0.0.1:8782/ | grep -F "\"release\":\"$(tr -d '\r\n' < VERSION)\""
systemctl is-active remote nginx
trap - EXIT
echo "backup $backup"
