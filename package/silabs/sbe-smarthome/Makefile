include $(TOPDIR)/rules.mk

PKG_NAME:=sbe-smarthome
PKG_VERSION:=1.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-or-later
PKG_MAINTAINER:=SBE1V1K-Lite

include $(INCLUDE_DIR)/package.mk

define Package/sbe-smarthome
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=SBE1V1K optional Smart Home Hub control plane (Docker/HA offline deploy)
  DEPENDS:=+dockerd +docker +containerd +runc +sbe-bt
  PKGARCH:=all
endef

define Package/sbe-smarthome/description
  Optional control plane for a Wiro-style smart home hub. Disabled by default.
  Uses the dedicated P42 user_data partition as /srv/sbe-data, runs the bundled
  Docker runtime only on demand, and loads Home Assistant / BLE proxy images
  from a separately uploaded offline package.
endef

define Build/Prepare
endef

define Build/Compile
endef

define Package/sbe-smarthome/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/sbe_smarthome $(1)/etc/config/sbe_smarthome
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/sbe-smarthome $(1)/etc/init.d/sbe-smarthome
	$(INSTALL_DIR) $(1)/etc/rc.d
	ln -sf ../init.d/sbe-smarthome $(1)/etc/rc.d/S98sbe-smarthome
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/etc/uci-defaults/99-sbe-smarthome $(1)/etc/uci-defaults/99-sbe-smarthome
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/sbe-smarthome-ctl $(1)/usr/sbin/sbe-smarthome-ctl
	$(INSTALL_DIR) $(1)/www/cgi-bin
	$(INSTALL_BIN) ./files/www/cgi-bin/sbe-smarthome-upload $(1)/www/cgi-bin/sbe-smarthome-upload
	$(INSTALL_DIR) $(1)/usr/share/sbe-smarthome/sbe_hub
	$(INSTALL_DATA) ./files/usr/share/sbe-smarthome/sbe_hub/__init__.py $(1)/usr/share/sbe-smarthome/sbe_hub/__init__.py
	$(INSTALL_DATA) ./files/usr/share/sbe-smarthome/sbe_hub/manifest.json $(1)/usr/share/sbe-smarthome/sbe_hub/manifest.json
	$(INSTALL_DIR) $(1)/usr/share/sbe-smarthome/scripts
	$(INSTALL_DATA) ./files/usr/share/sbe-smarthome/scripts/sync_proxies.py $(1)/usr/share/sbe-smarthome/scripts/sync_proxies.py
	$(INSTALL_DATA) ./files/usr/share/sbe-smarthome/scripts/sync_homekit.py $(1)/usr/share/sbe-smarthome/scripts/sync_homekit.py
endef

$(eval $(call BuildPackage,sbe-smarthome))
