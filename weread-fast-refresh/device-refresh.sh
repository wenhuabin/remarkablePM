#!/bin/sh
set -eu

root=/home/root/.local/share/weread-fast-refresh
app=/home/root/.local/opt/remarkable-weread
service=remarkable-weread-app.service
dropin_dir=/run/systemd/system/$service.d
dropin=$dropin_dir/70-weread-fast-refresh.conf
stock_launcher_sha=8fa38f84242cce01f9e6ef547e075a166d8d61255e3df8f9e1292d9876c337e8

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

verify() {
    [ -f "$1" ] || fail "找不到 $1"
    sum=$(sha256sum "$1")
    [ "${sum%% *}" = "$2" ] || fail "文件与已验证版本不匹配：$1"
}

validate() {
    [ "$(cat /sys/devices/soc0/machine)" = "reMarkable Chiappa" ] ||
        fail "连接的设备不是 Paper Pro Move。"
    for path in "$dropin_dir/90-rmtool-fast.conf" "/etc/systemd/system/$service.d/90-rmtool-fast.conf"; do
        [ ! -e "$path" ] || fail "检测到 rmtool 的快刷配置，请先在 rmtool 里切回普通模式。"
    done
    verify "$(command -v xochitl)" 9a1391c4a2d26c1c364de078d37773f0464da296039097e88e475ecf807bb6b4
    verify "$app/bin/remarkable-weread" 5a117d08c8503bad49b65a54357cdc1698b0ae3e52550d704fe9c6262f061ac7
    verify "$app/systemd/$service" 5ae39c435f1f47e34f2805b6eb8c0cbdeca398ff22d99c7a572321380547b185

    qt_display=/usr/lib/plugins/scenegraph/libqsgepaper.so
    qt_core=/usr/lib/libQt6Core.so.6
    qt_gui=/usr/lib/libQt6Gui.so.6
    for symbol in \
        '_ZN16EPScreenModeItemC1EP10QQuickItem' \
        '_ZN16EPScreenModeItem7setModeENS_4ModeE' \
        '_ZN15EPScreenModeMap16setModeForRegionERK7QRegion12EPScreenMode'; do
        grep -Fq "$symbol" "$qt_display" || fail "显示库缺少快刷所需的接口：$symbol"
    done
    for symbol in \
        '_ZN11QMetaObject8activateEP7QObjectPKS_iPPv' \
        '_ZNK11QMetaObject9classNameEv' \
        '_ZNK7QRegion12boundingRectEv'; do
        if ! grep -Fq "$symbol" "$qt_core" && ! grep -Fq "$symbol" "$qt_gui"; then
            fail "Qt 库缺少快刷所需的接口：$symbol"
        fi
    done
}

case "${1:-}" in
    validate)
        validate
        ;;
    clear)
        if [ -f "$dropin" ]; then
            rm -f "$dropin"
            systemctl daemon-reload
        fi
        ;;
    apply)
        IFS=' ' read -r mode_id pages < "$root/profile"
        case "$mode_id" in 1|2|3) ;; *) fail "快刷模式无效。" ;; esac
        case "$pages" in
            8) shim_sha=d4b9da9b8114647f2860c4290bc0383323d7bc003511f3a0a30ab469057e1217 ;;
            0|5|10|20|30) shim_sha=5e1f04ad8f98a32cb0c68d7567f8dc13044cd2e5d8425f8afb7800bf96207b7b ;;
            *) fail "完整刷新间隔无效。" ;;
        esac
        shim=$root/$shim_sha.so
        validate
        verify "$root/start-original.sh" "$stock_launcher_sha"
        verify "$shim" "$shim_sha"
        if [ "$mode_id" = 3 ]; then
            case "$pages" in
                8|20) ;;
                *) fail "直切模式的全刷间隔可选 8 或 20 页。" ;;
            esac
            direct_shim=$root/weread-direct-turn.so
            verify "$direct_shim" b8a69761e6def92eb344c03d1569cdb81caecb63e25e75326f1957b9a24ed031
            # The direct shim sees the mode chosen by rmtool, including periodic Content requests.
            shim=$shim:$direct_shim
            mode_id=1
        fi
        cover_shim=$root/weread-cover-cache.so
        if [ -f "$cover_shim" ] && cover_sum=$(sha256sum "$cover_shim"); then
            case "${cover_sum%% *}" in
                5912d92e4ca5baf3dd12d81bba4820ed3f0a4c0f2c24389c084e86cc670432a7|4e053729ec790eebb0c77fc095fb2e8045e29f2b8e32170885db37cb9c9e2daf)
                    shim=$shim:$cover_shim ;;
                *) echo "封面缓存动态库校验失败，本次保留原有刷新模式。" >&2 ;;
            esac
        fi
        env_bin=$(command -v env)
        mkdir -p "$dropin_dir"
        staged=$(mktemp "$dropin_dir/.weread-fast.XXXXXX")
        trap 'rm -f "$staged"' EXIT
        cat > "$staged" <<CONFIG
[Service]
ExecStart=
ExecStart=$env_bin LD_PRELOAD=$shim RMTOOL_WEREAD_MODE=$mode_id RMTOOL_WEREAD_REFRESH_PAGES=$pages $app/bin/remarkable-weread -platform epaper
CONFIG
        chmod 644 "$staged"
        mv -f "$staged" "$dropin"
        # The original launcher reloads systemd after linking the unit.
        ;;
    *)
        fail "未知的快刷操作。"
        ;;
esac
