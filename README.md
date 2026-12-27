# SBE1V1K-Lite

SBE1V1K-Lite 是 Spectrum SBE1V1K / Askey RTQ7300T（Qualcomm IPQ9574 + 3× QCN9224，Wi-Fi 7）的裁剪版社区固件。它基于 Orangeyoo 的 SBE1V1K 开源移植，以及 OpenWrt / Qualcomm QSDK 14 上游代码。

> 本仓库是非官方社区固件，与 Spectrum、Charter、Askey、Qualcomm 无关。

## 下载

当前版本 **v1.5.20**。系统固件为 `SBE1V1K-Lite-<版本>-sysupgrade.bin`，刷机工具与 U-Boot / Chainloader 不在本仓库分发，随 `SBE1V1K-Flasher` 刷机包提供。

> **刷机前必读**：本固件已不再基于 Wiro U-Boot。刷固件前必须先刷入通用 YYH http-uboot Chainloader `yyh-http-uboot-sbe1v1k-chainloader.itb`（在 `SBE1V1K-Flasher` 包内），再刷 `SBE1V1K-Lite-1.5.20-sysupgrade.bin`；Wiro U-Boot / Chainloader 仅用于旧版 ≤1.5.15 回退或布局迁移过渡。

v1.5.20 新增可选智能家居中枢控制面：镜像内置 `dockerd`/`docker`/`containerd`/`runc` 运行时（不含 docker-compose / Dockerman UI）与 `sbe-smarthome` 控制脚本、分片上传 CGI、LuCI `服务 → 智能家居中枢` 页面；**蓝牙与 Docker 默认关闭**，用户需要时再开启。首次启用需在页面确认初始化 P42 `user_data`（约 4.7 GiB）作为 `/srv/sbe-data` 专用数据盘（不动 GPT / U-Boot / Chainloader / P29 overlay，保留 mainline 恢复链路）；Home Assistant、BLE Mesh 代理和 `xiaomi_home`/`esphome_xiaomi_mesh` 插件放在单独的离线包中，由公开上游镜像/插件自建（`release/mk-smarthome-pack.sh` 可生成），不写入固件。

v1.5.19 新增板载 Silicon Labs EFR32MG21 蓝牙 LE（BLE HCI 5.4）：cpcd 4.9.1 经 CPC 连接 `/dev/ttyMSM2`，`cpc_hci_bridge` + `btattach` 生成 `hci0`，BlueZ 5.72 `bluetoothd` + D-Bus 提供标准蓝牙栈；新增 LuCI `网络 → 蓝牙` 开关和状态页（`/etc/config/sbe_bt`，默认开启），并提供 `/usr/sbin/sbe-bt-flash` 与针对本机 512KB EFR32MG21A020F512IM32 编译的内置 RCP 固件，在设备上通过内部 UART 以 XMODEM 更新；内核新增 `1628-Bluetooth-tolerate-status-only-Read-Local-Name-command-complete.patch`（共 1595 个内核补丁），兼容 RCP 对 `Read Local Name` 返回 status-only Unknown Command 的情况，消除 `unexpected cc 0x0c14` 与 `hciconfig hci0 up` I/O error。EFR32 RCP 固件独立存放在芯片 Flash 中，升级路由固件不会清除。

v1.5.18 将内部 `wiro-*` 包/脚本/UCI/资源路径全部改为 `sbe-*`（`sbe-ppe-qos`、`sbe-qos`、`sbe_qos`、`sbe_devices`、`sbe-mesh-sync`、`/usr/share/sbe`、`sbetoolbox/*`），并新增 `98-sbe-legacy-migrate` 自动迁移旧 QoS 配置、设备别名、同步 key 与 cron；Mesh 同步请求头/路径/令牌改为 SBE 命名，多台组网需全部升级到 1.5.18。v1.5.17 修复 1.5.16 冷启动 5G 二次重配（重复 60 秒 DFS CAC）和无线页 5G 频率/频宽误显为 6.13 GHz / NOHT 的问题。v1.5.16 起改为标准 OpenWrt mainline 布局（P25 0:HLOS 7 MiB / P27 rootfs 122 MiB / P29 rootfs_data 512 MiB / Chainloader 在 rsvd_2），不再依赖 Wiro webfix U-Boot。保留 Linux 6.6.116、1594 个内核补丁、PPE 硬件 QoS、5GHz 信道锁定、NAT66、Mesh/漫游、原生首页等 Lite 功能；Nikki/Mihomo 默认关闭。

## 主要功能

