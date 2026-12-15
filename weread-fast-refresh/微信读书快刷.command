#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

mode=${1:-mono}
pages=${2:-20}
case "$mode" in
    mono) mode_id=1 ;;
    color) mode_id=2 ;;
    direct) mode_id=3 ;;
    normal|status) mode_id=0 ;;
    *) printf '用法：%s [mono|color|direct|normal|status] [0|5|8|10|20|30] [设备地址]\n' "$0" >&2; exit 2 ;;
esac
direct_sha=b8a69761e6def92eb344c03d1569cdb81caecb63e25e75326f1957b9a24ed031
if [ "$mode" = direct ]; then
    case "$pages" in
        8|20) ;;
        *) echo "直切模式的全刷间隔可选 8 或 20 页。" >&2; exit 2 ;;
    esac
    direct_sum=$(shasum -a 256 weread-direct-turn.so)
    [ "${direct_sum%% *}" = "$direct_sha" ] || { echo "本地直切动态库校验失败。" >&2; exit 1; }
fi
case "$pages" in
    8)
        shim=rmtool-weread-fast-8.so
        shim_sha=d4b9da9b8114647f2860c4290bc0383323d7bc003511f3a0a30ab469057e1217
        ;;
    0|5|10|20|30)
        shim=rmtool-weread-fast.so
        shim_sha=5e1f04ad8f98a32cb0c68d7567f8dc13044cd2e5d8425f8afb7800bf96207b7b
        ;;
    *) echo "完整刷新间隔可选 0、5、8、10、20、30 页。" >&2; exit 2 ;;
esac
if [ "$mode_id" != 0 ]; then
    local_sum=$(shasum -a 256 "$shim")
    [ "${local_sum%% *}" = "$shim_sha" ] || {
        echo "本地快刷动态库校验失败。" >&2
        exit 1
    }
fi

{
    printf "mode='%s'\nmode_id='%s'\npages='%s'\nshim_sha='%s'\n" "$mode" "$mode_id" "$pages" "$shim_sha"
    printf "direct_sha='%s'\n" "$direct_sha"
    cat <<'REMOTE'
set -eu
stage_files() {
    cat > "$stage/start-managed.sh" <<'LAUNCHER'
REMOTE
    if [ "$mode_id" != 0 ]; then cat start-weread-fast.sh; fi
    cat <<'REMOTE'
LAUNCHER
    cat > "$stage/device-refresh.sh" <<'REFRESH'
REMOTE
    if [ "$mode_id" != 0 ]; then cat device-refresh.sh; fi
    cat <<'REMOTE'
REFRESH
    base64 -d > "$stage/$shim_sha.so" <<'PAYLOAD'
REMOTE
    if [ "$mode_id" != 0 ]; then base64 -i "$shim" -b 76; fi
    cat <<'REMOTE'
PAYLOAD
REMOTE
    if [ "$mode_id" = 3 ]; then
        cat <<'REMOTE'
    base64 -d > "$stage/weread-direct-turn.so" <<'DIRECT_PAYLOAD'
REMOTE
        base64 -i weread-direct-turn.so -b 76
        cat <<'REMOTE'
DIRECT_PAYLOAD
REMOTE
    fi
    cat <<'REMOTE'
}

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

[ "$(cat /sys/devices/soc0/machine)" = "reMarkable Chiappa" ] ||
    fail "连接的设备不是 Paper Pro Move。"

root=/home/root/.local/share/weread-fast-refresh
launcher=/home/root/.local/opt/remarkable-weread/bin/start-remarkable-weread.sh
original=$root/start-original.sh
service=remarkable-weread-app.service
dropin=/run/systemd/system/$service.d/70-weread-fast-refresh.conf
stock_sha=8fa38f84242cce01f9e6ef547e075a166d8d61255e3df8f9e1292d9876c337e8

if [ "$mode" = status ]; then
    if [ -f "$root/profile" ] && cmp -s "$launcher" "$root/start-managed.sh"; then
        IFS=' ' read -r saved_mode saved_pages < "$root/profile"
        case "$saved_mode" in
            1) saved_mode=黑白快刷 ;;
            2) saved_mode=彩色快刷 ;;
            3) saved_mode=直切 ;;
        esac
        printf '下次启动：%s，完整刷新间隔 %s 页。\n' "$saved_mode" "$saved_pages"
    else
        echo "微信读书启动前自动快刷未启用。"
    fi
    pid=$(systemctl show -p MainPID --value "$service")
    case "$pid" in
        ''|0|*[!0-9]*)
            echo "微信读书当前未运行。请打开微信读书后再查询实际模式。"
            exit 0
            ;;
    esac
    maps=/proc/$pid/maps
    if [ ! -r "$maps" ]; then
        echo "进程状态正在变化，请重新查询。"
        exit 0
    fi
    if ! grep -Fq "/weread-fast-refresh/" "$maps" &&
            ! grep -Fq "/rmtool-weread-fast.so" "$maps"; then
        echo "当前微信读书进程未加载快刷库。"
        exit 0
    fi
    echo "当前微信读书进程已加载快刷库。"
    actual=$(journalctl -u "$service" -b "_PID=$pid" --no-pager -o cat |
        awk '/^\[rmtool-weread-fast\] mode=[12] refresh_pages=[0-9]+$/ { result = $0 } END { if (result) print result }')
    case "$actual" in
        *"mode=1 refresh_pages="*) actual_mode=黑白快刷 ;;
        *"mode=2 refresh_pages="*) actual_mode=彩色快刷 ;;
        *) echo "当前进程还未记录显示模式，翻一页后可再查询。"; exit 0 ;;
    esac
    printf '当前进程：%s，完整刷新间隔 %s 页。\n' "$actual_mode" "${actual##*=}"
    if grep -Fq "/weread-fast-refresh/weread-direct-turn.so" "$maps"; then
        echo "当前微信读书进程已加载直切模式。"
        journalctl -u "$service" -b "_PID=$pid" --no-pager -o cat |
            awk '/^\[weread-direct-turn\] pagination Mono -> Pen$/ { turns++ }
                /^\[weread-direct-turn\] retained Content request$/ { full++ }
                END { printf "本次启动已记录直切 %d 次，保留 Content 请求 %d 次。\n", turns, full }'
    fi
    exit 0
