#!/bin/sh
# Also listen on IPv6 when the container has it. On Windows/macOS, Podman forwards
# "localhost" connections into the container over IPv6, so IPv4-only nginx would
# give "Empty reply from server". Same check the official nginx image uses.
set -e
CONF=/etc/nginx/conf.d/default.conf
if [ -f /proc/net/if_inet6 ] && ! grep -q 'listen.*\[::\]:8080' "$CONF"; then
  awk '{ print } /^[[:space:]]*listen[[:space:]]+8080;/ { print "    listen       [::]:8080;" }' "$CONF" > /tmp/default.conf
  cat /tmp/default.conf > "$CONF"
  rm -f /tmp/default.conf
  echo "$0: info: enabled IPv6 listen on [::]:8080"
fi
