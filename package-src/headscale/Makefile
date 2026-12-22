#
# Copyright (C) 2026 OpenWrt.org
#
# This is free software, licensed under the BSD 3-Clause License.
#

include $(TOPDIR)/rules.mk

PKG_NAME:=headscale
PKG_VERSION:=0.29.8
PKG_RELEASE:=1

PKG_SOURCE:=v$(PKG_VERSION).zip
PKG_SOURCE_URL:=https://proxy.golang.org/github.com/juanfont/headscale/@v
PKG_HASH:=51bcf5a73309190a115e3817567a0cf6eda9728703cddcd43489517e9d7c8800

# 上游以 Go module zip 发布，解压后需要去掉 github.com/juanfont 前缀
PKG_UNPACK=unzip -q -d $(PKG_BUILD_DIR) $(DL_DIR)/$(PKG_SOURCE) && cp -a $(PKG_BUILD_DIR)/github.com/juanfont/headscale@v$(PKG_VERSION)/. $(PKG_BUILD_DIR)/ && rm -rf $(PKG_BUILD_DIR)/github.com

PKG_LICENSE:=BSD-3-Clause
PKG_LICENSE_FILES:=LICENSE
PKG_MAINTAINER:=permails <logo@permails.com>

PKG_BUILD_DEPENDS:=golang1.27/host
PKG_BUILD_PARALLEL:=1

GO_PKG:=github.com/juanfont/headscale
GO_PKG_BUILD_PKG:=github.com/juanfont/headscale/cmd/headscale

include $(INCLUDE_DIR)/package.mk
include $(TOPDIR)/feeds/packages/lang/golang/golang-package.mk

define Package/headscale
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=VPN
  TITLE:=Open source, self-hosted implementation of the Tailscale control server
  URL:=https://github.com/juanfont/headscale
  DEPENDS:=$(GO_ARCH_DEPENDS) +ca-bundle
endef

define Package/headscale/description
  Headscale is an open-source, self-hosted implementation of the Tailscale
  control server. It allows you to run your own Tailscale-compatible coordination server.
endef

define Package/headscale/conffiles
/etc/config/headscale
/etc/headscale-setup.done
/etc/headscale/acl.hujson
/etc/headscale/db.sqlite
/etc/headscale/noise_private.key
/etc/headscale/derp_server_private.key
endef

define Package/headscale/install
	$(call GoPackage/Package/Install/Bin,$(PKG_INSTALL_DIR))

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_INSTALL_DIR)/usr/bin/headscale $(1)/usr/bin/

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/headscale.init $(1)/etc/init.d/headscale
	$(INSTALL_BIN) ./files/headscale-setup.init $(1)/etc/init.d/headscale-setup

	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/headscale.config $(1)/etc/config/headscale

	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/headscale-setup.uci-defaults $(1)/etc/uci-defaults/80_headscale-setup

	$(INSTALL_DIR) $(1)/usr/share/headscale
	$(INSTALL_BIN) ./files/headscale.sh $(1)/usr/share/headscale/headscale.sh

	$(INSTALL_DIR) $(1)/etc/hotplug.d/acme
	$(INSTALL_BIN) ./files/acme-headscale $(1)/etc/hotplug.d/acme/50-headscale

	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/headscale-setup.sh $(1)/usr/sbin/headscale-setup
	$(INSTALL_BIN) ./files/headscale-auto-setup.sh $(1)/usr/sbin/headscale-auto-setup

	$(INSTALL_DIR) $(1)/etc/headscale
endef

$(eval $(call GoPackage,headscale))
$(eval $(call BuildPackage,headscale))