fi

state=$(systemctl show -p ActiveState --value "$service")
case "$state" in
    inactive|failed) ;;
    *) fail "当前服务状态为 $state。请先在平板上退出微信读书。" ;;
esac

launcher_sum=$(sha256sum "$launcher")
launcher_sha=${launcher_sum%% *}
if [ "$launcher_sha" != "$stock_sha" ] &&
        ! cmp -s "$launcher" "$root/start-managed.sh"; then
    fail "当前微信读书启动脚本已被其他方式修改，请先恢复原版。"
fi
if [ -e "$original" ]; then
    original_sum=$(sha256sum "$original")
    [ "${original_sum%% *}" = "$stock_sha" ] || fail "备份的原版启动脚本校验失败。"
elif [ "$launcher_sha" != "$stock_sha" ]; then
    fail "找不到原版启动脚本备份。"
fi

staged_launcher=
stage=
cleanup() {
    [ -z "$staged_launcher" ] || rm -f "$staged_launcher"
    [ -z "$stage" ] || rm -rf "$stage"
}
trap cleanup EXIT

if [ "$mode" = normal ]; then
    if [ -f "$dropin" ]; then
        rm -f "$dropin"
    fi
    systemctl daemon-reload
    if [ "$launcher_sha" != "$stock_sha" ]; then
        staged_launcher=$(mktemp "$(dirname "$launcher")/.weread-launch.XXXXXX")
        cp "$original" "$staged_launcher"
        chmod 755 "$staged_launcher"
        mv -f "$staged_launcher" "$launcher"
    fi
    rm -f "$root/profile"
    echo "已切回普通模式，后续启动使用原版启动脚本。"
    exit 0
fi

mkdir -p "$root"
stage=$(mktemp -d "$root/.setup.XXXXXX")
stage_files
uploaded_sum=$(sha256sum "$stage/$shim_sha.so")
[ "${uploaded_sum%% *}" = "$shim_sha" ] || fail "上传的快刷动态库校验失败。"
if [ "$mode_id" = 3 ]; then
    uploaded_direct=$(sha256sum "$stage/weread-direct-turn.so")
    [ "${uploaded_direct%% *}" = "$direct_sha" ] || fail "上传的直切动态库校验失败。"
    chmod 644 "$stage/weread-direct-turn.so"
fi
chmod 755 "$stage/start-managed.sh" "$stage/device-refresh.sh"
chmod 644 "$stage/$shim_sha.so"
"$stage/device-refresh.sh" validate

if [ ! -f "$original" ]; then
    cp -p "$launcher" "$stage/start-original.sh"
    mv -f "$stage/start-original.sh" "$original"
fi

printf '%s %s\n' "$mode_id" "$pages" > "$stage/profile"
staged_launcher=$(mktemp "$(dirname "$launcher")/.weread-launch.XXXXXX")
cp "$stage/start-managed.sh" "$staged_launcher"
chmod 755 "$staged_launcher"

mv -f "$stage/device-refresh.sh" "$root/device-refresh.sh"
mv -f "$stage/$shim_sha.so" "$root/$shim_sha.so"
if [ "$mode_id" = 3 ]; then
    mv -f "$stage/weread-direct-turn.so" "$root/weread-direct-turn.so"
fi
mv -f "$stage/profile" "$root/profile"
mv -f "$stage/start-managed.sh" "$root/start-managed.sh"
mv -f "$staged_launcher" "$launcher"
printf '已设置 %s 模式，完整刷新间隔 %s 页。\n' "$mode" "$pages"
echo "以后每次由原有入口启动微信读书时都会应用该配置，整机重启后也会生效。"
REMOTE
} | ssh -o ConnectTimeout=8 "root@${3:-10.11.99.1}" sh -s
