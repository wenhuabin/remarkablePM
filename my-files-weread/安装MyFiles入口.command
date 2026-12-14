#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

action=${1:-install}
reload=true
emit_only=false
case "$action" in
    install|remove|status|activate|recover) ;;
    stage-script) action=install; reload=false; emit_only=true ;;
    *) printf '用法：%s [install|remove|status|activate|recover] [设备地址]\n' "$0" >&2; exit 2 ;;
esac
if [ "$action" = install ]; then
    test -s WeReadMyFilesAction.qml && test -s weread-my-files.qmd || {
        echo "缺少 My Files 入口文件。" >&2
        exit 1
    }
fi

emit_remote() {
    printf "action='%s'\nreload='%s'\n" "$action" "$reload"
    cat <<'REMOTE'
set -eu
cd /home/root
[ "$(cat /sys/devices/soc0/machine)" = "reMarkable Chiappa" ] || {
    echo "连接的设备不是 Paper Pro Move。" >&2
    exit 1
}
xovi=/home/root/xovi
dir=$xovi/exthome/qt-resource-rebuilder
service_dir=$xovi/services/xochitl.service/exthome/qt-resource-rebuilder
plugin=$dir/weread-my-files.qmd
old_plugin=$dir/weread-settings.qmd
ui=/home/root/.local/share/weread-my-files
component=$ui/WeReadMyFilesAction.qml
activation_unit=weread-xovi-activate

entry_extensions_loaded() {
    pid=$(systemctl show -p MainPID --value xochitl.service) || return 1
    case "$pid" in ''|0|*[!0-9]*) return 1 ;; esac
    maps=/proc/$pid/maps
    [ -r "$maps" ] && grep -q 'qt-resource-rebuilder' "$maps" &&
        grep -q 'qt-command-executor' "$maps"
}

activation_pending() {
    systemctl is-active --quiet "$activation_unit.timer" ||
        systemctl is-active --quiet "$activation_unit.service"
}

queue_activation() {
    systemd-run --unit="$activation_unit" --collect \
        --on-active=3s --timer-property=AccuracySec=100ms \
        --property=Type=oneshot --property=TimeoutStartSec=45s \
        --working-directory=/home/root "$xovi/start"
    echo "已在平板上安排 Xovi 激活。原生界面恢复后请打开 My Files。"
}

if [ "$action" = status ]; then
    echo "设备上的 My Files 插件和启动组件"
    for path in "$plugin" "$service_dir/weread-my-files.qmd" "$component"; do
        if [ -r "$path" ]; then
            sha256sum "$path"
        else
            echo "缺少或无法读取 $path"
        fi
    done
    echo "本次开机的 Xovi 激活任务记录"
    journalctl -b -u "$activation_unit.timer" -u "$activation_unit.service" --no-pager -n 20 || true
    printf '开机标识：'
    cat /proc/sys/kernel/random/boot_id
    awk '{print "开机已运行 " int($1) " 秒"}' /proc/uptime
    echo "设备固件和 Xovi 运行文件"
    awk -F= '/^(IMG_VERSION|VERSION_ID)=/ { print }' /etc/os-release
    sha256sum "$(command -v xochitl)"
    for path in "$xovi/start" "$xovi/rebuild_hashtable" \
        "$dir/hashtab" "$service_dir/hashtab" \
        "$xovi/extensions.d/qt-resource-rebuilder.so" \
        "$xovi/extensions.d/qt-command-executor.so" \
        "$xovi/services/xochitl.service/extensions.d/qt-resource-rebuilder.so" \
        "$xovi/services/xochitl.service/extensions.d/qt-command-executor.so"; do
        if [ -s "$path" ]; then
            ls -l "$path"
        else
            echo "缺少、为空或无法读取 $path"
        fi
    done
    if [ -r "$xovi/start" ]; then
        echo "Xovi 启动脚本中的服务和加载设置"
        grep -nE 'systemctl|mount|reboot|hashtab|XOVI_ROOT|LD_PRELOAD|QML_DISABLE_DISK_CACHE' "$xovi/start" |
            head -n 35 || true
    fi
    echo "最近的开机记录"
    journalctl --list-boots --no-pager | tail -n 4 || true
    for boot in -1 0; do
        echo "开机 $boot 的界面错误和重启记录"
        journalctl -b "$boot" -u xochitl.service -u "$activation_unit.service" --no-pager -n 450 |
            grep -Ei 'hashtab|qmldiff|xovi|preload|panic|abort|failed|dumped|restart|reboot|CreateMenu' |
            tail -n 45 || true
    done
    pid=$(systemctl show -p MainPID --value xochitl.service)
    case "$pid" in
        ''|0|*[!0-9]*) echo "原生界面当前未运行。"; exit 0 ;;
    esac
    echo "当前原生界面进程 PID $pid"
    if [ -r "/proc/$pid/environ" ]; then
        tr '\000' '\n' < "/proc/$pid/environ" |
            awk -F= '$1 == "XOVI_ROOT" || $1 == "QML_DISABLE_DISK_CACHE" || $1 == "QT_RESOURCE_REBUILDER_PATH"'
    fi
    if ! grep -q 'qt-resource-rebuilder' "/proc/$pid/maps"; then
        echo "当前原生界面未加载 Xovi 的 QML 插件。"
        exit 0
    fi
    if ! grep -q 'qt-command-executor' "/proc/$pid/maps"; then
        echo "当前原生界面未加载微信读书入口所需的 CommandExecutor。"
    fi
    echo "当前界面的插件加载记录"
    journalctl -b "_PID=$pid" --no-pager |
        grep -Ei 'weread-my-files|WeReadMyFilesAction|WeRead My Files|CreateMenu\.qml|CommandExecutor|qmldiff.*(Iterating|Error|Failed)' |
        tail -n 50 || true
    exit 0
