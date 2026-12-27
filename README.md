# SBE1V1K-Lite

SBE1V1K-Lite 是 **Spectrum SBE1V1K / Askey RTQ7300T**（Qualcomm IPQ9574 + 3× QCN9224，Wi-Fi 7）的精简 OpenWrt 社区固件，基于 Orangeyoo 的 SBE1V1K 开源移植与 OpenWrt / Qualcomm QSDK 14 上游代码。

> 本仓库为非官方社区固件，与 Spectrum、Charter、Askey、Qualcomm 无关。

## 主要特性

- **平台**：QSDK 14 / OpenWrt 24.10 / Linux 6.6 / 开源 ath12k
- **Wi-Fi 7**：2.4G / 5G / 6G 三频，支持 MLO、OWE 过渡与可选 Wi-Fi 7 性能模式
- **有线**：10G LAN + 2.5G WAN + 千兆 LAN
- **加速**：QCA NSS ECM/PPE 硬件转发、Turbo ACC、BBR、PPE 游戏低延迟 QoS
- **界面**：OpenWrt 原生 Bootstrap 主题、中文 LuCI、原生首页、设备管理、网络向导、无线中继、iStore 应用商店
- **代理**：Nikki + Mihomo，支持订阅、规则与 TUN/TPROXY
- **可选功能**：板载 EFR32MG21 蓝牙 LE（BlueZ / CPC）与 Docker + Home Assistant 智能家居中枢，默认关闭
- **精简**：移除 VPN、OpenClash/PassWall、SMB、DDNS 与调试工具

## 使用注意

- **Wi-Fi 7 性能模式（5G+6G MLO）与「游戏低延迟」不建议同时开启**：两者分别使用 Wi-Fi MLO 与 PPE 硬件队列 QoS，叠加时在 5G 链路上可能出现断流、视频卡顿或掉线；需要 MLO 时请把游戏低延迟设为「关闭加速」，两者与 Turbo ACC 本身不冲突。

## 版本与下载

- 发布包与更新说明见 **Releases**：<https://github.com/roooccc/SBE1V1K-Lite/releases>
- 提供 **无蓝牙 / 无智能家居中枢精简版** 与 **蓝牙 / 智能家居中枢版** 两种构建，具体差异以对应 Release 说明为准
- 刷机工具、Chainloader 与校验文件随 Release 附件提供，刷机前请先阅读对应版本的刷机说明

## 构建

构建需要 Linux 环境（推荐 WSL2 + Ubuntu 22.04/24.04）：

```bash
./release/feeds.sh
cp release/config/sbe1v1k.seed .config
make defconfig
make -j"$(nproc)"
```

也可使用发布脚本：

```bash
./release/build.sh --allow-dirty -j"$(nproc)"
```

构建与校验脚本位于 `release/`，测试位于 `release/tests/`。

智能家居离线包（不随固件发布，需在装有 Docker 且可联网的 Linux 主机运行）：

```bash
./release/mk-smarthome-pack.sh [output.tar]             # 默认：Home Assistant + Xiaomi Home
./release/mk-smarthome-pack.sh --with-exm [output.tar]  # 个人自用 opt-in，含许可受限的 esphome-xiaomi-mesh
```

默认包不包含 `elvin-li/esphome-xiaomi-mesh`；所有上游来源固定到 commit/digest 并校验 sha256，许可证结论见包内 `NOTICE` 与 [`ATTRIBUTION.md`](ATTRIBUTION.md)。`--with-exm` 仅限个人非商业自有硬件原样自用，不得再分发。

## 默认登录

- 管理地址：`http://192.168.30.1`
- 用户名：`root`
- 初始密码：`password`（登录后请立即修改）

## 来源与许可证

本仓库基于 Orangeyoo SBE1V1K 社区固件衍生，原项目及上游组件适用其原有版权与许可证。详见 [`ATTRIBUTION.md`](ATTRIBUTION.md)、[`COPYING`](COPYING) 与 [`LICENSES/`](LICENSES/)。
