include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-sbe-hardware
PKG_VERSION:=1.3
PKG_RELEASE:=4
PKG_LICENSE:=GPL-2.0
PKG_MAINTAINER:=SBE1V1K-Lite

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-sbe-hardware
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=SBE1V1K hardware control (home + services + relay + device management)
  DEPENDS:=+luci-base +sbe1v1k-lite-defaults
  PKGARCH:=all
endef

define Package/luci-app-sbe-hardware/description
  Native LuCI homepage, LAN device management (DHCP tags, per-device speed
  limit and internet time schedules), service switches, wireless relay
  (WISP) and tuning options.
  The PWM fan stays under the kernel thermal governor (step_wise);
  no user_space fan modes are provided.
endef

define Package/luci-app-sbe-hardware/install
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/sbe-hardware
	$(CP) ./htdocs/luci-static/resources/view/sbe-hardware/*.js $(1)/www/luci-static/resources/view/sbe-hardware/
	$(INSTALL_DATA) ./htdocs/luci-static/resources/sbelite.css $(1)/www/luci-static/resources/sbelite.css
	$(INSTALL_DIR) $(1)/www/luci-static/resources/sbelite
	$(CP) ./htdocs/luci-static/resources/sbelite/*.js $(1)/www/luci-static/resources/sbelite/
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(CP) ./root/usr/share/luci/menu.d/*.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(CP) ./root/usr/share/rpcd/acl.d/*.json $(1)/usr/share/rpcd/acl.d/
	$(INSTALL_DIR) $(1)/usr/libexec
	$(INSTALL_BIN) ./root/usr/libexec/sbe-home.uc $(1)/usr/libexec/sbe-home.uc
	$(INSTALL_BIN) ./root/usr/libexec/sbe-lanctrl.uc $(1)/usr/libexec/sbe-lanctrl.uc
	$(INSTALL_DIR) $(1)/usr/share/ucode
	$(CP) ./root/usr/share/ucode/*.uc $(1)/usr/share/ucode/
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./root/usr/sbin/sbe-lanctrl-apply $(1)/usr/sbin/sbe-lanctrl-apply
	$(INSTALL_BIN) ./root/usr/sbin/sbe-lanctrl-speed $(1)/usr/sbin/sbe-lanctrl-speed
	$(INSTALL_BIN) ./root/usr/sbin/sbe-wireless-relay $(1)/usr/sbin/sbe-wireless-relay
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./root/etc/init.d/sbe-lanctrl $(1)/etc/init.d/sbe-lanctrl
	$(INSTALL_DIR) $(1)/etc/rc.d
	ln -sf ../init.d/sbe-lanctrl $(1)/etc/rc.d/S99sbe-lanctrl
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./root/etc/uci-defaults/99-sbe-lanctrl-cron $(1)/etc/uci-defaults/99-sbe-lanctrl-cron
endef

define Build/Compile
endef

$(eval $(call BuildPackage,luci-app-sbe-hardware))
