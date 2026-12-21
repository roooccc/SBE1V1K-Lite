
define Device/qcom_alxx
        $(call Device/MultiDTBFitImage)
	DEVICE_VENDOR := Qualcomm Technologies, Inc.
	DEVICE_MODEL := AP-ALXX
	DEVICE_VARIANT :=
	BOARD_NAME := ap-alxx
	SOC := ipq9574
	KERNEL_INSTALL := 1
	KERNEL_SIZE := $(if $(CONFIG_USE_PRPLMESH_WHM), $(if $(CONFIG_DEBUG),10240k,7400k), $(if $(CONFIG_DEBUG),10240k,7168k))
	IMAGE_SIZE := 25344k
	IMAGE/sysupgrade.bin := append-kernel | pad-to $$$$(KERNEL_SIZE) | append-rootfs | pad-rootfs | append-metadata
endef
TARGET_DEVICES += qcom_alxx

define Device/qcom_al01-c1
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := Qualcomm Technologies, Inc.
	DEVICE_MODEL := AP-AL01-C1
	DEVICE_VARIANT := C1
	BOARD_NAME := ap-al01.1-c1
	BUILD_DTS_ipq9574-al01-c1 := 1
	SOC := ipq9574
	KERNEL_INSTALL := 1
	KERNEL_SIZE := $(if $(CONFIG_DEBUG),8680k,7000k)
	IMAGE_SIZE := 25344k
	IMAGE/sysupgrade.bin := append-kernel | pad-to $$$$(KERNEL_SIZE) | append-rootfs | pad-rootfs | append-metadata
endef
TARGET_DEVICES += $(if $(CONFIG_LINUX_5_4), qcom_al01-c1)

define Device/qcom_al02-c1
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := Qualcomm Technologies, Inc.
	DEVICE_MODEL := AP-AL02-C1
	DEVICE_VARIANT := C1
	BOARD_NAME := ap-al02-c1
	BUILD_DTS_ipq9574-al02-c1 := 1
	SOC := ipq9574
	KERNEL_INSTALL := 1
	KERNEL_SIZE := $(if $(CONFIG_DEBUG),8680k,7000k)
	IMAGE_SIZE := 25344k
	IMAGE/sysupgrade.bin := append-kernel | pad-to $$$$(KERNEL_SIZE) | append-rootfs | pad-rootfs | append-metadata
endef
TARGET_DEVICES += $(if $(CONFIG_LINUX_5_4), qcom_al02-c1)

define Device/qcom_al02-c2
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := Qualcomm Technologies, Inc.
	DEVICE_MODEL := AP-AL02-C2
	DEVICE_VARIANT := C2
	BOARD_NAME := ap-al02-c2
	BUILD_DTS_ipq9574-al02-c2 := 1
	SOC := ipq9574
	KERNEL_INSTALL := 1
	KERNEL_SIZE := $(if $(CONFIG_DEBUG),8680k,7000k)
	IMAGE_SIZE := 25344k
	IMAGE/sysupgrade.bin := append-kernel | pad-to $$$$(KERNEL_SIZE) | append-rootfs | pad-rootfs | append-metadata
endef
TARGET_DEVICES += $(if $(CONFIG_LINUX_5_4), qcom_al02-c2)

define Device/qcom_al02-c7
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := Qualcomm Technologies, Inc.
	DEVICE_MODEL := AP-AL02-C7
	DEVICE_VARIANT := C7
	BOARD_NAME := ap-al02.1-c7
	BUILD_DTS_ipq9574-al02-c7 := 1
	SOC := ipq9574
	KERNEL_INSTALL := 1
	KERNEL_SIZE := $(if $(CONFIG_DEBUG),8680k,7000k)
	IMAGE_SIZE := 25344k
	IMAGE/sysupgrade.bin := append-kernel | pad-to $$$$(KERNEL_SIZE) | append-rootfs | pad-rootfs | append-metadata
