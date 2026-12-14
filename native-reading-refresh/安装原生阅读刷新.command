#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

action=${1:-both}
restore_weread=false
case "$action" in
    direct) pages=true; scroll=true; direct=true ;;
    direct-with-weread) action=direct; pages=true; scroll=true; direct=true; restore_weread=true ;;
    direct-page) pages=true; scroll=false; direct=true ;;
    both) pages=true; scroll=true; direct=false ;;
    page) pages=true; scroll=false; direct=false ;;
    scroll) pages=false; scroll=true; direct=false ;;
    remove|status) pages=false; scroll=false; direct=false ;;
    *) printf '用法：%s [both|page|scroll|direct|direct-page|direct-with-weread|remove|status] [设备地址]\n' "$0" >&2; exit 2 ;;
esac

weread_stage=
if [ "$restore_weread" = true ]; then
    weread_stage=$(bash ../my-files-weread/安装MyFiles入口.command stage-script)
fi

{
    printf "action='%s'\nrestore_weread='%s'\n" "$action" "$restore_weread"
    if [ "$restore_weread" = true ]; then
        printf 'restore_weread_entry() (\n%s\n)\n' "$weread_stage"
    fi
    cat <<'REMOTE'
set -eu
[ "$(cat /sys/devices/soc0/machine)" = "reMarkable Chiappa" ] || {
    echo "连接的设备不是 Paper Pro Move。" >&2
    exit 1
}
xovi=/home/root/xovi
dir=$xovi/exthome/qt-resource-rebuilder
plugin=$dir/native-reading-refresh.qmd
active_plugin=$xovi/services/xochitl.service/exthome/qt-resource-rebuilder/native-reading-refresh.qmd

if [ "$action" = status ]; then
    if [ -f "$plugin" ]; then
        awk '/readonly property bool nativeReading(FastPages|FastScroll|DirectTurn):/ { print $4, $5 }' "$plugin"
    else
        echo "原生阅读刷新补丁未安装。"
    fi
    exit 0
fi

if systemctl is-active --quiet remarkable-weread-app.service; then
    echo "请先退出微信读书再操作。" >&2
    exit 1
fi

if [ "$action" = remove ]; then
    rm -f "$plugin" "$active_plugin"
    echo "已撤下原生阅读刷新补丁。"
else
    expected=9a1391c4a2d26c1c364de078d37773f0464da296039097e88e475ecf807bb6b4
    actual=$(sha256sum "$(command -v xochitl)")
    [ "${actual%% *}" = "$expected" ] || {
        echo "设备固件与已核对的 Paper Pro Move 3.29.1.0 不匹配。" >&2
        exit 1
    }
    if [ ! -x "$xovi/start" ] || [ ! -d "$dir" ] ||
            [ ! -r "$xovi/extensions.d/qt-resource-rebuilder.so" ]; then
        echo "设备缺少原有的 Xovi 或 qt-resource-rebuilder。" >&2
        exit 1
    fi

    stage=$(mktemp "$dir/.native-reading-refresh.XXXXXX")
    active_stage=
    trap 'rm -f "$stage"; [ -z "$active_stage" ] || rm -f "$active_stage"' EXIT
    cat > "$stage" <<'QMD'
REMOTE
    if [ "$action" != remove ] && [ "$action" != status ]; then
        sed -e "s/__NATIVE_FAST_PAGES__/$pages/g" -e "s/__NATIVE_FAST_SCROLL__/$scroll/g" \
            -e "s/__NATIVE_DIRECT_TURN__/$direct/g" native-reading-refresh.qmd
    fi
    cat <<'REMOTE'
QMD
    chmod 644 "$stage"
    if [ "$restore_weread" = true ]; then
        restore_weread_entry
    fi
    mv -f "$stage" "$plugin"
    active_dir=$(dirname "$active_plugin")
    if [ -d "$active_dir" ] && ! cmp -s "$plugin" "$active_plugin"; then
        active_stage=$(mktemp "$active_dir/.native-reading-refresh.XXXXXX")
        cp "$plugin" "$active_stage"
        chmod 644 "$active_stage"
        mv -f "$active_stage" "$active_plugin"
    fi
    echo "已写入原生阅读刷新补丁。"
fi

if [ -x "$xovi/start" ]; then
    cd /home/root
    echo "正在重新加载原生界面……"
    "$xovi/start" </dev/null
else
    echo "请正常重启平板以完成恢复。"
fi
REMOTE
} | ssh -o ConnectTimeout=8 "root@${2:-10.11.99.1}" sh -s
