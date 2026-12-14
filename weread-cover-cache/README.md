# 微信读书封面缓存

先按 [微信读书快刷说明](../weread-fast-refresh/README.md) 安装本仓库的托管启动配置，再从仓库根目录执行。

```bash
bash weread-cover-cache/安装封面缓存.command install
bash weread-cover-cache/安装封面缓存.command status
```

补丁随微信读书启动，由独立动态库处理已有的封面请求。联网浏览书架时，成功下载且能解码的封面写入平板。下次请求同一个 URL 时优先使用本地文件。某张封面必须先成功加载一次，断网后才能显示；缓存过程没有批量预下载步骤。

缓存键是封面 URL 的 SHA-256，文件位于设备的 `/home/root/.local/share/remarkable-weread/shelf-cover-cache`。当前规则支持微信读书的 `/cover/` 地址、旧版腾讯云封面 CDN，以及 `res.weread.qq.com` 上的 `CB_…_parsecover` 地址。原有缓存可以继续读取。

验证时先联网打开书架，等目标封面正常显示，再退出微信读书、关闭平板 Wi-Fi、重开同一页。USB SSH 可以保持连接。此时 `status` 会报告磁盘文件数、当前进程是否加载插件，以及本次启动的写入和本地命中次数。一次封面可能产生多次命中。

封面库依赖托管启动配置。选择微信读书快刷的 `normal` 模式会恢复原版启动脚本。