endef
TARGET_DEVICES += $(if $(CONFIG_LINUX_5_4), qcom_al02-c7)

define Device/qcom_rdp433
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := Qualcomm Technologies, Inc.
	DEVICE_MODEL := RDP433
	DEVICE_VARIANT := AP-AL02-C4
	BOARD_NAME := ap-al02.1-c4
	BUILD_DTS_ipq9574-rdp433 := 1
	SOC := ipq9574
	KERNEL_INSTALL := 1
	KERNEL_SIZE := $(if $(CONFIG_DEBUG),8680k,7000k)
	IMAGE_SIZE := 25344k
	IMAGE/sysupgrade.bin := append-kernel | pad-to $$$$(KERNEL_SIZE) | append-rootfs | pad-rootfs | append-metadata
endef
TARGET_DEVICES += qcom_rdp433

define Device/prpl_freedom
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := Prpl
	DEVICE_MODEL := Freedom
	DEVICE_VARIANT :=
	BOARD_NAME := prpl-freedom
	BUILD_DTS_ipq9574-freedom := 1
	SOC := ipq9574
	KERNEL_INSTALL := 1
	KERNEL_SIZE := $(if $(CONFIG_DEBUG),8680k,7000k)
	IMAGE_SIZE := 25344k
	IMAGE/sysupgrade.bin := append-kernel | pad-to $$$$(KERNEL_SIZE) | append-rootfs | pad-rootfs | append-metadata
endef
TARGET_DEVICES += prpl_freedom

define Device/qcom_db-al01-c2
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := Qualcomm Technologies, Inc.
	DEVICE_MODEL := DB-AL01-C2
	DEVICE_VARIANT := DB-AL01-C2
	BOARD_NAME := db-al01-c2
	BUILD_DTS_ipq9574-db-al01-c2 := 1
	SOC := ipq9574
	KERNEL_INSTALL := 1
	KERNEL_SIZE := $(if $(CONFIG_DEBUG),8680k,7000k)
	IMAGE_SIZE := 25344k
	IMAGE/sysupgrade.bin := append-kernel | pad-to $$$$(KERNEL_SIZE) | append-rootfs | pad-rootfs | append-metadata
endef
TARGET_DEVICES += qcom_db-al01-c2


