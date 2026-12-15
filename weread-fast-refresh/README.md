# 微信读书快刷试验

适用机型为 Paper Pro Move（Chiappa），固件 3.29.1.0，应用为原版 RemarkableWeRead 1.0.0。

先退出微信读书，连接 USB 并在 Mac 终端运行以下命令。SSH 密码按终端提示输入。配置生效后可从原来的入口打开微信读书。

| 命令 | 操作 |
| --- | --- |
| `bash 微信读书快刷.command` | 黑白快刷，每 20 页保留一次完整刷新 |
| `bash 微信读书快刷.command direct` | 使用已在这台 Move 上试过的普通翻页波形，每 20 页全刷 |
| `bash 微信读书快刷.command color` | 彩色快刷，每 20 页全刷 |
| `bash 微信读书快刷.command status` | 显示下次启动的设置，并检查当前微信读书进程实际加载的快刷库和模式 |
| `bash 微信读书快刷.command normal` | 退出微信读书后恢复原版启动脚本和普通模式 |

黑白和彩色快刷可选 5、8、10、20、30 页，0 表示关闭定期清理。直切模式可选 8 或 20 页。rmtool 通过翻页信号和整屏更新识别页数，快速连翻时可能与手势次数有差异。

直切模式只在翻页信号后匹配到实测的正文刷新区域时，将该次黑白快刷切到 `Pen` 波形。rmtool 放行的 `Content` 请求仍交给系统处理。动态库对应源码为 `direct-turn.c`。

设置保存在设备用户目录。原有入口，包括 My Files，只要调用原有启动脚本，就会在启动前核对环境并重新生成运行时快刷设置。整机重启后也会在下一次启动微信读书时应用。兼容性检查失败时，启动器会清理自己的运行时设置并尝试使用普通模式。官方应用本体、服务单元和退出恢复流程沿用原版。原版启动脚本备份在 `/home/root/.local/share/weread-fast-refresh/start-original.sh`。

## 上游来源

`rmtool-weread-fast.so` 与随附的许可来自 rmtool 源码快照，原版动态库的 SHA-256 已与该快照内 Paper Pro Move 3.29.1.0 清单核对。8 页模式使用本地派生库，`build-refresh-8.py` 在核对原版哈希后将原版 5 页分支改为 8 页，`fast_refresh.cpp` 的 `WEREAD_EIGHT_PAGE_VARIANT` 定义描述了对应的源码变更。选择 5、10、20、30 页时仍加载上游库。 [快刷源文件和构建定义](https://github.com/pretenderlu/rmtool/tree/7a36df0ed5980d543416c6854d431cc1eef54e27/weread-launcher/native) · [固件资源清单](https://github.com/pretenderlu/rmtool/blob/7a36df0ed5980d543416c6854d431cc1eef54e27/weread-launcher/manifest.json)