- **平台**：QSDK 14 / OpenWrt 24.10 / Linux 6.6.116（含 1595 个内核补丁，含 EFR32 RCP 兼容补丁）/ 开源 ath12k
- **Wi-Fi 7**：2.4G HE40、5G EHT160、6G EHT320、MLO、OWE 过渡；支持可选 Wi-Fi 7 性能模式（WPA3-SAE MLO SSID）；5GHz 默认锁定 36-64 / 149-165 信道白名单，避免 DFS 雷达避让跳到国行终端不扫描的 UNII-2e（100-144）
- **有线**：10G LAN + 2.5G WAN + 千兆 LAN
- **无线中继**：WISP / NAT 中继（扫描选择 2.4G/5G 上游 Wi-Fi，其余频段继续发射扩展 Wi-Fi）；保留 `网络 → 无线` 的多 SSID 能力，在 AP 频段仍可配置多个 Wi-Fi（不同 SSID/密码或访客、IoT 专用网络）
- **加速**：QCA NSS ECM/PPE 硬件转发；`状态 → 概览` 显示 PPE/ECM 实时流表计数；`网络 → 游戏低延迟` 使用 Qualcomm `ppehtb`/`ppepfifo` 硬件队列（1:10 游戏/VIP、1:20 普通）；Turbo ACC 页面管理 QCA 硬件加速、Fullcone NAT、BBR 等
- **界面**：OpenWrt 原生 Bootstrap 主题、中文 LuCI 与 `_()` i18n；原生首页（`admin/home`）、设备管理、网络向导、性能选项；自定义页面统一 h2 标题
- **iStore 应用商店**：保留应用商店、离线安装（`.ipk` / `.apk` / `.run`）与安装记录；原「系统 → 软件包」的完整 opkg 包管理已融合为 iStore 的「软件包」标签（支持全部仓库包搜索/安装/升级/卸载、软件源配置、依赖处理、`--force-overwrite`、URL/本地 ipk 安装）；列表更新/下载与 iStore 共用 `istore.istore.ipv4`（默认 `1`，强制 IPv4），避免 IPv6 线路下载 OpenWrt 仓库卡住
- **代理/分流**：Nikki（Mihomo 内核，`/usr/bin/mihomo`）取代 OpenClash；支持 Redirect / TPROXY / TUN、规则、订阅、Mixin、配置编辑、定时重启
- **蓝牙（BLE）**：板载 EFR32MG21A020F512IM32（512KB Flash）多协议 RCP（CPC over `/dev/ttyMSM2`，460800，无流控）提供 BLE HCI 5.4；内核 `btattach` 生成 `hci0`，BlueZ 5.72 + D-Bus 提供 `bluetoothctl` / `btmgmt` / dbus API；LuCI `网络 → 蓝牙` 开关和状态页（**默认关闭**，按需开启），关闭时停止 cpcd / cpc_hci_bridge / btattach / bluetoothd；内置 `/usr/sbin/sbe-bt-flash` 与匹配 512KB 芯片的 RCP 固件 `/usr/share/sbe-bt/sbe1v1k-rcp.gbl` 在线更新
- **智能家居中枢（可选）**：预装 Docker 运行时（`dockerd`/`docker`/`containerd`/`runc`）与 `sbe-smarthome` 控制面，**默认关闭**；`服务 → 智能家居中枢` 按需开启蓝牙与 Docker、初始化 P42 `user_data`（约 4.7 GiB，ext4 挂载 `/srv/sbe-data`，不改 GPT/Chainloader/P29），上传公开上游自建的离线包后部署 Home Assistant + Xiaomi Home + esphome_xiaomi_mesh BLE 代理；支持多节点 6053 代理发现与 HomeKit 二维码/识别闪灯辅助
- **系统工具箱**：eMMC 健康度、6GHz Mesh 向导、802.11k/v/r 无线漫游、PPE 硬件 QoS 游戏低延迟、蓝牙状态/开关、智能家居中枢控制页
- **系统**：overlay 自愈、Wi-Fi guard、原厂 MAC、PPPoE PADT 清理、LAN 192.168.30.1、PWM 状态灯、PWM 风扇（内核温控 `step_wise`）
- **容器**：保留 LXC 基础组件；Docker / dockerd 不包含在镜像中
- **调优**：`/etc/config/sbe_tuning` 统一管理 mesh fast_xmit、CPU governor、conntrack 上限
- **发布校验与测试**：`release/build.sh` 构建前运行宿主机测试（静态 UI/配置守卫、shellcheck、单元与 mock 测试），并按 feed 补丁变更自动清理受影响包；`release/mkrelease.sh` 对产物做 71 项校验；`release/gate.sh` 执行发布门禁（干净工作树/tag、pin、私有数据与 UI 文案扫描）；GitHub Actions CI 在 push/PR 运行宿主机测试

