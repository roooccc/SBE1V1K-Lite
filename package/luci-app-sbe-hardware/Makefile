include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-sbe-hardware
PKG_VERSION:=1.2
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0
PKG_MAINTAINER:=SBE1V1K-Lite

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-sbe-hardware
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=SBE1V1K hardware control (LED + fan + service switches)
  DEPENDS:=+luci-base +sbe1v1k-lite-defaults
  PKGARCH:=all
endef

define Package/luci-app-sbe-hardware/description
  LuCI pages for the RGB status LED (on/off, brightness, colour, night mode),
  the PWM fan (auto / quiet / balanced / performance / manual) and the
  default service switches (OpenClash, PassWall, Tailscale, ZeroTier, HAProxy).
endef

define Package/luci-app-sbe-hardware/install
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/sbe-hardware
	$(CP) ./htdocs/luci-static/resources/view/sbe-hardware/*.js $(1)/www/luci-static/resources/view/sbe-hardware/
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(CP) ./root/usr/share/luci/menu.d/*.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(CP) ./root/usr/share/rpcd/acl.d/*.json $(1)/usr/share/rpcd/acl.d/
	$(INSTALL_DIR) $(1)/etc/config
	$(CP) ./root/etc/config/sbe_fan $(1)/etc/config/
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./root/etc/init.d/sbe-fan $(1)/etc/init.d/
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./root/usr/sbin/sbe-fan $(1)/usr/sbin/
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./root/etc/uci-defaults/99-sbe-fan $(1)/etc/uci-defaults/
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./root/lib/upgrade/keep.d/luci-app-sbe-hardware $(1)/lib/upgrade/keep.d/
endef

define Build/Compile
endef

$(eval $(call BuildPackage,luci-app-sbe-hardware))
