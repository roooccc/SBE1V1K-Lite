include $(TOPDIR)/rules.mk
PKG_NAME:=sbe1v1k-lite-defaults
PKG_VERSION:=1.4
PKG_RELEASE:=2
include $(INCLUDE_DIR)/package.mk
define Package/sbe1v1k-lite-defaults
  SECTION:=base
  CATEGORY:=Base system
  TITLE:=SBE1V1K-Lite 2.0 factory defaults (LAN 30.1 + per-unit wireless layout)
  # 99-z-overlay-selfheal formats the overlay partition with mkfs.ext4
  DEPENDS:=+e2fsprogs +wiro-ppe-qos
  PKGARCH:=all
endef
define Build/Prepare
endef
define Build/Compile
endef
define Package/sbe1v1k-lite-defaults/install
	$(INSTALL_DIR) $(1)/usr/share/ucode
	$(CP) ./files/usr/share/ucode/. $(1)/usr/share/ucode/
	$(INSTALL_DIR) $(1)/www/luci-static/resources/sbelite
	$(INSTALL_DATA) ./files/www/luci-static/resources/sbelite/common.js $(1)/www/luci-static/resources/sbelite/common.js
	$(INSTALL_DIR) $(1)/usr/share/wiro
	$(INSTALL_DATA) ./files/usr/share/wiro/oui.txt $(1)/usr/share/wiro/
	$(INSTALL_BIN) ./files/usr/share/wiro/enrich_clients.uc $(1)/usr/share/wiro/
	$(INSTALL_BIN) ./files/usr/share/wiro/sync_leases.uc $(1)/usr/share/wiro/
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/etc/init.d/factory-wireless $(1)/etc/init.d/
	$(INSTALL_BIN) ./files/usr/sbin/factory-wireless-layout $(1)/usr/sbin/
	$(INSTALL_BIN) ./files/etc/init.d/sbe-wifi-guard $(1)/etc/init.d/
	$(INSTALL_BIN) ./files/etc/init.d/sbe-wifi-performance $(1)/etc/init.d/
	$(INSTALL_BIN) ./files/etc/init.d/sbe-opkg-db $(1)/etc/init.d/
	$(INSTALL_BIN) ./files/etc/init.d/sbe-uboot-guard $(1)/etc/init.d/
	$(INSTALL_BIN) ./files/etc/init.d/wiro-qos $(1)/etc/init.d/
	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_BIN) ./files/etc/hotplug.d/iface/95-wiro-qos $(1)/etc/hotplug.d/iface/
	$(INSTALL_DIR) $(1)/etc/hotplug.d/ieee80211
	$(INSTALL_BIN) ./files/etc/hotplug.d/ieee80211/05-sbe-wifi-config $(1)/etc/hotplug.d/ieee80211/
	$(INSTALL_BIN) ./files/etc/hotplug.d/ieee80211/20-sbe-wifi-start $(1)/etc/hotplug.d/ieee80211/
	$(INSTALL_BIN) ./files/usr/sbin/sbe-wireless-relay $(1)/usr/sbin/
	$(INSTALL_DIR) $(1)/etc/rc.d
	ln -sf ../init.d/sbe-opkg-db $(1)/etc/rc.d/S13sbe-opkg-db
	ln -sf ../init.d/sbe-uboot-guard $(1)/etc/rc.d/S98sbe-uboot-guard
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(CP) ./files/etc/uci-defaults/. $(1)/etc/uci-defaults/
	$(INSTALL_DIR) $(1)/etc/config
	$(CP) ./files/etc/config/. $(1)/etc/config/
	$(INSTALL_DIR) $(1)/lib/functions
	$(INSTALL_DATA) ./files/lib/functions/sbe-common.sh $(1)/lib/functions/sbe-common.sh
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./files/lib/upgrade/keep.d/sbe1v1k-lite-defaults $(1)/lib/upgrade/keep.d/
	$(INSTALL_DIR) $(1)/etc/sysctl.d
	$(INSTALL_DATA) ./files/etc/sysctl.d/13-sbe-tcp-cubic.conf $(1)/etc/sysctl.d/
endef
$(eval $(call BuildPackage,sbe1v1k-lite-defaults))