## 已移除 / 精简的功能

- **VPN / 远程组网**：OpenVPN、StrongSwan IPsec、PPTP、WireGuard
- **代理替代品**：OpenClash、PassWall、Xray-core、sing-box（改用 Nikki + Mihomo）
- **网络服务**：DDNS（`ddns-scripts`、`luci-app-ddns`）、QuickStart 套件
- **诊断工具**：`tcpdump`、`file`/`libmagic`、`openssl-util`（TLS 库 `libopenssl3` 仍保留，供 wpad/wget 等使用）
- **SMB / 文件共享**：ksmbd、Samba4、luci-app-filetransfer、SFTP
- **存储 / RAID / LUKS**：NTFS-3G、dosfstools、mdadm、LVM2、cryptsetup、FUSE
- **外设**：USB 打印机/p910nd、minicom/remserial/lrzsz、USB 网卡、智能卡/PKI（经典蓝牙音频不包含；仅保留板载 EFR32MG21 BLE；智能家居中枢镜像内容为可选离线包，不写入固件）
- **调试 / 跑分**：perf、gdb、valgrind、strace、coremark、iozone、内核 debug info、ATH_DEBUG、udebug
- **容器 / 服务**：Docker / dockerd / containerd / docker-compose、HAProxy
- **主题**：Argon（改用 OpenWrt 原生 Bootstrap，减少约 0.6 MB 主题资源）
- **重复入口**：系统菜单不再提供独立「软件包」（已迁移到 iStore）；「系统 → 性能选项」不再显示 NAT 设置（统一由 Turbo ACC 页面管理）；iStore 自升级入口已禁用，避免覆盖定制的「软件包」标签

> 说明：复位键（gpio-keys）、PWM 状态灯、PWM 风扇、I2C 温度/压力传感器、NSS/QCA 必需组件保留，避免裁剪后硬件不可用。

## 2.x 裁剪明细

2.x 的裁剪按“稳定性优先、保留 NSS/PPE 与 Wi-Fi 数据路径”的原则分批复核。下表是实际进入镜像的负选项，不是候选清单。

