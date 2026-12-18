include $(TOPDIR)/rules.mk

PKG_NAME:=mihomo
PKG_VERSION:=20260810
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/mihomo
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Mihomo (Clash Meta) core binary for Nikki
  DEPENDS:=@(aarch64)
endef

define Package/mihomo/description
  Prebundled mihomo (Clash Meta) arm64 static core used by Nikki
  (openclash-mihomo-arm64-20260810). Installed to /usr/bin/mihomo.
endef

define Build/Prepare
endef

define Build/Compile
endef

define Package/mihomo/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/mihomo $(1)/usr/bin/mihomo
endef

$(eval $(call BuildPackage,mihomo))