# SBE1V1K (Askey RTQ7300T) port: Copyright (c) 2026 Orangeyoo <Orangeyoo@50848>
define Device/sbe1v1k_lite
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := SBE1V1K-Lite
	DEVICE_MODEL := SBE1V1K
	DEVICE_ALT0_VENDOR := Askey
	DEVICE_ALT0_MODEL := RTQ7300T
	DEVICE_ALT1_VENDOR := Spectrum
	DEVICE_ALT1_MODEL := SBE1V1K
	BOARD_NAME := sbe1v1k
	# The device is named sbe1v1k_lite, so Device/Default would derive
	# ipq9574-lite from the last "_" word; the board DTS is ipq9574-sbe1v1k.
	DEVICE_DTS := ipq9574-sbe1v1k
	SOC := ipq9574
	# sysupgrade compares the image metadata with /tmp/sysinfo/board_name,
	# which is the DT compatible "askey,sbe1v1k". The default
	# ("askey,sbe1v1k", from the device id) made every in-OS upgrade
	# fail with "Device askey,sbe1v1k not supported by this image".
	SUPPORTED_DEVICES := askey,sbe1v1k
	# 1.x-verified FIT shape for the vendor APPSBL (see /work/fitwork
	# sbe1v1k-lite-r16x.its): @-delimited image names and a "conf@1" default
	# configuration.  Both are consumed by include/image-commands.mk
	# Build/fit (-l / -c) and scripts/mkits.sh, which with a single
	# DEVICE_DTS produce kernel@1 / fdt@1 / configurations.default="conf@1".
	DEVICE_DTS_DELIMITER := @
	DEVICE_DTS_CONFIG := conf@1
	# 6.6 arm64 Image text_offset is 0 (arch/arm64/kernel/image.h) and
	# CONFIG_RELOCATABLE is not set for ipq95xx 6.6, so the load address
	# must be 2MB-aligned (u-boot booti_setup enforces this and, for a
	# non-relocatable image, relocates the kernel to DRAM base + text_offset
	# regardless).  0x42000000 is 2MB-aligned, sits in the same 0x42xxxxxx
	# region the board's boot flow already uses (1.x FIT loaded a 5.4 kernel
	# at 0x42080000 = 0x42000000 + 5.4 text_offset 0x80000) and equals the
	# QSDK ipq95xx Device/Default value for 64bit + CONFIG_ENABLE_UBI_CORE.
	KERNEL_LOADADDR := 0x42000000
	KERNEL_INSTALL := 1
	# Standard SBE1V1K mainline layout: P25 0:HLOS holds a 7 MiB kernel FIT,
	# P27 rootfs holds up to 122 MiB squashfs, P29 rootfs_data is 512 MiB and
	# the YYH http-uboot chainloader lives in rsvd_2 (P40).
	KERNEL_SIZE := 7168k
	IMAGE_SIZE := 122M
	# P2 trim: debug/RF/telemetry, VPN-server and PON/MACsec extras.
	# Several are absent from the Lite feed, so they must also be
	# deselected here or the opkg rootfs assembly cannot resolve them.
	DEVICE_PACKAGES := kmod-ath12k sbe1v1k-lite-firmware-qcn9224 \
		luci-app-store luci-app-nikki nikki mihomo luci-app-sbe-toolbox \
		-dnsmasq-dhcpv6 dnsmasq-full sbe1v1k-lite-defaults sbe-pppoe-padt \
		sbe1v1k-lite-bdf kmod-hwmon-pwmfan kmod-qca-nss-ecm-standard \
		-kmod-qca-nss-eip -kmod-qca-nss-eip-crypto -kmod-qca-nss-eip-ipsec \
		-mwan3 luci-app-adblock adblock luci-app-package-manager \
		luci-lib-fs luci-app-turboacc luci-app-sbe-hardware \
		cgroupfs-mount yq kmod-inet-diag kmod-nft-socket kmod-nft-tproxy kmod-dummy -syslog-ng kmod-leds-pwm \
		-haproxy -docker -dockerd -containerd -docker-compose -runc \
		-luci-app-dockerman -luci-lib-docker -luci-i18n-dockerman-zh-cn \
		-luci-app-passwall -luci-i18n-passwall-zh-cn -xray-core -sing-box \
		-luci-app-openclash -sbe1v1k-lite-openclash-core -luci-app-ddns \
		-ddns-scripts -ddns-scripts-services -tcpdump -file -openssl-util \
		-tailscale -zerotier \
		-v2ray-geoip -v2ray-geosite -chinadns-ng -microsocks -dns2socks \
		-tcping -btrfs-progs -kmod-fs-btrfs \
		block-mount blkid \
		wget-ssl fstrim \
		kmod-tun \
		-control-app-open -sigma-dut-open -cnssdiag -myftm \
		-athtestcmd-lith-nl -udtool -wifitelemetry -qca-rptr-mgr \
		-qca-spectral -athstruct-parser -extmon -kmod-telemetry-agent \
		-athdiag -ath11k-fwtest -ath11k-qdss -cfr_tools \
		-perf -qsig -minidump -common-headers \
		-profilerd -kmod-qca-mmap-telemetry -ftm -diag \
		-qca-cfg80211tool -qca-cfg80211 -qca-acfg \
		-strongswan -strongswan-default -strongswan-mod-ctr -strongswan-mod-gcm \
		-strongswan-mod-kdf -strongswan-mod-openssl -strongswan-mod-uci \
		-xl2tpd -ppp-mod-pptp -rp-pppoe-server -lacpd \
		-quagga -quagga-ripd -quagga-zebra -quagga-watchquagga \
		-quagga-vtysh -kmod-ipsec -kmod-ipsec4 -kmod-ipsec6 \
		-iptables-mod-ipsec -map -464xlat -tayga \
		-ds-lite -6rd -kmod-l2tp -kmod-l2tp-ip -kmod-l2tp-eth \
		-kmod-pppol2tp -kmod-pptp \
		-omci-pon -nss-pon-drv -kmod-rsrcmgr-netstandby-drv -fastrpc \
		-kmod-qca-nss-macsec -wpad-macsec -qca-wpa-supplicant-macsec \
		-qca-hostap-macsec -qca-hapd-supp-macsec \
		-qca-sal-qos-test -qca-sal-rule-test -nss-udp-st \
		-kmod-nss-udp-st-drv -kmod-qca-nss-ppe-tunipip6 \
		-kmod-qca-nss-ppe-gre-mgr -kmod-qca-nss-ppe-vxlanmgr \
		-kmod-qca-nss-ppe-mapt -kmod-qca-nss-ppe-l2tp \
		-kmod-qca-nss-ppe-mirror-test -kmod-emesh-sp \
		-kmod-qca-sdc-drv -kmod-qca-sac-drv \
		-hmp_performance_governor -wififw_mount_script \
		-qca-qmi-framework -qca-wlanfw-upgrade -qti-license-pfm \
		-dashboard -qti-softsku-license-loader-libs \
		-llcc-perfmon-scripts -qca-rfs-tftp -rproc-fw-mount \
		-kmod-noc-dp-drv -kmod-llcc_perfmon \
		-qca-wifi-hk-fw-hw1-10.4-asic -qca-nsm-app \
		-udp-clf -kmod-sound-soc-ipq -kmod-bootconfig \
		-kmod-ata-core -kmod-ata-ahci -kmod-ata-ahci-platform -kmod-scsi-core \
		-kmod-usb-storage -kmod-usb-uas -kmod-nls-cp437 -kmod-nls-iso8859-1 \
		-kmod-fs-msdos -kmod-fs-vfat -kmod-fs-ntfs -ntfs-3g \
		-losetup -luci-app-samba4 -samba4-server -samba4-libs \
		-samba4-utils -alsa -kmod-usb-net -kmod-usb-net-rtl8152 \
		-kmod-input-evdev -kmod-gpio-pcf857x \
		-kmod-bonding -vxlan -kmod-vxlan -kmod-gre6 \
		-linuxptp -mcproxy -rp-pppoe-relay -isc-dhcp-relay-ipv6 \
		-arptables -arptables-nft -arptables-legacy \
		-kmod-ipt-sctp -iptables-mod-sctp \
		-kmod-ipt-physdev -iptables-mod-physdev \
		-ebtables-legacy -ebtables-legacy-utils \
		-kmod-ebtables -kmod-ebtables-ipv4 -kmod-ebtables-ipv6 \
		-zram-swap -sysstat -kmod-ath11k \
		-kmod-usb3 -kmod-usb-phy-ipq807x -kmod-usb-dwc3-qcom-internal
	# The inherited QSDK_Open profile selects the NSS EIP (EIP197 inline
	# IPsec engine) chain, but its firmware package qca-nss-fw-eip-al has
	# no provider in this tree, so the opkg rootfs assembly fails on the
	# unresolved dependency. The engine is unusable without that blob and
	# is unrelated to NAT/WiFi acceleration (nss-drv/ppe/ecm), hence the
	# explicit per-device deselect.
	# Standard OpenWrt sysupgrade tar (CONTROL + kernel FIT + squashfs root)
	# for the mainline partition map.  BOARD=askey_sbe1v1k and
	# SBE1V1K_LAYOUT=mainline let YYH HTTP recovery and platform.sh select
	# the mainline targets unambiguously.
	IMAGE/sysupgrade.bin := sbe1v1k-sysupgrade-tar | append-metadata
	IMAGE/sysupgrade.bin/squashfs :=
endef
TARGET_DEVICES += sbe1v1k_lite