fi

if systemctl is-active --quiet remarkable-weread-app.service; then
    echo "请先退出微信读书再重新加载原生界面。" >&2
    exit 1
fi

if [ "$action" = remove ]; then
    rm -f "$plugin" "$service_dir/weread-my-files.qmd" "$component"
    echo "已移除 My Files 的微信读书入口。"
    if [ -x "$xovi/start" ]; then
        exec "$xovi/start" </dev/null
    fi
    echo "如果界面仍显示入口，请重启平板。"
    exit 0
fi

expected=9a1391c4a2d26c1c364de078d37773f0464da296039097e88e475ecf807bb6b4
actual=$(sha256sum "$(command -v xochitl)")
[ "${actual%% *}" = "$expected" ] || {
    echo "设备固件与已核对的 Paper Pro Move 3.29.1.0 不匹配。" >&2
    exit 1
}
app=/home/root/.local/opt/remarkable-weread
[ -x "$app/bin/start-remarkable-weread.sh" ] && [ -r "$app/appload/icon.png" ] || {
    echo "设备缺少微信读书启动器或图标。" >&2
    exit 1
}
if [ ! -x "$xovi/start" ] || [ ! -d "$dir" ] ||
        [ ! -r "$xovi/extensions.d/qt-resource-rebuilder.so" ] ||
        [ ! -r "$xovi/extensions.d/qt-command-executor.so" ]; then
    echo "设备缺少上次使用的 Xovi、qt-resource-rebuilder 或 qt-command-executor。" >&2
    exit 1
fi

if [ "$action" = activate ] || [ "$action" = recover ]; then
    if [ ! -s "$plugin" ] || [ ! -s "$component" ]; then
        echo "已有的 My Files 入口文件不完整，请运行一次安装命令。" >&2
        exit 1
    fi
    if activation_pending; then
        echo "Xovi 激活任务已在平板上排队或运行，请等原生界面恢复后打开 My Files。"
        exit 0
    fi
    moved_patch=false
    if [ "$action" = recover ]; then
        native_file=native-reading-refresh.qmd
        if [ -f "$dir/$native_file" ] || [ -f "$service_dir/$native_file" ]; then
            backup=$(mktemp -d "$ui/native-reading-disabled.XXXXXX")
            if [ -f "$dir/$native_file" ]; then
                mv "$dir/$native_file" "$backup/$native_file"
            fi
            if [ -f "$service_dir/$native_file" ]; then
                mv "$service_dir/$native_file" "$backup/service-$native_file"
            fi
            moved_patch=true
            echo "已停用导致界面重启的原生阅读刷新补丁。备份位于 $backup"
        fi
    fi
    if [ "$moved_patch" = false ] && entry_extensions_loaded; then
        echo "原生界面已加载两个入口所需插件。"
        exit 0
    fi
    queue_activation
    exit 0
fi

if activation_pending; then
    echo "Xovi 正在重新加载，请等界面恢复后再安装入口。" >&2
    exit 1
fi

mkdir -p "$ui"
stage=$(mktemp -d "$ui/.install.XXXXXX")
patch=
service_patch=
trap '[ -z "$patch" ] || rm -f "$patch"; [ -z "$service_patch" ] || rm -f "$service_patch"; rm -rf "$stage"' EXIT
patch=$(mktemp "$dir/.weread-my-files.XXXXXX")
cat > "$stage/action.qml" <<'QML'
REMOTE
    if [ "$action" = install ]; then cat WeReadMyFilesAction.qml; fi
    cat <<'REMOTE'
QML
cat > "$patch" <<'QMD'
REMOTE
    if [ "$action" = install ]; then cat weread-my-files.qmd; fi
    cat <<'REMOTE'
QMD
chmod 644 "$stage/action.qml" "$patch"
mv -f "$stage/action.qml" "$component"
if [ -f "$old_plugin" ]; then
    mv -f "$old_plugin" "$ui/weread-settings.qmd.disabled"
    echo "已停用旧的 Settings 侧栏入口。"
fi
mv -f "$patch" "$plugin"
if [ -d "$service_dir" ] && ! cmp -s "$plugin" "$service_dir/weread-my-files.qmd"; then
    service_patch=$(mktemp "$service_dir/.weread-my-files.XXXXXX")
    cp "$plugin" "$service_patch"
    chmod 644 "$service_patch"
    mv -f "$service_patch" "$service_dir/weread-my-files.qmd"
fi
if [ -f "$service_dir/weread-settings.qmd" ]; then
    mv -f "$service_dir/weread-settings.qmd" "$ui/weread-settings.service.qmd.disabled"
fi
echo "已写入 My Files 的微信读书入口。"
if [ "$reload" = true ]; then
    queue_activation
fi
REMOTE
}

if [ "$emit_only" = true ]; then
    emit_remote
elif [ "$action" = status ] || [ "$action" = activate ] || [ "$action" = recover ] || [ "$action" = install ]; then
    umask 077
    log=$(mktemp "./MyFiles-诊断.XXXXXX")
    echo "本次输出将保存到 $PWD/${log#./}"
    {
        if [ "$action" = status ]; then
            echo "Mac 上的入口文件"
            shasum -a 256 weread-my-files.qmd WeReadMyFilesAction.qml
        fi
        emit_remote | ssh -o ConnectTimeout=8 "root@${2:-10.11.99.1}" sh -s
    } 2>&1 | tee "$log"
else
    emit_remote | ssh -o ConnectTimeout=8 "root@${2:-10.11.99.1}" sh -s
fi