| 组 | 移除 | 保留 / 说明 |
|---|---|---|
| **R1 QSDK 调试 / RF / 遥测** | `control-app-open`、`sigma-dut-open`、`cnssdiag`、`myftm`、`athtestcmd-lith-nl`、`udtool`、`wifitelemetry`、`qca-rptr-mgr`、`qca-spectral`、`athstruct-parser`、`extmon`、`kmod-telemetry-agent`、`athdiag`、`ath11k-fwtest`/`ath11k-qdss`、`cfr_tools`、`perf`、`qsig`、`minidump`、`common-headers`、`profilerd`、`ftm`、`diag`、`qca-cfg80211tool`/`qca-acfg`、`kmod-qca-mmap-telemetry` | 保留 `qca-wifi-scripts`、`hostapd-utils`、`wpa-cli`、`ethtool` |
| **R3 VPN / 代理** | `strongswan*`、`xl2tpd`、`ppp-mod-pptp`、`rp-pppoe-server`、`quagga*`、`lacpd`、`kmod-ipsec*`、`iptables-mod-ipsec`、`map`/`464xlat`/`tayga`、`ds-lite`/`6rd`、`kmod-l2tp*`/`pppol2tp`/`pptp`、OpenClash、PassWall、Xray-core、sing-box、DDNS | 保留 Nikki + Mihomo 代理、AdBlock、UPnP、PPPoE 客户端 |
| **R4 PON / MACsec / 隧道扩展** | `omci-pon`、`nss-pon-drv`、`kmod-rsrcmgr-netstandby-drv`、`fastrpc`、MACsec 全家、`qca-sal-*`、`nss-udp-st`、PPE 的 GRE/VXLAN/L2TP/MAPT/tunipip6/mirror-test 管理器、`kmod-emesh-sp`、SDC/SAC | 保留 NSS PPE 核心（vp/bridge/pppoe/lag/rule/qdisc/ds/dsa）、ECM、Wi-Fi offload |
| **R5 存储 / 共享 / 音频 / USB 外设** | ATA/SCSI、USB storage/UAS、NLS/FAT/NTFS、`ntfs-3g`、`losetup`、`luci-app-samba4`/`samba4-server`/`samba4-libs`/`samba4-utils`、`alsa`、`kmod-usb-net`/`rtl8152`、`kmod-input-evdev`、`kmod-gpio-pcf857x` | 保留 `e2fsprogs`（overlay 自愈）、`block-mount`/`blkid`、UART/JTAG（TTL）；USB3 控制器/PHY 已禁用（O14） |
| **R6a 旧 L2/L3** | `kmod-bonding`、`vxlan`/`kmod-vxlan`、`kmod-gre6`、`linuxptp`、`mcproxy`、`rp-pppoe-relay`、`isc-dhcp-relay-ipv6`、`arptables`、SCTP、physdev、`ebtables` legacy | 保留 `iptables-zz-legacy`/`xtables-legacy`、`nftables`、tproxy/socket/iprange |
| **R7 重复 / 死重** | `kmod-ath11k`（板子只用 ath12k） | 保留 ath12k + QCN9224 固件/BDF；无依赖时约省 1 MB |
| **R8 无效启动服务** | `zram-swap`（内核无 swap）、`sysstat` 采集、RF/测试代理 | 已删除 `zram-swap`/`sysstat` 包；旧 overlay 的启动项由 `99-sbe-r8-services` 清理 |
| **R9 诊断 / 旧入口** | `tcpdump`、`file`/`libmagic`、`openssl-util`、QuickStart、iStoreOS 遗留页面 | 保留 `openssl` 库（wpad/wget 依赖）、原生首页与 iStore 软件包管理 |
| **构建修复** | QSDK_Open 仍引用但 Lite 树中不存在的包：`hmp_performance_governor`、`udp-clf`、`kmod-sound-soc-ipq`、`kmod-bootconfig`、`qca-wifi-hk-fw-*`、`qca-nsm-app`、`dashboard`、`qca-qmi-framework`、`wififw_mount_script`、`qti-license-pfm`、`qti-softsku-*`、`llcc-perfmon-scripts`、`qca-rfs-tftp`、`rproc-fw-mount`、`kmod-noc-dp-drv`、`kmod-llcc_perfmon` | 不加负选项会导致 opkg rootfs 组装失败；这是构建修复，不是产品功能选择 |
| **主题 / 界面** | Argon 主题（`www/luci-static/argon`、模板、branding、config、uci-defaults） | 只保留 OpenWrt 原生 Bootstrap；`98-sbe-bootstrap-theme` 在升级时强制切回 |

**保留的关键组件**：NSS/PPE 数据路径（`qca-nss-dp`、`nss-drv`、`ppe` 核心、`ecm-standard`、`sfe`、`qca-ssdk`、`wifi-plugins`、`ppe-ath-clients`）、ath12k + QCN9224 固件/BDF、`wpad-mesh-openssl`、I2C、qseecom、UART/JTAG（TTL）、LXC、Nikki/Mihomo、AdBlock/UPnP、LuCI/Bootstrap、iStore + 原生软件包管理。

### 2.x 运行优化（O1–O7、O14）

- **O14**：板子无 USB 口；DTS 禁用 `&usb3`/`qusb_phy_0`/`ssphy_0`，并移除 `kmod-usb3`/`kmod-usb-phy-ipq807x`/`kmod-usb-dwc3-qcom-internal`。TTL/JTAG 走 UART，不受影响。
- `sbe-10g-offload` 的 GSO 复查从 60/60/60/120 秒改为 +30/+90 秒。
- `90-sbe-10g.conf` 已有 TCP 缓冲、MTU probing、port range；新增 `tcp_fastopen=3`。
- `sbe-net-tune` 增加 `nf_conntrack_buckets` 32768（`nf_conntrack_max` 仍为 65536 下限）。
- `sbe-cpufreq` 启动时调用 `update_smp_affinity.sh` 分配 Wi-Fi IRQ，并后台 `fstrim /overlay`。
- `sbe-wan-txwatch` 重启前把 `dmesg` 最后 400 行写到 `/etc/sbe-wan-txwatch-last.log`。
- 新增 `fstrim` 包；删除 `kmod-ath11k`、`zram-swap`、`sysstat` 包。

## 界面与功能入口

