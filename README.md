# remarkablePM

Paper Pro Move（Chiappa）上的微信读书入口、阅读刷新和离线封面缓存。适配并核对过的版本为 reMarkable OS **3.29.1.0** 与原版 RemarkableWeRead **1.0.0**。

| 内容 | 文件 |
| --- | --- |
| My Files 底部微信读书入口，迁移旧 Settings 入口 | [入口补丁与安装脚本](my-files-weread/) |
| 原生 PDF／EPUB 翻页与滚动刷新优化 | [原生刷新补丁](native-reading-refresh/README.md) |
| 微信读书快刷与直切模式，默认每 20 页全刷 | [微信读书快刷](weread-fast-refresh/README.md) |
| 已加载封面的本地缓存与离线读取 | [封面缓存](weread-cover-cache/README.md) |
| 实现、构建、真机验证与恢复记录 | [技术说明](docs/技术说明.md) |
| 实施前的公开方案比较 | [刷新优化调研](docs/刷新优化调研.md) |

## 安装

先用原版安装包安装 RemarkableWeRead，并配置 Xovi、`qt-resource-rebuilder` 和 `qt-command-executor`。连接 USB，在 Mac 的终端从仓库根目录执行需要的命令。设备 SSH 地址默认是 `10.11.99.1`。

```bash
bash my-files-weread/安装MyFiles入口.command install
bash native-reading-refresh/安装原生阅读刷新.command direct
bash weread-fast-refresh/微信读书快刷.command direct
bash weread-cover-cache/安装封面缓存.command install
```

安装 My Files 或原生刷新补丁前，先退出微信读书并关闭原生文档。My Files 安装会安排一次 Xovi 激活，等原生界面恢复后再运行下一条需要重载原生界面的命令。微信读书快刷和封面缓存会在下次从 My Files 打开应用时生效。

```bash
bash my-files-weread/安装MyFiles入口.command status
bash native-reading-refresh/安装原生阅读刷新.command status
bash weread-fast-refresh/微信读书快刷.command status
bash weread-cover-cache/安装封面缓存.command status
```

本仓库包含补丁源码、部署所需的动态库和脚本。原版应用安装包、设备固件、缓存图片和原始诊断日志从各自来源保管。
