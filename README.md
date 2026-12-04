# SBE1V1K-Lite

SBE1V1K-Lite 是 Spectrum SBE1V1K / Askey RTQ7300T（Qualcomm IPQ9574 + 3× QCN9224，Wi-Fi 7）的裁剪版社区固件。它基于 Orangeyoo 的 SBE1V1K 开源移植，以及 OpenWrt / Qualcomm QSDK 14 上游代码。

> 本仓库是非官方社区固件，与 Spectrum、Charter、Askey、Qualcomm 无关。

## 保留的功能

- **平台**：QSDK 14 / OpenWrt 24.10 / Linux 6.6 / 开源 ath12k
- **Wi-Fi 7**：2.4G EHT40、5G EHT160、6G EHT320、MLO、OWE 过渡
- **有线**：10G LAN + 2.5G WAN + 千兆 LAN
- **加速**：NSS ECM/PPE 硬件转发；默认关闭 nft flowtable 与 TurboACC offload，避免和 ECM/PPE 抢加速
- **界面**：iStoreOS 基座、Argon 主题、QuickStart 首次开机向导、中文 LuCI、软件包管理器
- **代理/分流**：PassWall、OpenClash 软件包、v2ray geoip/geosite、transparent proxy
- **网络服务**：AdBlock、DDNS、UPnP、Tailscale / ZeroTier 远程组网
- **容器**：Docker 管理界面、LXC 组件（按离线源安装）
- **系统**：overlay 自愈、Wi-Fi guard、原厂 MAC/LED、PPPoE PADT 清理、LAN 192.168.30.1

## 已移除的功能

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

## 来源与许可证

本仓库是 Orangeyoo SBE1V1K 社区固件的衍生版本，原项目及上游组件继续适用其原有版权与许可证。详细来源、版权和许可证见 [`ATTRIBUTION.md`](ATTRIBUTION.md)、[`COPYING`](COPYING) 与 [`LICENSES/`](LICENSES/)。

主要上游项目：

- OpenWrt（GPL-2.0 等）
- Qualcomm QSDK 14 / CodeLinaro（各组件许可证）
- Linux / ath12k（GPL-2.0）
- U-Boot（GPL-2.0+ 等）
- iStoreOS / LinkEase（各包许可证）
- PassWall、OpenClash、Xray-core、sing-box 等（各包许可证）

本仓库不包含任何闭源付费刷机工具、激活密钥或会员服务。