- **首页**：`admin/home`，网络接口状态、快捷操作、软件源等；配置区提供「网口配置」卡片，可将物理网口分配给 LAN/WAN（保存后自动应用，90 秒内未确认自动回滚）
- **网络**：
  - `网络 → 网络向导`：宽带拨号 / 客户端 / 网关模式配置（保存后 90 秒内页面可达自动确认，否则自动回滚）
  - `网络 → 设备管理`：设备列表、限速设备列表、DHCP 设置、上线时间限制（限速设备列表 + 时段）
  - `网络 → 无线中继`：WISP / NAT 无线中继。点击「扫描」搜索附近 Wi-Fi 并选择 2.4G 或 5G 上游网络，填写上游密码；可选填扩展 Wi-Fi 名称/密码（留空则沿用上游；6GHz 扩展固定使用 WPA3-SAE）。保存并应用后，本机使用所选频段以 STA 连接上游，其余频段继续作为 AP 发射扩展 Wi-Fi，并将 `wwan` 加入 WAN 防火墙区域共享上游网络；同时自动关闭与 STA+AP 冲突的 Wi-Fi 7 性能模式（MLO），关闭中继时恢复中继前的无线配置
    - **多 Wi-Fi / 多 SSID**：中继模式不限制只能使用一个 Wi-Fi。中继页只维护上游 STA 和各频段的默认扩展网络（`default_radio0_band*`），不会删除其它无线接口；仍可进入 `网络 → 无线` 为各频段分别设置不同 SSID/密码，或点击对应射频的「添加」创建多个 AP SSID（例如访客 / IoT 专用 Wi-Fi）。上游频段此时作为 STA 使用，多 SSID 请在其余 AP 频段配置。注意：在 `网络 → 无线` 手动调整扩展网络后，不要再点中继页的「保存并应用」，否则扩展频段的默认 SSID/密码会被中继页重新覆盖
  - `网络 → Turbo ACC 网络加速`：QCA 硬件加速（PPE + SFE）、Shortcut-FE、Fullcone NAT、IPv6 Full Cone NAT、BBR
  - `网络 → 游戏低延迟`：高通 PPE 硬件队列 QoS（游戏/语音小包优先、VIP 设备优先、上传带宽整形），默认关闭；开启后由 PPE 硬件队列接管 WAN 上传，设备管理中的上传限速会暂时让位（下载限速继续生效）
  - `网络 → 防火墙`：区域「常规设置」提供显性的「IPv6 地址伪装（NAT66）」开关
  - `网络 → 蓝牙`：板载 EFR32MG21 BLE 开关与状态页（适配器地址、HCI 版本、厂商、`hci0` 状态、cpcd / bridge / btattach / bluetoothd 进程状态）
  - `网络 → 6GHz Mesh 组网`、`网络 → 无线漫游配置`
- **状态**：`状态 → 概览` 显示「硬件转发 (高通 PPE/ECM)」状态与流表计数（PPE 硬件流 / SFE 加速流 / 总追踪连接数）
- **服务**：`服务 → Nikki`：应用配置、订阅/配置档案、Mixin、代理配置、配置编辑器、日志
- **系统**：
  - `系统 → 性能选项`：Wi-Fi 7 性能模式（MLO SSID / 2.4G HE40）、CPU 调频（governor / 采样间隔 / 上调阈值）与网络调优（Mesh fast_xmit 策略、conntrack 上限）；NAT 设置请到 Turbo ACC 页面
  - `系统 → 软件包` 菜单已移除，完整包管理在 **iStore → 软件包** 标签
  - `系统 → eMMC 健康度`
- **iStore**：顶部 `iStore` 菜单直接进入应用商店（不再下拉显示「软件包」）；iStore 页面内保留「已安装 / 全部软件 / 手动安装 / 维护」及「软件包」标签；「手动安装」支持 `.ipk` / `.apk` / `.run` 离线安装与安装记录；Tailscale、ZeroTier 等应用可在 iStore 中搜索下载安装
- **代理配置说明**：从旧版升级后，原 OpenClash 订阅/配置不会自动导入 Nikki；请进入 `服务 → Nikki` 导入 Clash/Mihomo 配置档案或订阅，然后在 Nikki 中启用

## 构建

真正的固件编译需要 Linux 环境（推荐 WSL2 + Ubuntu 22.04/24.04），不能在 Windows 原生环境完成。

