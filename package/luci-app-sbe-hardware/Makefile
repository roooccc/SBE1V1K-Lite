include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-sbe-hardware
PKG_VERSION:=1.3
PKG_RELEASE:=2
PKG_LICENSE:=GPL-2.0
PKG_MAINTAINER:=SBE1V1K-Lite

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-sbe-hardware
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=SBE1V1K hardware control (LED + service switches + performance)
  DEPENDS:=+luci-base +sbe1v1k-lite-defaults
  PKGARCH:=all
endef

define Package/luci-app-sbe-hardware/description
  LuCI pages for the RGB status LED (on/off, brightness, colour, night mode),
  the default service switches (OpenClash, Tailscale, ZeroTier) and tuning
  options. The PWM fan stays under the kernel thermal governor (step_wise);
  no user_space fan modes are provided.
endef

define Package/luci-app-sbe-hardware/install
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/sbe-hardware
	$(CP) ./htdocs/luci-static/resources/view/sbe-hardware/*.js $(1)/www/luci-static/resources/view/sbe-hardware/
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(CP) ./root/usr/share/luci/menu.d/*.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(CP) ./root/usr/share/rpcd/acl.d/*.json $(1)/usr/share/rpcd/acl.d/
endef

define Build/Compile
endef

$(eval $(call BuildPackage,luci-app-sbe-hardware))
