#!/bin/sh
set -eu
install -m755 remote-api /usr/local/bin/remote-room.next
mv -f /usr/local/bin/remote-room.next /usr/local/bin/remote-room
install -m644 remote.service /etc/systemd/system/
test -d /var/lib/private/remote-room || install -d -m700 /var/lib/private/remote-room
if ! test -f /var/lib/private/remote-room/state.json; then
 install -m600 admin-password /var/lib/private/remote-room/
fi
systemctl daemon-reload
systemctl enable remote.service
systemctl restart remote.service
sleep 1
curl -fsS http://127.0.0.1:8782/
rm -f /var/lib/private/remote-room/admin-password
cat http.conf tls.conf >/etc/nginx/sites-enabled/remote.conf
nginx -t
systemctl reload nginx
printf '#!/bin/sh\nsystemctl reload nginx\n' > /etc/letsencrypt/renewal-hooks/deploy/remote-reload-nginx
chmod 755 /etc/letsencrypt/renewal-hooks/deploy/remote-reload-nginx
sleep 1
curl -fsS --resolve remote.example.com:443:127.0.0.1 https://remote.example.com/
