include $(TOPDIR)/target/linux/feeds/profiles/qsdk.mk

# SBE1V1K Lite profile.
#
# The inherited QSDK_Open profile is a bring-up profile: it selects Samba,
# strongSwan, ALSA, the USB/ATA storage stack, ath11k, MACsec, the NSS tunnel
# managers and the whole QSDK test/debug set.  The device package list in
# generic.mk can only subtract from the device package list; it cannot remove
# a package that QSDK_Open itself selects, so the image kept the full set.
#
# This profile keeps the Wi-Fi 7 / NSS datapath and the normal router feature
# set, but starts from a trimmed package list.  generic.mk still adds the
# board/userland packages (iStoreOS, PassWall, OpenClash, Docker, ...).
SBE1V1K_LITE_DROP := \
	$(STORAGE) $(AUDIO) $(CNSS_DIAG) $(FAILSAFE) $(DIAG) $(FTM) \
	$(COREBSP_UTILS) $(KPI) $(USB_ETHERNET) $(MINIDUMP) $(MACSEC_OPEN_PKGS) \
	$(PON_PKGS) $(FASTRPC) $(ERP) $(PRPLMESH_DEP_PKGS) \
	control-app-open sigma-dut-open cnssdiag myftm kmod-telemetry-agent \
	athtestcmd-lith-nl udtool qca-cfg80211tool wifitelemetry qca-acfg \
	qca-rptr-mgr qca-cfg80211 qca-spectral athstruct-parser extmon \
	athdiag ath11k-fwtest ath11k-qdss cfr_tools perf qsig \
	kmod-noc-dp-drv kmod-llcc_perfmon llcc-perfmon-scripts \
	profilerd luci-app-samba4 samba4-server samba4-libs samba4-utils \
	alsa alsa-utils alsa-lib alsa-ucm-conf kmod-sound-soc-ipq \
	strongswan strongswan-default strongswan-mod-ctr strongswan-mod-gcm \
	strongswan-mod-kdf strongswan-mod-openssl strongswan-mod-uci \
	iperf3 libunwind syslog-ng \
	mcproxy mwan3 rp-pppoe-relay linuxptp \
	kmod-bonding vxlan kmod-vxlan kmod-gre6 kmod-emesh-sp \
	xl2tpd ppp-mod-pptp rp-pppoe-server lacpd isc-dhcp-relay-ipv6 \
	quagga quagga-ripd quagga-zebra quagga-watchquagga quagga-vtysh \
	kmod-ipsec kmod-ipsec4 kmod-ipsec6 iptables-mod-ipsec \
	map 464xlat tayga ds-lite 6rd kmod-l2tp kmod-l2tp-ip kmod-l2tp-eth \
	kmod-pppol2tp kmod-pptp kmod-ipt-sctp iptables-mod-sctp \
	kmod-ipt-physdev iptables-mod-physdev kmod-qca-mmap-telemetry \
	omci-pon nss-pon-drv kmod-rsrcmgr-netstandby-drv fastrpc \
	kmod-qca-nss-macsec wpad-macsec wpad-macsec-noextns qca-wpa-supplicant-macsec \
	qca-hostap-macsec qca-hapd-supp-macsec \
	qca-sal-qos-test qca-sal-rule-test nss-udp-st kmod-nss-udp-st-drv \
	kmod-qca-nss-ppe-lag-mgr kmod-qca-nss-ppe-tunipip6 \
	kmod-qca-nss-ppe-gre-mgr kmod-qca-nss-ppe-vxlanmgr \
	kmod-qca-nss-ppe-mapt kmod-qca-nss-ppe-l2tp \
	kmod-qca-nss-ppe-mirror-test kmod-qca-nss-ppe-tun \
	kmod-qca-nss-crypto kmod-qca-nss-cfi-cryptoapi \
	kmod-qca-nss-eip kmod-qca-nss-eip-crypto kmod-qca-nss-eip-ipsec \
	kmod-qca-sdc-drv kmod-qca-sac-drv hmp_performance_governor kmod-aqr-phy \
	wififw_mount_script qca-qmi-framework qca-wlanfw-upgrade \
	qti-license-pfm dashboard qti-softsku-license-loader-libs \
	llcc-perfmon-scripts qca-rfs-tftp rproc-fw-mount kmod-qca-debug-uio \
	kmod-noc-dp-drv kmod-llcc_perfmon qca-wifi-hk-fw-hw1-10.4-asic \
	qca-nsm-app udp-clf kmod-bootconfig \
	kmod-ata-core kmod-ata-ahci kmod-ata-ahci-platform kmod-scsi-core \
	kmod-usb-storage kmod-usb-uas kmod-nls-cp437 kmod-nls-iso8859-1 \
	kmod-fs-msdos kmod-fs-vfat kmod-fs-ntfs ntfs-3g \
	kmod-usb-net kmod-usb-net-rtl8152 kmod-input-evdev kmod-gpio-pcf857x \
	kmod-usb3 kmod-usb-phy-ipq807x kmod-usb-dwc3-qcom-internal \
	kmod-ath11k zram-swap sysstat \
	i2c-tools libi2c iputils-tracepath iputils-tracepath6 libtirpc \
	rng-tools ell gpiod-tools libgpiod libzstd \
	luci-app-ddns ddns-scripts ddns-scripts-services luci-i18n-ddns-zh-cn \
	tcpdump file openssl-util libmagic libpcap1 tailscale zerotier \
	luci-app-passwall passwall passwall_server luci-i18n-passwall-zh-cn \
	luci-app-openclash sbe1v1k-lite-openclash-core xray-core sing-box

define Profile/SBE1V1K_Lite
	NAME:=SBE1V1K Lite Profile
	PACKAGES:=$(filter-out $(SBE1V1K_LITE_DROP), \
		$(OPENWRT_BASIC) $(OPENWRT_STANDARD) $(STORAGE) $(TEST_TOOLS) \
		$(AUDIO) $(CNSS_DIAG) $(FAILSAFE) $(DIAG) $(FTM) \
		$(COREBSP_UTILS) $(KPI) $(WIFI_OPEN_PKGS) -qca-thermald $(UTILS) \
		$(USB_ETHERNET) $(MINIDUMP) $(MACSEC_OPEN_PKGS) \
		-qca-cnss-daemon qca-wifi-hk-fw-hw1-10.4-asic athdiag qrtr \
		ath11k-fwtest ath11k-qdss -qapp-store libtirpc cfr_tools syslog-ng \
		iperf3 libunwind perf qsig kmod-noc-dp-drv kmod-llcc_perfmon \
		llcc-perfmon-scripts $(PRPLMESH_DEP_PKGS) $(NSS_OPEN) \
		$(PON_PKGS) $(FASTRPC) $(ERP) hmp_performance_governor)
endef

define Profile/SBE1V1K_Lite/Description
	Trimmed QSDK Open profile for the SBE1V1K (IPQ9574) router.
	Keeps Wi-Fi 7, NSS datapath and the normal router feature set;
	drops Samba, strongSwan, ALSA, USB/ATA storage, ath11k, MACsec,
	bonding/VXLAN/GRE and the QSDK test/debug packages.
endef

$(eval $(call Profile,SBE1V1K_Lite))
