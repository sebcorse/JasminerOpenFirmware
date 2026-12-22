# JasminerOpenFirmware

[English](README.md) · [Русский](README.ru.md) · 中文

**适用于 Jasminer X16-Q 的可直接刷入的固件：开源挖矿程序，无抽水。**

本固件基于 Sunlune 官方固件，将其中的挖矿程序替换为
[jasre](https://github.com/sebcorse/jasminer)（一个开源重写的挖矿程序），并改进了
Miner 页面。下载镜像，在矿机网页上刷入，填好矿池即可。

- **无抽水（无开发者费用）：** 所有份额都提交到你自己的矿池。
- **保留 SSH：** 与官方固件一样，可通过 SSH 以 root 身份登录。
- **为 ETHW 的 DAG 腾出更多内存：** 从纪元 840 起，DAG 与其缓存已无法同时放进芯片内存；
  jasre 把缓存占用的内存还给 DAG。
- **同时挖两个矿池：** 三颗芯片可以各自挖不同的矿池或不同的币（ETHW 和 ETC）。
- **按你设定的阈值切换到 ETC：** 芯片内存放不下完整的 ETHW DAG 时，部分哈希会出错；
  当错误率超过你设定的阈值（默认 70%）时，该芯片转去挖 ETC（ETC 的 DAG 放得下）。
- **每颗芯片单独设置频率和电压**，或所有芯片使用同一个工作模式。
- **开放：** 挖矿程序的源代码和镜像的构建方法均已公开。

> **风险自负。** 挖矿程序会设置芯片的频率和电压，设置不当可能损坏芯片。本项目与
> Sunlune 或 Jasminer 无任何关联，仅在 X16-Q 上测试过。

## 安装

1. 从 [Releases](https://github.com/sebcorse/JasminerOpenFirmware/releases) 下载
   `JasminerOpenFirmware-X16-Q-<版本>.tar.gz`。不要解压。
2. 在浏览器中输入矿机的 IP 地址打开矿机网页，进入 **Upgrade** 页面。
3. 保持勾选 **Keep Settings**，以保留矿池和其他设置。选择文件并开始升级。
4. **在矿机重启之前不要离开该页面。** 镜像写入后，由页面本身让矿机重启：如果过早离开，
   矿机会继续运行旧固件，直到下次重启。遇到这种情况，请在 **Reboot** 页面重启矿机。
5. 重启后，首页显示 `Firmware: <版本>`。打开 **Miner** 页面，检查矿池设置，并在
   Advanced 中检查时区（默认 Europe/Paris）。

![Miner 页面（示例矿池）](docs/miner-page.png)

从官方固件刷入本镜像的方式相同：官方固件的 Upgrade 页面会解压压缩包并运行其中的
`runme.sh`，该脚本就是 Sunlune 原版脚本，未作任何修改。

每次启动后需要几分钟芯片才开始挖矿：先进行内存测试，再生成 DAG（ETHW 实测最快为
3 分 13 秒，使用缓存服务器，见下文）。

### 矿池

Miner 页面有两个矿池组，每组有一个主矿池和一个备用矿池，每颗芯片属于其中一组。
只挖一种币时，填写第一组，三颗芯片都留在该组即可。

当芯片内存放不下完整的 ETHW DAG 时，它算出的部分哈希会出错。当错误率达到
**ETC Switch** 设定的值（Advanced 中，默认 70%）时，该芯片会转到矿池地址中含有 `etc`
的那一组（ETC 的 DAG 放得下），直到下次启动。如有需要，请在第二组填写 ETC 矿池；
没有 ETC 矿池时，该芯片将被搁置。设为 0 时，只要芯片放不下 DAG 就立即切换。

### SSH

与官方固件一样，SSH 保持开放：`ssh root@<矿机 IP>`，密码 `root`。Admin 页面不会修改该密码。
请把矿机留在局域网内，切勿将 22 端口从互联网映射到矿机。

### 缓存服务器（可选）

每次启动时，挖矿程序会自己计算 ethash 缓存，约需 150 秒。如果你的局域网中有机器提供
该缓存（协议见 [jasre 的 README](https://github.com/sebcorse/jasminer#the-ethash-cache-server-optional)），
请在 **Cache Server**（Advanced）中填写其地址，缓存约 4 秒即可获取。否则请留空。

### 更快的启动

| | 官方固件 | JasminerOpenFirmware（使用缓存服务器） |
|---|---|---|
| 启动到三颗芯片开始挖 ETHW | 4 分 18 秒至 4 分 51 秒 | 3 分 14 秒至 3 分 46 秒 |
| ethash 缓存 | 在矿机上计算 | 3.4 至 5.8 秒下载完成 |

在我们自己的矿机上测得：官方固件为 2026 年 8 月、纪元 840 之前的两次启动，从连接矿池开始计时
（连接矿池比启动稍晚）；JasminerOpenFirmware 为 2026 年 10 月、纪元 841 时 20 次启动中的
17 次（其余三次分别为 2 分 32 秒、4 分 12 秒和 7 分 43 秒）。

除了缓存服务器，启动之所以快，是因为三颗芯片和处理器的两个核心同时工作：

- **内存测试（DFT）：** 12 个测试引擎（3 颗芯片 × 4 个 mesh）同时运行，约 30 秒；
  逐个运行则需约 300 秒。
- **crossbar 填充（CBSC）：** 约 10 秒，原版需 91 秒；去掉了每个数据块后 1 毫秒的停顿，
  改为等每颗芯片就绪后再发下一块。
- **ETHW DAG 的末尾**（自纪元 840 起由处理器写入）：每个节点只计算一次，同时写入所有芯片；
  一个核心提前计算，另一个核心负责写入。
- **ETC 优先：** 同时挖 ETHW 和 ETC 的矿机上，ETC 芯片无需等待 ETHW 芯片即可开始挖矿
  （我们测试中为启动后 1 分 56 秒）。
- **芯片缓存生成出错时**，每次 5 秒重建，最多六次（原版为三次），之后才由处理器写入（约 4 分钟）。
- **空的板卡插槽**只探测一次：X16-Q 只有一块板卡。

## 刷回官方固件

用同样的方法，在 **Upgrade** 页面刷入 Sunlune 官方固件包：

| | |
|---|---|
| 文件 | `JasMiner-X16-Q-20241014-141748.tar.gz` |
| SHA-256 | `cdb83ae09da92b40375589c15e4cac162bb19f38f6272ac026a8f34076b23806` |

## 与官方固件的区别

- `/usr/bin/jasminer.elf` 为 jasre：参见
  [jasre 的改进](https://github.com/sebcorse/jasminer#what-it-changes)（英文）。
- Miner 页面：两个矿池组、按芯片设置频率和电压或使用工作模式、ETC Switch、
  Bank Acceptance、Cache Server、Timezone。
- 默认时区为 Europe/Paris，而不是中国时间。
- 无 Wi-Fi：删除了 Wi-Fi 页面和热点功能，矿机使用以太网口。
- 更少的服务：关闭了 NFS、rpcbind 和 inetd（telnet、ftp）。Admin 页面只修改网页密码，
  不修改系统的 root 密码。
- 删除了快速矿池设置页面（由 Miner 页面代替）和日志下载功能。
- 删除了 Sunlune 的内存修复库（`librepairarm.so`）：jasre 有自己的实现。

其余部分均为 Sunlune 官方固件 20241014-141748，未作修改。

## 自行构建镜像

需要 Linux（已在 Ubuntu 24.04 上测试）、sudo 和 `u-boot-tools`、上述官方固件包，以及
[jasre 的 README](https://github.com/sebcorse/jasminer#what-you-need) 中列出的工具。

```sh
# 1. jasre，使用该版本的标签
git clone --branch 20261026-1 https://github.com/sebcorse/jasminer.git
cd jasminer
tools/prepare_build.sh ~/Downloads/JasMiner-X16-Q-20241014-141748.tar.gz
make                       # -> build/jasre
cd ..

# 2. 镜像
git clone https://github.com/sebcorse/JasminerOpenFirmware.git
JasminerOpenFirmware/build_image.sh ~/Downloads/JasMiner-X16-Q-20241014-141748.tar.gz \
    jasminer/build/jasre 20261026-1
# -> JasminerOpenFirmware-X16-Q-20261026-1.tar.gz
```

该脚本拒绝使用其他任何基础固件包，也拒绝生成超出 NAND 写入区域大小的镜像。

发布版 20261026-1 的镜像可以复现：文件完全相同，只有 `/etc/machine` 中的构建日期不同。
其中的 jasre 与用 `arm-linux-gnueabihf-gcc` 13.3.0-6ubuntu2~24.04.1 编译该标签的结果逐字节
相同；使用更新的编译器包时，只有编译器版本字符串和 build ID 不同。

## 仓库内容

| 路径 | 内容 |
|---|---|
| `build_image.sh` | 用官方固件包和 jasre 构建镜像。 |
| `overlay/` | 我们的文件，按放入镜像时的样子存放：网页、CGI、脚本。 |
| `remove.txt` | 镜像中删除的官方文件。 |
| `docs/` | 本 README 的配图。 |

## 捐赠

JasminerOpenFirmware 和 jasre 免费且无抽水。如果你觉得它们有用，欢迎用 ETHW 捐赠：

`0x928D9302A37686Ece967816B81d35824200A3976`

## 许可证

GPL-3.0-or-later，见 [LICENSE](LICENSE)。Copyright (C) 2026 sebcorse。

`overlay/` 中的部分文件是 Sunlune 官方固件文件的修改版。发布的镜像包含 Sunlune 官方系统，
除上述内容外未作修改；其中的 jasre 采用 GPL-3.0-or-later 许可，源代码见
[sebcorse/jasminer](https://github.com/sebcorse/jasminer)。
Jasminer 和 Sunlune 是其各自所有者的商标。

本文译自英文；如有出入，以 [README.md](README.md) 为准。
