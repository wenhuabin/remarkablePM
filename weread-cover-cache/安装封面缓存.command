#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

action=${1:-install}
host=${2:-10.11.99.1}
case "$action" in
    install|status) ;;
    *) printf '用法：%s [install|status] [设备地址]\n' "$0" >&2; exit 2 ;;
esac

cover_sha=4e053729ec790eebb0c77fc095fb2e8045e29f2b8e32170885db37cb9c9e2daf
refresh=../weread-fast-refresh/device-refresh.sh
refresh_sha=
if [ "$action" = install ]; then
    sum=$(shasum -a 256 weread-cover-cache.so)
    [ "${sum%% *}" = "$cover_sha" ] || { echo "本地封面缓存动态库校验失败。" >&2; exit 1; }
    sum=$(shasum -a 256 "$refresh")
    refresh_sha=${sum%% *}
fi

{
    printf "action='%s'\ncover_sha='%s'\nrefresh_sha='%s'\n" "$action" "$cover_sha" "$refresh_sha"
    cat <<'REMOTE'
set -eu
[ "$(cat /sys/devices/soc0/machine)" = "reMarkable Chiappa" ] || {
    echo "连接的设备不是 Paper Pro Move。" >&2
    exit 1
}
root=/home/root/.local/share/weread-fast-refresh
app=/home/root/.local/opt/remarkable-weread/bin
service=remarkable-weread-app.service
library=$root/weread-cover-cache.so
cache=/home/root/.local/share/remarkable-weread/shelf-cover-cache

if [ "$action" = status ]; then
    if [ -r "$library" ] && cmp -s "$app/start-remarkable-weread.sh" "$root/start-managed.sh"; then
        sha256sum "$library"
    else
        echo "封面缓存尚未启用。"
    fi
    if [ -d "$cache" ]; then
        printf '本地缓存文件数：'
        find "$cache" -maxdepth 1 -type f -name '*.img' | wc -l
    fi
    pid=$(systemctl show -p MainPID --value "$service")
    case "$pid" in
        ''|0|*[!0-9]*) echo "微信读书当前未运行。"; exit 0 ;;
    esac
    if grep -Fq "$library" "/proc/$pid/maps"; then
        echo "当前微信读书已加载封面缓存动态库。"
        journalctl -b -u "$service" "_PID=$pid" --no-pager -o cat |
            awk '/^\[weread-cover-cache\] cover stored$/ { stored++ }
                /^\[weread-cover-cache\] cover served from disk$/ { hits++ }
                END { printf "本次启动写入 %d 次，本地命中 %d 次。\n", stored, hits }'
    else
        echo "当前微信读书尚未加载封面缓存动态库。"
    fi
    exit 0
fi

verify() {
    actual=$(sha256sum "$1")
    [ "${actual%% *}" = "$2" ] || { printf '文件校验失败：%s\n' "$1" >&2; exit 1; }
}

verify "$app/remarkable-weread" 5a117d08c8503bad49b65a54357cdc1698b0ae3e52550d704fe9c6262f061ac7
verify "$(command -v xochitl)" 9a1391c4a2d26c1c364de078d37773f0464da296039097e88e475ecf807bb6b4
if ! cmp -s "$app/start-remarkable-weread.sh" "$root/start-managed.sh" || [ ! -s "$root/profile" ]; then
    echo "缺少本仓库的微信读书快刷启动配置，请先安装该配置。" >&2
    exit 1
fi
current=$(sha256sum "$root/device-refresh.sh")
case "${current%% *}" in
    dfc44e52dfd8e3cc6be25402d5f38cdf2ee09f0ef8ed8b3d26952fdf8b0522db|1643aea74f79fcc59ee4b998ac37532c63b603ab0717b7e998c1ac799b4221c9|"$refresh_sha") ;;
    *) echo '当前刷新脚本版本未匹配。' >&2; exit 1 ;;
esac
while IFS= read -r symbol; do
    grep -Fq "$symbol" /usr/lib/libQt6Core.so.6 /usr/lib/libQt6Network.so.6 /usr/lib/libQt6Gui.so.6 || {
        printf '当前 Qt 缺少接口：%s\n' "$symbol" >&2
        exit 1
    }
done <<'QT_ABI'
REMOTE
    if [ "$action" = install ]; then cat qt-abi-symbols.txt; fi
    cat <<'REMOTE'
QT_ABI
stage=$(mktemp -d "$root/.cover-install.XXXXXX")
trap 'rm -f "$stage/library" "$stage/device-refresh.sh"; rmdir "$stage"' EXIT
base64 -d > "$stage/library" <<'LIBRARY'
REMOTE
    if [ "$action" = install ]; then base64 -i weread-cover-cache.so -b 76; fi
    cat <<'REMOTE'
LIBRARY
cat > "$stage/device-refresh.sh" <<'REFRESH'
REMOTE
    if [ "$action" = install ]; then cat "$refresh"; fi
    cat <<'REMOTE'
REFRESH
verify "$stage/library" "$cover_sha"
verify "$stage/device-refresh.sh" "$refresh_sha"
sh -n "$stage/device-refresh.sh"
chmod 644 "$stage/library"
chmod 755 "$stage/device-refresh.sh"
mv -f "$stage/device-refresh.sh" "$root/device-refresh.sh"
mv -f "$stage/library" "$library"
echo "封面缓存已写入。下次打开微信读书时启用。"
REMOTE
} | ssh -o ConnectTimeout=8 "root@$host" sh -s