```bash
# 在 WSL2/Ubuntu 中
sudo apt update
sudo apt install -y build-essential clang flex bison g++ gawk \
  gcc-multilib g++-multilib gettext git libncurses5-dev libssl-dev \
  python3 python3-setuptools rsync swig unzip zlib1g-dev file wget nodejs shellcheck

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

构建前会执行宿主机测试（`release/tests/run.sh`：shell/ucode/JS 语法、静态 UI 契约与配置守卫、sbelite/API/lanctrl/watchdog/core-feed/mesh-sync 单测与 mock 测试、shellcheck）；产物在 `bin/targets/ipq95xx/generic/`，发布产物在 `bin/release/<version>/`。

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

## 调优（/etc/config/sbe_tuning）

Lite 把与性能、稳定性相关的几个开关集中到一个 UCI 配置文件：

```uci
config tuning 'tuning'
	option mesh_fast_xmit 'auto'        # auto / off / on（兼容 0 / 1）
	option cpufreq_governor 'ondemand'  # ondemand / performance
	option cpufreq_sampling_rate '100000'
	option cpufreq_up_threshold '30'
	option conntrack_max '65536'
```

- `mesh_fast_xmit`：`auto` 只在存在已启用的 802.11s mesh 接口时关闭 ECM fast_xmit；`off`（兼容 `0`）始终关闭；`on`（兼容 `1`）不修改。
- `cpufreq_governor`：默认 `ondemand`；`cpufreq_sampling_rate` 默认 `100000` 微秒（100 ms），`cpufreq_up_threshold` 默认 `30`（%）；`performance` 让 CPU 常驻最高频。
- `conntrack_max`：`nf_conntrack_max` 的下限；内核或板级默认更大时不会下调。

其中 `mesh_fast_xmit`、`cpufreq_sampling_rate`、`cpufreq_up_threshold`、`conntrack_max` 以及 Wi-Fi 7 和 `cpufreq_governor` 均可在 `系统 → 性能选项` 页面直接修改并保存应用；无线中继参数在 `网络 → 无线中继`。也可以继续用 UCI/配置文件修改：

改完 `uci commit sbe_tuning` 后，用对应服务应用（不会重启网络；页面「保存并应用」会自动执行以下对应服务）：

```bash
/etc/init.d/sbe-cpufreq restart
/etc/init.d/sbe-mesh-accel restart
/etc/init.d/sbe-net-tune restart
```

## 蓝牙（BLE）与 EFR32 RCP 刷机

SBE1V1K 的 IPQ9574 没有内置蓝牙，板载一颗 Silicon Labs **EFR32MG21** 多协议 RCP，通过 `/dev/ttyMSM2`（460800 8N1）与主机通信。Lite 的蓝牙链路为：

```
EFR32MG21 (RCP: BLE HCI + CPC)
  -> /dev/ttyMSM2 -> cpcd 4.9.1 (CPC v4.5 / Protocol v5)
  -> cpc_hci_bridge (CPC endpoint 14) -> /var/run/sbe-bt/pts_hci
  -> btattach -P h4 -> hci0 (HCI 5.4, Silicon Labs 767)
  -> bluetoothd (BlueZ 5.72) + dbus-daemon
```

- **LuCI 页面**：`网络 → 蓝牙`。开关写入 `/etc/config/sbe_bt` 的 `main.enabled` 并执行 `/etc/init.d/sbe-bt start|stop`；关闭时停止 `cpcd`、`cpc_hci_bridge`、`btattach`、`bluetoothd`（`dbus-daemon` 保留运行），状态页显示适配器 MAC、HCI 版本、厂商、`hci0` 状态及各进程。**v1.5.20 起默认关闭**，需要时在页面开启，重启后保持开关状态；在 `服务 → 智能家居中枢` 开启该功能时也会自动拉起蓝牙和 Docker。
- **命令行**：

  ```bash
  uci set sbe_bt.main.enabled='1'   # 0 关闭，1 开启
  uci commit sbe_bt
  /etc/init.d/sbe-bt restart
  ubus call sbe-toolbox bt_status '{}'
  bluetoothctl list && bluetoothctl show
  hcitool -i hci0 lescan --duplicates
  ```

- **主机配置**：`/etc/cpcd.conf` 使用 `uart_device_file: /dev/ttyMSM2`、`uart_device_baud: 460800`、`uart_hardflow: false`、`disable_encryption: true`；内置 RCP 固件同样配置为 460800 无流控、CPC 安全关闭，双方匹配。`cpcd 4.9.1` 仍保留 `101-allow-uart-flow-mismatch.patch`，作为刷入其它带硬件流控 RCP 固件（或旧 Aeotec 1MB 构建）时的兼容兜底（把流控不匹配由 FATAL 降为 WARN）。`/etc/config/sbe_bt` 与 `/etc/cpcd.conf` 升级时通过 `keep.d` 保留。
- **使用注意**：内核包含 `1628-Bluetooth-tolerate-status-only-Read-Local-Name-command-complete.patch`，兼容 RCP 对 BR/EDR `Read Local Name` 返回 status-only `Unknown Command` 的情况，不再出现 `unexpected cc 0x0c14` 内核错误或 `hciconfig hci0 up` 的 `Can't read local name ... I/O error`；`bluetoothctl` 需要 `bluetoothd` 运行并已启动 `hci0`，首次使用可执行 `bluetoothctl power on`。

