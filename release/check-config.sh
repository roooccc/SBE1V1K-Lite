#!/bin/sh
# Copyright (c) 2026 Orangeyoo <Orangeyoo@50848>
# Assert the resolved .config still carries every release-critical setting.
set -eu
C=${1:-.config}
fail=0
need() { grep -qxF "$1" "$C" || { echo "check-config: missing: $1"; fail=1; }; }
deny() { if grep -qxF "$1" "$C"; then echo "check-config: forbidden: $1"; fail=1; fi; }

need 'CONFIG_TARGET_DEVICE_ipq95xx_generic_DEVICE_sbe1v1k_lite=y'
need 'CONFIG_TARGET_ipq95xx_generic_SBE1V1K_Lite=y'
need '# CONFIG_DEBUG is not set'
need '# CONFIG_DEVEL is not set'
need '# CONFIG_PACKAGE_syslog-ng is not set'
# luci-app-passwall is intentionally disabled; defconfig does not emit its sub-menu options.
need '# CONFIG_PACKAGE_kmod-qca-nss-eip is not set'
need 'CONFIG_PACKAGE_logd=y'
need 'CONFIG_PACKAGE_sbe1v1k-lite-defaults=y'
need 'CONFIG_PACKAGE_sbe-pppoe-padt=y'
need 'CONFIG_PACKAGE_kmod-ath12k=y'
need 'CONFIG_PACKAGE_wpad-mesh-openssl=y'
need 'CONFIG_PACKAGE_kmod-qca-nss-dp=y'
need 'CONFIG_PACKAGE_kmod-qca-nss-ecm-standard=y'
need 'CONFIG_PACKAGE_kmod-qca-nss-ppe-ds=y'
need 'CONFIG_PACKAGE_kmod-leds-pwm=y'	# status LED is on the PWM block
need 'CONFIG_PACKAGE_kmod-bluetooth=y'
need 'CONFIG_PACKAGE_libcpc=y'
need 'CONFIG_PACKAGE_cpcd=y'
need 'CONFIG_PACKAGE_cpc-hci-bridge=y'
need 'CONFIG_PACKAGE_bluez-utils=y'
need 'CONFIG_PACKAGE_bluez-utils-extra=y'
need 'CONFIG_PACKAGE_bluez-daemon=y'
need 'CONFIG_PACKAGE_dbus=y'
need 'CONFIG_PACKAGE_sbe-bt=y'
need 'CONFIG_PACKAGE_sbe-smarthome=y'
need 'CONFIG_PACKAGE_dockerd=y'
need 'CONFIG_PACKAGE_docker=y'
need 'CONFIG_PACKAGE_containerd=y'
need 'CONFIG_PACKAGE_runc=y'
# QCA feed overrides must be active (see release/feeds.sh)
grep -q '^CONFIG_OVERRIDE_PKGS="hostapd mac80211 qca-nss-dp qca-ssdk wifi-scripts"$' "$C" || { echo "check-config: feed overrides differ: $(grep ^CONFIG_OVERRIDE_PKGS "$C")"; fail=1; }
for d in prpl_freedom qcom_alxx qcom_db-al01-c2 qcom_rdp433; do
	deny "CONFIG_TARGET_DEVICE_ipq95xx_generic_DEVICE_$d=y"
done
for p in sbe1v1k-cpc sbe1v1k-bt-gateway; do
	deny "CONFIG_PACKAGE_$p=y"
done
# The Lite profile must not silently regress to the QSDK_Open bring-up set.
for p in samba4-server samba4-libs luci-app-samba4 strongswan alsa \
	avahi-dbus-daemon kmod-ath11k control-app-open iperf3 \
	kmod-bonding kmod-vxlan kmod-gre6 kmod-emesh-sp \
	kmod-usb3 kmod-usb-storage kmod-ata-core kmod-scsi-core kmod-aqr-phy \
	kmod-fs-ntfs ntfs-3g 464xlat 6rd kmod-pptp; do
	deny "CONFIG_PACKAGE_$p=y"
done
for p in kmod-qca-nss-macsec wpad-macsec wpad-macsec-noextns \
	kmod-ipt-sctp iptables-mod-sctp; do
	deny "CONFIG_PACKAGE_$p=y"
	deny "CONFIG_PACKAGE_$p=m"
done
for p in ell libzstd libtirpc gpiod-tools libgpiod i2c-tools libi2c \
	rng-tools iputils-tracepath iputils-tracepath6; do
	deny "CONFIG_PACKAGE_$p=y"
	deny "CONFIG_PACKAGE_$p=m"
done
if grep -q '^CONFIG_PACKAGE_uboot-.*ipq9574.*=y' "$C"; then echo 'check-config: reference-board U-Boot packages selected (stale target metadata?)'; fail=1; fi
grep -q '^CONFIG_VERSION_NUMBER="[0-9]' "$C" || { echo "check-config: no version"; fail=1; }
[ $fail = 0 ] && echo "check-config: OK"
exit $fail
