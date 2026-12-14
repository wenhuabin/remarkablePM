#!/bin/sh
set -eu

root=/home/root/.local/share/weread-fast-refresh
original=$root/start-original.sh
# Repeated taps while the service is already starting or running are harmless.
state=$(systemctl show -p ActiveState --value remarkable-weread-app.service)
case "$state" in
    active|activating|reloading) exit 0 ;;
esac

if ! "$root/device-refresh.sh" apply; then
    echo "微信读书快刷未能启用，正在恢复普通模式。" >&2
    "$root/device-refresh.sh" clear
fi
exec "$original" "$@"
