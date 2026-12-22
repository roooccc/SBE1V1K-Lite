include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-sbe-toolbox
PKG_VERSION:=1.2
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0
PKG_MAINTAINER:=SBE1V1K-Lite

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-sbe-toolbox
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=SBE1V1K-Lite toolbox (eMMC health, 6GHz Mesh, Wi-Fi roaming, Bluetooth, Smart Home)
  DEPENDS:=+luci-base +sbe1v1k-lite-defaults +luci-app-sbe-hardware +sbe-bt +sbe-smarthome
  PKGARCH:=all
endef

define Package/luci-app-sbe-toolbox/description
  Native LuCI views, rpcd backend and mesh-sync CGI for the SBE1V1K-Lite
  toolbox: eMMC health, 6GHz Mesh wizard and 802.11k/v/r roaming settings.
endef

define Package/luci-app-sbe-toolbox/install
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/sbetoolbox
	$(CP) ./htdocs/luci-static/resources/view/sbetoolbox/*.js $(1)/www/luci-static/resources/view/sbetoolbox/
	$(INSTALL_DIR) $(1)/www/luci-static/resources/sbetoolbox
	$(CP) ./htdocs/luci-static/resources/sbetoolbox/* $(1)/www/luci-static/resources/sbetoolbox/
	$(INSTALL_DIR) $(1)/www/cgi-bin
	$(INSTALL_BIN) ./root/www/cgi-bin/sbe-mesh-sync $(1)/www/cgi-bin/sbe-mesh-sync
	$(INSTALL_DIR) $(1)/usr/libexec/rpcd
	$(INSTALL_BIN) ./root/usr/libexec/rpcd/sbe-toolbox $(1)/usr/libexec/rpcd/sbe-toolbox
	$(INSTALL_DIR) $(1)/usr/share/ucode
	$(CP) ./root/usr/share/ucode/*.uc $(1)/usr/share/ucode/
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(CP) ./root/usr/share/luci/menu.d/*.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(CP) ./root/usr/share/rpcd/acl.d/*.json $(1)/usr/share/rpcd/acl.d/
endef

define Build/Compile
endef

$(eval $(call BuildPackage,luci-app-sbe-toolbox))