### 刷写 / 更新 EFR32 RCP 固件

**EFR32 芯片里的 RCP 应用固件独立于路由固件**；若芯片应用区为空（串口会停在 `Gecko Bootloader` 的 `BL >` 菜单），或需要更新 RCP，请用路由器自带的 `/usr/sbin/sbe-bt-flash` 刷写。镜像已内置针对本机芯片 **EFR32MG21A020F512IM32**（512 KB Flash / 64 KB RAM，20 dBm PA）编译的多协议 RCP 固件：

- 路径：`/usr/share/sbe-bt/sbe1v1k-rcp.gbl`（231,684 字节）
- SHA-256：`58fa0f70823679f431d2e0d3faa0fd3027dba3821f9b16964e7e334ab4f6ba10`
- 配置：OpenThread + Zigbee + BLE HCI over CPC（CPC Protocol v5，v4.5.0 兼容），USART0 TX PA5 / RX PA6，460800 8N1，无硬件流控，CPC security disabled，包含 `bootloader_interface`（支持 XMODEM 进入 bootloader）
- 构建来源：公开项目 `Nerivec/silabs-firmware-builder` v2024.6.2 的 `rcp-uart-802154-blehci` 工程（Simplicity SDK 2024.6.2），构建清单保存在本仓库 `package/silabs/sbe-bt/efr32-rcp/sbe1v1k_rcp.yaml`（仅将器件设为 `EFR32MG21A020F512IM32`、串口设为 460800 无流控）；不再使用此前临时验证的 Aeotec ZGA008 1 MB 构建

1. 在路由器 SSH 中执行（不带参数即刷入内置 GBL；期间会短暂停止蓝牙服务，约 40 秒）：

   ```bash
   /usr/sbin/sbe-bt-flash
   # 也可指定其它 GBL：/usr/sbin/sbe-bt-flash /tmp/custom.gbl
   ```

   脚本会停止蓝牙栈，驱动 EFR32 的复位脚 `gpio554`（TLMM42，低有效）和启动脚 `gpio576`（TLMM64，低有效）进入 Gecko Bootloader，用 `/usr/sbin/xmodem_send` 在 115200 8N1 + CRTSCTS 下以 XMODEM CRC 发送 GBL，成功后复位启动新应用并重新启动蓝牙栈。成功时输出 `Serial upload complete` 且 `sbe-bt-flash` 返回 0。

2. 验证：

   ```bash
   ubus call sbe-toolbox bt_status '{}'    # running=true, hci_up=true, state=UP RUNNING, hci_version=5.4
   logread | grep -E 'cpcd\[|sbe-bt' | tail -20   # 可见 Secondary Protocol v5 / Secondary CPC v4.5.0 / bitrate 460800
   hciconfig hci0 && hcitool -i hci0 lescan --duplicates
   ```

3. 手动兜底（`sbe-bt-flash` 不可用或需排查时）：

   ```bash
   /etc/init.d/sbe-bt stop
   sleep 1
   cd /sys/class/gpio
   [ -d gpio554 ] || echo 554 > export
   [ -d gpio576 ] || echo 576 > export
   echo out > gpio576/direction; echo 0 > gpio576/value   # 启动脚拉低：进入 bootloader
   echo out > gpio554/direction; echo 1 > gpio554/value
   sleep 1; echo 0 > gpio554/value; sleep 1; echo 1 > gpio554/value; sleep 2
   /usr/sbin/xmodem_send /dev/ttyMSM2 /usr/share/sbe-bt/sbe1v1k-rcp.gbl
   sleep 2; echo 1 > gpio576/value                       # 启动脚拉高：运行应用
   sleep 1; echo 0 > gpio554/value; sleep 1; echo 1 > gpio554/value; sleep 2
   /etc/init.d/sbe-bt start
   ```

> 注意：Gecko Bootloader 本身在芯片的 bootloader 区，常规刷 GBL 不会改动它；但刷写过程中断电可能损坏应用区（通常可再次进入 bootloader 重刷）。本固件主机侧配置为 460800 + 无硬件流控 + `disable_encryption: true`，替换为其它 RCP 固件时需保持波特率/流控/CPC 安全配置匹配，否则请同步调整 `/etc/cpcd.conf` 或改用原厂配对流程。内置 GBL 仅用于本机 EFR32MG21A020F512IM32，来自公开的 Silicon Labs Simplicity SDK / OpenThread 构建。

