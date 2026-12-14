# SBE1V1K-Lite

SBE1V1K-Lite 是 Spectrum SBE1V1K / Askey RTQ7300T（Qualcomm IPQ9574 + 3× QCN9224，Wi-Fi 7）的裁剪版社区固件。它基于 Orangeyoo 的 SBE1V1K 开源移植，以及 OpenWrt / Qualcomm QSDK 14 上游代码。

> 本仓库是非官方社区固件，与 Spectrum、Charter、Askey、Qualcomm 无关。
>
> 1.3.0 是精简版：移除 Docker、PassWall、HAProxy、yq；需要这些功能请用 1.2.1。

> **刷机工具在 Releases 的 Assets 里：** [Releases](https://github.com/roooccc/SBE1V1K-Lite/releases) 页面的 **Assets** 直接提供 Windows 刷机工具 `SBE1V1K-Flasher.exe`（903,168 字节），不用自己编译。同一批 Assets 还包含固件 `sbe1v1k-1.3.0-sysupgrade.bin`、Chainloader `wiro-uboot-webfix1.9c-sbe1v1k-chainloader.itb`、安装说明 `SBE1V1K-Lite-1.3.0-install-zh.txt`、`NOTICE.txt`、`SHA256SUMS.txt` 和 `verify.txt`。源码仓库只是固件构建代码，刷机工具请从 Assets 下载。

## 保留的功能

- **平台**：QSDK 14 / OpenWrt 24.10 / Linux 6.6 / 开源 ath12k
- **Wi-Fi 7**：2.4G EHT40、5G EHT160、6G EHT320、MLO、OWE 过渡
- **有线**：10G LAN + 2.5G WAN + 千兆 LAN
- **加速**：NSS ECM/PPE 硬件转发；默认关闭 nft flowtable 与 TurboACC offload，避免和 ECM/PPE 抢加速
- **界面**：iStoreOS 基座、OpenWrt 原生 Bootstrap 主题、QuickStart 首次开机向导、中文 LuCI、软件包管理器
- **代理/分流**：OpenClash 软件包（PassWall 在 1.3.0 精简版中移除；1.2.1 仍保留）
- **网络服务**：AdBlock、DDNS、UPnP、Tailscale / ZeroTier 远程组网
- **容器**：LXC 组件（Docker 在 1.3.0 精简版中移除；1.2.1 仍保留）
- **系统**：overlay 自愈、Wi-Fi guard、原厂 MAC/LED、PPPoE PADT 清理、LAN 192.168.30.1
- **调优**：`/etc/config/sbe_tuning` 统一管理 mesh fast_xmit、CPU governor、conntrack 上限

## 已移除的功能

- **1.3.0 精简**：Docker 全套、PassWall、HAProxy、yq（需要这些功能请用 1.2.1）
- **VPN**：OpenVPN、StrongSwan IPsec、PPTP、WireGuard
- **SMB / 文件共享**：ksmbd、Samba4、luci-app-filetransfer、SFTP
- **存储 / RAID / LUKS**：NTFS-3G、dosfstools、mdadm、LVM2、cryptsetup、FUSE
- **外设**：USB 打印机/p910nd、minicom/remserial/lrzsz、Bluetooth、USB 网卡、智能卡/PKI
- **调试 / 跑分**：perf、gdb、valgrind、strace、coremark、iozone、内核 debug info、ATH_DEBUG、udebug

> 说明：复位键（gpio-keys）、PWM 状态灯、PWM 风扇、I2C 温度/压力传感器、NSS/QCA 必需组件保留，避免裁剪后硬件不可用。

## 构建

真正的固件编译需要 Linux 环境（推荐 WSL2 + Ubuntu 22.04/24.04），不能在 Windows 原生环境完成。

```bash
# 在 WSL2/Ubuntu 中
sudo apt update
sudo apt install -y build-essential clang flex bison g++ gawk \
  gcc-multilib g++-multilib gettext git libncurses5-dev libssl-dev \
  python3 python3-setuptools rsync swig unzip zlib1g-dev file wget

# 拉取固定版本的 feeds，然后按 seed 构建
./release/feeds.sh
cp release/config/sbe1v1k.seed .config
make defconfig
make -j"$(nproc)"
```

也可以使用仓库自带的发布脚本（未打 tag 时需要 `--allow-dirty`）：

```bash
./release/build.sh --allow-dirty -j"$(nproc)"
```

产物在 `bin/targets/ipq95xx/generic/`。

## 默认登录

- 管理地址：`http://192.168.30.1`
- 用户名：`root`
- 初始密码：`password`（登录后请立即修改）

## 调优（/etc/config/sbe_tuning）

Lite 把与性能、稳定性相关的几个开关集中到一个 UCI 配置文件：

```uci
config tuning 'tuning'
	option mesh_fast_xmit 'auto'        # auto / 0 / 1
	option cpufreq_governor 'ondemand'  # ondemand / performance
	option cpufreq_sampling_rate '100000'
	option cpufreq_up_threshold '30'
	option conntrack_max '65536'
```

- `mesh_fast_xmit`：`auto` 只在存在已启用的 802.11s mesh 接口时关闭 ECM fast_xmit；`0` 始终关闭；`1` 不修改。
- `cpufreq_governor`：默认 `ondemand`，100 ms 采样、30% 负载上调；`performance` 让 CPU 常驻最高频。
- `conntrack_max`：`nf_conntrack_max` 的下限；内核或板级默认更大时不会下调。

改完 `uci commit sbe_tuning` 后，用对应服务应用（不会重启网络）：

```bash
/etc/init.d/sbe-cpufreq restart
/etc/init.d/sbe-mesh-accel restart
/etc/init.d/sbe-net-tune restart
```

## 来源、版权与许可证

SBE1V1K-Lite 基于 Orangeyoo 的 SBE1V1K 开源移植以及 OpenWrt / Qualcomm QSDK 上游代码。本仓库不是 Spectrum、Charter、Askey、Qualcomm、LinkEase/iStoreOS 或 OpenWrt 的官方产品。

各文件和二进制组件继续适用其上游许可证与版权声明。本仓库原创的移植代码、设备树、构建脚本和文档，在没有其他文件级声明时采用 `GPL-2.0-or-later`；该许可不覆盖、也不重新授权第三方组件。上游许可证全文见 `COPYING`、`LICENSES/`，以及各软件包与源码目录内的声明。

### 本项目基于的上游工作（Orangeyoo）

| 位置 | 内容 |
|---|---|
| `target/linux/feeds/*/files-6.6/arch/arm64/boot/dts/qcom/ipq9574-sbe1v1k.dts` | SBE1V1K 设备树（PHY 绑定、CPR 调压、内存布局、风扇与 LED） |
| `target/linux/feeds/ipq95xx/image/generic.mk`（`Device/sbe1v1k_lite`）、`base-files/` | 镜像配方、后台升级、端口角色 |
| `package/sbe1v1k-lite-*`、`package/firmware/sbe1v1k-lite-*`、`package/sbe-*` | 出厂默认值、QuickStart 集成、射频板级数据生成、Wi-Fi 固件打包、PPPoE PADT |
| `release/` | 可复现构建、版本锁定、发布检查（gate） |
| U-Boot 分支 | 链式引导 shim、HTTP 网页恢复、恢复页 |

### 上游项目

| 项目 | 在本项目中的用途 | 许可证 |
|---|---|---|
| [OpenWrt](https://openwrt.org) | 构建系统与基础系统（24.10 线） | GPL-2.0 等，见各包 |
| Qualcomm QSDK 14（[CodeLinaro](https://git.codelinaro.org/clo/qsdk)） | IPQ95xx 平台支持、NSS/PPE、SSDK、Linux 6.6 内核树 | 见各组件（GPL-2.0 / ISC / BSD 等） |
| [Linux](https://kernel.org) / ath12k | 内核与 Wi-Fi 7 驱动 | GPL-2.0 |
| [U-Boot](https://source.denx.de/u-boot/u-boot) | 2026.08 基线、lwIP 网络栈 | GPL-2.0+ 等，见 `Licenses/` |
| [YYH2913](https://github.com/YYH2913) | U-Boot 网页恢复与 iStoreOS 社区固件的开源工作 | 见原项目 |
| [iStoreOS / LinkEase](https://github.com/istoreos/istoreos) | iStoreOS 界面、iStore 商店、QuickStart | 见各包 |
| [OpenClash](https://github.com/vernesong/OpenClash) | 代理客户端 | MIT |
| [PassWall](https://github.com/xiaorouji/openwrt-passwall) | 代理客户端 | GPL-3.0 |
| [Xray-core](https://github.com/XTLS/Xray-core) / [sing-box](https://github.com/SagerNet/sing-box) | 代理内核 | MPL-2.0 / GPL-3.0 |
| [luci-theme-argon](https://github.com/jerrykuku/luci-theme-argon) | 界面主题 | 见原项目 |
| ASUS TUF-BE9400 GPL 源码包 | QCN9224 Wi-Fi 固件 WLAN.WBE.1.4（`amss.bin` / `m3.bin`，仅二进制） | Qualcomm 固件再分发条款 |

PassWall、sing-box 等 GPL-3.0 组件按 GPL-3.0 分发。射频板级数据（`package/firmware/sbe1v1k-lite-bdf`）由设备原厂 ART 数据生成，仅用于 SBE1V1K，运行时会优先读取本机 ART。

### 致谢

感谢 Orangeyoo 的 SBE1V1K 移植工作，感谢 [YYH2913](https://github.com/YYH2913)，感谢所有上游开源项目（OpenWrt、Qualcomm QSDK、Linux / ath12k、U-Boot、iStoreOS、PassWall、OpenClash 等）的作者。
