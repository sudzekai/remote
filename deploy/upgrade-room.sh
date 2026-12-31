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
cmp "$bin" "$backup/remote-room"
diff -qr "$data" "$backup/state" >/dev/null
echo "backup verified $backup"
mv -f "$bin.next" "$bin"
systemctl start remote
expected=$(tr -d '\r\n' < VERSION)
attempt=0
until curl -fs --max-time 2 http://127.0.0.1:8782/ | grep -F "\"release\":\"$expected\""; do
 attempt=$((attempt + 1))
 if [ "$attempt" -ge 60 ]; then
  echo "Room API did not become ready" >&2
  exit 1
 fi
 sleep 1
done
systemctl is-active remote nginx
trap - EXIT
echo "backup $backup"