## 配置与升级注意

- **Nikki / Mihomo**：默认关闭（`/etc/config/nikki` 默认 `enabled='0'`），不会自动启动；需要时在 `服务 → Nikki` 页面开启并应用，或执行 `uci set nikki.config.enabled='1' && uci commit nikki && /etc/init.d/nikki restart`。镜像保留 `/etc/rc.d/S99nikki` 启动链接与核心 `/usr/bin/mihomo`，开启后可随系统启动；配置文件位于 `/etc/nikki/`（`/etc/config/nikki`、`/etc/nikki/profiles/`、`/etc/nikki/subscriptions/`、`/etc/nikki/mixin.yaml` 等），升级时通过 `/lib/upgrade/keep.d/nikki` 保留
- **iStore / 软件包**：应用数据保留；iStore 自升级接口已禁用（避免覆盖定制「软件包」标签），日常请通过 iStore 的「软件包」标签或应用商店更新组件；「软件包」标签更新列表/安装/升级与 iStore 一样默认走 IPv4（`istore.istore.ipv4=1`），如 IPv6 正常可执行 `uci set istore.istore.ipv4='0' && uci commit istore` 恢复双栈
- **Nikki 订阅 / GeoIP**：订阅编辑中的 User-Agent 默认使用 `clash.meta`（Mihomo 格式；部分服务商对 `clash` 返回空节点，可在订阅中手动修改）；GeoIP/GeoSite 数据默认使用固定提交的 jsDelivr 镜像下载（可在 Nikki 的「混入配置 → GeoX Config」中改回 GitHub 或自定义地址），避免默认 GitHub 下载超时导致核心测试失败、显示「未在运行」
- **性能选项 / Turbo ACC**：`系统 → 性能选项` 负责 Wi-Fi 7、CPU 调频（governor / 采样间隔 / 上调阈值）、Mesh fast_xmit 策略与 conntrack 上限；Fullcone NAT、QCA ECM、Shortcut-FE、BBR 统一在 `网络 → Turbo ACC 网络加速`
- **蓝牙配置**：`/etc/config/sbe_bt` 通过 `/lib/upgrade/keep.d/sbe-bt` 保留，v1.5.20 起默认 `main.enabled='0'`（按需开启）；升级路由固件不会擦除 EFR32 芯片里的 RCP 固件。`/etc/rc.d/S96sbe-bt` 负责启动，`bluetoothd` 自身的启动链接由 `/etc/uci-defaults/99-sbe-bt` 关闭，统一由 `sbe-bt` 管理
- **智能家居中枢（P42 专用数据盘）**：`/etc/config/sbe_smarthome` 默认 `enabled='0'`；`sbe-smarthome` 只在开启时启动 `dockerd`/容器，关闭时停止 Bluetooth、Docker 与容器。首次开启前在 `服务 → 智能家居中枢` 点「初始化 P42 数据盘」（会格式化 eMMC P42 `user_data`，约 4.7 GiB，挂载 `/srv/sbe-data`），不改 GPT / U-Boot / Chainloader / P29 overlay。离线包使用 `release/mk-smarthome-pack.sh` 从公开上游镜像/插件生成（Home Assistant + `XiaoMi/ha_xiaomi_home` + `elvin-li/esphome-xiaomi_mesh`），上传后由 `docker load` 部署；固件本身不包含 Home Assistant/代理镜像
- **默认 root 密码**：仍为出厂脚本 `97-factory-password` 设置的 `password`，升级不会重置用户已修改的密码

## 来源与许可证

本仓库是 Orangeyoo SBE1V1K 社区固件的衍生版本，原项目及上游组件继续适用其原有版权与许可证。详细来源、版权和许可证见 [`ATTRIBUTION.md`](ATTRIBUTION.md)、[`COPYING`](COPYING) 与 [`LICENSES/`](LICENSES/)。

主要上游项目：

- OpenWrt（GPL-2.0 等）
- Qualcomm QSDK 14 / CodeLinaro（各组件许可证）
- Linux / ath12k（GPL-2.0）
- U-Boot（GPL-2.0+ 等）
- iStoreOS / LinkEase（各包许可证）
- Nikki / Mihomo（GPL-3.0+，各包许可证）
- Linux 内核 / OpenWrt 软件源中的其他组件（各自许可证）

本仓库不包含任何闭源付费刷机工具、激活密钥或会员服务。
