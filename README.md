# SBE1V1K-Lite

SBE1V1K-Lite 是 Spectrum SBE1V1K / Askey RTQ7300T（Qualcomm IPQ9574 + 3× QCN9224，Wi-Fi 7）的裁剪版社区固件。它基于 Orangeyoo 的 SBE1V1K 开源移植，以及 OpenWrt / Qualcomm QSDK 14 上游代码。

> 本仓库是非官方社区固件，与 Spectrum、Charter、Askey、Qualcomm 无关。

> **刷机工具在 Releases 的 Assets 里：** [Releases](https://github.com/roooccc/SBE1V1K-Lite/releases) 页面的 **Assets** 直接提供 Windows 刷机工具 `SBE1V1K-Flasher.exe`（903,168 字节），不用自己编译。同一批 Assets 还包含固件 `sbe1v1k-1.3.0-sysupgrade.bin`、Chainloader `wiro-uboot-webfix1.9c-sbe1v1k-chainloader.itb`、安装说明 `SBE1V1K-Lite-1.3.0-install-zh.txt`、`NOTICE.txt`、`SHA256SUMS.txt` 和 `verify.txt`。源码仓库只是固件构建代码，刷机工具请从 Assets 下载。

## 当前发布（1.3.0 精简版）

- 版本：`1.3.0`，LuCI「状态 / 概览」显示 `SBE1V1K-Lite 1.3.0`
- 固件：`sbe1v1k-1.3.0-sysupgrade.bin`
- 大小：94,372,633 字节（约 90 MiB）
- SHA-256：`24fa37581a4f64cc35b78cb1e4d6fe8945bcc3abf72fe531c7fa81143ca83182`
- 安装包：390 个
- 构建校验：`release/verify.txt` 全部 PASS（含 `C20` 固件声明和 `C21` 精简检查）
- 本版移除：Docker 全套、PassWall、HAProxy、yq
- 保留：OpenClash、Tailscale、ZeroTier、LXC、QuickStart、iStore
- 默认服务：OpenClash 开；Tailscale、ZeroTier 默认关，可在 LuCI「系统 → 服务开关」按需开启
- 性能选项：Wi-Fi 7 性能模式（可选，新增 WPA3-SAE MLO SSID，5G+6G 组成 MLD；原开放/OWE 网络保留）、2.4G HE40、CPU performance、Fullcone NAT 开关；默认关闭/保持稳定
- `1.2.1` 保留在 Releases，是包含 Docker / PassWall / HAProxy / yq 的完整功能版；需要这些功能请用 `1.2.1`
## 保留的功能

- **平台**：QSDK 14 / OpenWrt 24.10 / Linux 6.6 / 开源 ath12k
- **Wi-Fi 7**：2.4G EHT40、5G EHT160、6G EHT320、MLO、OWE 过渡
- **有线**：10G LAN + 2.5G WAN + 千兆 LAN
- **加速**：NSS ECM/PPE 硬件转发；默认关闭 nft flowtable 与 TurboACC offload，避免和 ECM/PPE 抢加速
- **界面**：iStoreOS 基座、OpenWrt 原生 Bootstrap 主题、QuickStart 首次开机向导、中文 LuCI、软件包管理器
- **代理/分流**：OpenClash 软件包（PassWall 在 1.3.0 精简版中移除；1.2.1 仍保留）
- **网络服务**：AdBlock、DDNS、UPnP、Tailscale / ZeroTier 远程组网
- **容器**：LXC 组件（Docker 在 1.3.0 精简版中移除；1.2.1 仍保留）
- **系统**：overlay 自愈、Wi-Fi guard、原厂 MAC/LED、PPPoE PADT 清理、LAN 192.168.30.1、RGB 状态灯开关/亮度/夜间模式
- **调优**：`/etc/config/sbe_tuning` 统一管理 mesh fast_xmit、CPU governor、conntrack 上限

## 已移除的功能

- **1.3.0 精简**：Docker 全套、PassWall、HAProxy、yq（需要这些功能请用 1.2.1）
- **VPN**：OpenVPN、StrongSwan IPsec、PPTP、WireGuard
- **SMB / 文件共享**：ksmbd、Samba4、luci-app-filetransfer、SFTP
- **存储 / RAID / LUKS**：NTFS-3G、dosfstools、mdadm、LVM2、cryptsetup、FUSE
- **外设**：USB 打印机/p910nd、minicom/remserial/lrzsz、Bluetooth、USB 网卡、智能卡/PKI
- **调试 / 跑分**：perf、gdb、valgrind、strace、coremark、iozone、内核 debug info、ATH_DEBUG、udebug
- **主题**：Argon（改用 OpenWrt 原生 Bootstrap，减少约 0.6 MB 主题资源）

> 说明：复位键（gpio-keys）、PWM 状态灯、PWM 风扇、I2C 温度/压力传感器、NSS/QCA 必需组件保留，避免裁剪后硬件不可用。

## 裁剪明细（1.0 实际镜像）

2.x 的裁剪按“稳定性优先、保留 NSS/PPE 与 Wi-Fi 数据路径”的原则分批复核。下表是实际进入镜像的负选项，不是候选清单。

| 组 | 移除 | 保留 / 说明 |
|---|---|---|
| **R1 QSDK 调试 / RF / 遥测** | `control-app-open`、`sigma-dut-open`、`cnssdiag`、`myftm`、`athtestcmd-lith-nl`、`udtool`、`wifitelemetry`、`qca-rptr-mgr`、`qca-spectral`、`athstruct-parser`、`extmon`、`kmod-telemetry-agent`、`athdiag`、`ath11k-fwtest`/`ath11k-qdss`、`cfr_tools`、`perf`、`qsig`、`minidump`、`common-headers`、`profilerd`、`ftm`、`diag`、`qca-cfg80211tool`/`qca-acfg`、`kmod-qca-mmap-telemetry` | 保留 `qca-wifi-scripts`、`hostapd-utils`、`wpa-cli`、`ethtool` |
| **R3 VPN 服务端 / 路由守护** | `strongswan*`、`xl2tpd`、`ppp-mod-pptp`、`rp-pppoe-server`、`quagga*`、`lacpd`、`kmod-ipsec*`、`iptables-mod-ipsec`、`map`/`464xlat`/`tayga`、`ds-lite`/`6rd`、`kmod-l2tp*`/`pppol2tp`/`pptp` | 保留 PassWall / OpenClash / Tailscale / ZeroTier 和 PPPoE 客户端 |
| **R4 PON / MACsec / 隧道扩展** | `omci-pon`、`nss-pon-drv`、`kmod-rsrcmgr-netstandby-drv`、`fastrpc`、MACsec 全家、`qca-sal-*`、`nss-udp-st`、PPE 的 GRE/VXLAN/L2TP/MAPT/tunipip6/mirror-test 管理器、`kmod-emesh-sp`、SDC/SAC | 保留 NSS PPE 核心（vp/bridge/pppoe/lag/rule/qdisc/ds/dsa）、ECM、Wi-Fi offload |
| **R5 存储 / 共享 / 音频 / USB 外设** | ATA/SCSI、USB storage/UAS、NLS/FAT/NTFS、`ntfs-3g`、`luci-app-samba4`/`samba4-server`/`samba4-libs`/`samba4-utils`、`alsa`、`kmod-usb-net`/`rtl8152`、`kmod-input-evdev`、`kmod-gpio-pcf857x` | 保留 `e2fsprogs`（overlay 自愈）、`block-mount`/`blkid`、`losetup`（sysupgrade-helper 依赖）、UART/JTAG（TTL）；USB3 控制器/PHY 已禁用（O14）；loop 方式的 Docker 存储需手动加回 `losetup` |
| **R6a 旧 L2/L3** | `kmod-bonding`、`vxlan`/`kmod-vxlan`、`kmod-gre6`、`linuxptp`、`mcproxy`、`rp-pppoe-relay`、`isc-dhcp-relay-ipv6`、`arptables`、SCTP、`ebtables` legacy | 保留 `iptables-zz-legacy`/`xtables-legacy`（PassWall 依赖）、`nftables`、tproxy/socket/iprange、`kmod-ipt-physdev`（Docker 依赖）；Docker swarm overlay 不再支持 |
| **R7 重复 / 死重** | `kmod-ath11k`（板子只用 ath12k） | 保留 ath12k + QCN9224 固件/BDF；无依赖时约省 1 MB |
| **R8 无效启动服务** | `zram-swap`（内核无 swap）、`sysstat` 采集、RF/测试代理 | 已删除 `zram-swap`/`sysstat` 包；旧 overlay 的启动项由 `99-sbe-r8-services` 清理 |
| **构建修复** | QSDK_Open 仍引用但 Lite 树中不存在的包：`hmp_performance_governor`、`udp-clf`、`kmod-sound-soc-ipq`、`kmod-bootconfig`、`qca-wifi-hk-fw-*`、`qca-nsm-app`、`dashboard`、`qca-qmi-framework`、`wififw_mount_script`、`qti-license-pfm`、`qti-softsku-*`、`llcc-perfmon-scripts`、`qca-rfs-tftp`、`rproc-fw-mount`、`kmod-noc-dp-drv`、`kmod-llcc_perfmon` | 不加负选项会导致 opkg rootfs 组装失败；这是构建修复，不是产品功能选择 |
| **主题 / 界面** | Argon 主题（`www/luci-static/argon`、模板、branding、config、uci-defaults） | 只保留 OpenWrt 原生 Bootstrap；`98-sbe-bootstrap-theme` 在升级时强制切回 |

> 实际 1.0 镜像仍保留两个依赖项：`btrfs-progs`（containerd 依赖）和 `kmod-qca-nss-debug`（PPE 依赖）。
| **LED 颜色** | 白 / 青 / 品红 / 黄 / 自定义 RGB（LuCI 与 CLI） | 只保留红/绿/蓝/关，对应原厂 `gpio-leds` 正常模式；PWM 混色不再暴露 |

**保留的关键组件**：NSS/PPE 数据路径（`qca-nss-dp`、`nss-drv`、`ppe` 核心、`ecm-standard`、`sfe`、`qca-ssdk`、`wifi-plugins`、`ppe-ath-clients`）、ath12k + QCN9224 固件/BDF、`wpad-mesh-openssl`、GPIO/PWM/LED/风扇/温控、I2C、qseecom、UART/JTAG（TTL）、Docker/LXC、PassWall/OpenClash、AdBlock/DDNS/UPnP、Tailscale/ZeroTier、LuCI/Bootstrap/QuickStart。

R6b 的 `kmod-macvlan`、raw/filter/ipopt、nft netdev/offload 暂未裁剪：Docker macvlan、PassWall 透明代理和 OpenClash 仍可能使用；等 WSL2 构建 + 上机实测后再决定。

### 2.x 运行优化（O1–O7、O14）

- **O14**：板子无 USB 口；DTS 禁用 `&usb3`/`qusb_phy_0`/`ssphy_0`，并移除 `kmod-usb3`/`kmod-usb-phy-ipq807x`/`kmod-usb-dwc3-qcom-internal`。TTL/JTAG 走 UART，不受影响。
- `sbe-10g-offload` 的 GSO 复查从 60/60/60/120 秒改为 +30/+90 秒。
- `90-sbe-10g.conf` 已有 TCP 缓冲、MTU probing、port range；新增 `tcp_fastopen=3`。
- `sbe-net-tune` 增加 `nf_conntrack_buckets` 32768（`nf_conntrack_max` 仍为 65536 下限）。
- `sbe-cpufreq` 启动时调用 `update_smp_affinity.sh` 分配 Wi-Fi IRQ，并后台 `fstrim /overlay`。
- `sbe-wan-txwatch` 重启前把 `dmesg` 最后 400 行写到 `/etc/sbe-wan-txwatch-last.log`。
- 新增 `fstrim` 包；删除 `kmod-ath11k`、`zram-swap`、`sysstat` 包。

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

## 硬件控制（LuCI）

LuCI 入口：**系统 → 硬件**。

- **LED 状态灯**：开关、亮度、颜色、夜间模式。
- **风扇**：温度、转速、当前档位；自动 / 安静 / 均衡 / 性能 / 手动。

风扇自定义模式使用内核 `user_space` 温控策略；内核 110°C critical 仍然生效。建议先用“自动”观察温度，再决定是否切换。

## LED 状态灯（/etc/config/sbe_leds）

RGB 状态灯支持开关、亮度、颜色和夜间模式；前面板网口灯由 PHY 驱动，不在这个服务里。LuCI 页面：**系统 → 硬件 → LED 状态灯**。

```uci
config leds 'leds'
	option enabled '1'
	option brightness '60'
	option color 'red'          # red/green/blue/off
	option night '1'
	option night_start '22:00'
	option night_end '07:00'
	option night_brightness '0'
```

颜色只保留原厂正常模式对应的 **红 / 绿 / 蓝 / 关**；白/青/品红/黄不是原厂状态色，LuCI 和命令行都不提供。

常用命令：

```bash
sbe-leds off
sbe-leds brightness 30
sbe-leds color red
sbe-leds color off
sbe-leds night on
sbe-leds status
```

`night='1'` 时，`night_start`–`night_end` 之间使用 `night_brightness`（0 就是关灯）；时间可以跨午夜，例如 22:00–07:00。改完配置后：

```bash
uci commit sbe_leds
/etc/init.d/sbe-leds restart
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
| ASUS TUF-BE9400 GPL 源码包 | QCN9224 Wi-Fi 固件 WLAN.WBE.1.4（`amss.bin` / `m3.bin`，仅二进制） | Qualcomm 固件再分发条款 |

PassWall、sing-box 等 GPL-3.0 组件按 GPL-3.0 分发。射频板级数据（`package/firmware/sbe1v1k-lite-bdf`）由设备原厂 ART 数据生成，仅用于 SBE1V1K，运行时会优先读取本机 ART。

### Qualcomm Wi-Fi 固件许可

`package/firmware/sbe1v1k-lite-firmware-qcn9224` 中的 `amss.bin` / `m3.bin` 来自
ASUS TUF-BE9400 GPL 源码包，版本 `WLAN.WBE.1.4-01734-QCAHKSWPL_SILICONZ-1`，为
单 MAC QCN9224 构建，文件保持未修改。`regdb.bin`、`rxgainlut.bin` 和
`qdss_trace_config.bin` 来自原厂 WIFIFW 分区。

这些 Qualcomm Atheros 固件按 QCA Linux Firmware License 分发：

- 仅允许以二进制形式、不修改地再分发；
- 仅限与 Qualcomm Atheros 芯片组配合使用；
- 必须保留版权声明和免责声明；
- 不得用 Qualcomm Atheros 或其供应商名义背书；
- 禁止逆向、反编译、反汇编。

完整声明见 `package/firmware/sbe1v1k-lite-firmware-qcn9224/NOTICE`。该许可
不覆盖 ART 校准数据或由 ART 派生的 BDF；这些数据应仅从设备本机 ART 读取。

### 致谢

感谢 Orangeyoo 的 SBE1V1K 移植工作，感谢 [YYH2913](https://github.com/YYH2913)，感谢所有上游开源项目（OpenWrt、Qualcomm QSDK、Linux / ath12k、U-Boot、iStoreOS、PassWall、OpenClash 等）的作者。
