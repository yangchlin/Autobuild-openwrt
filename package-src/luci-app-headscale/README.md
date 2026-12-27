# luci-app-headscale

用于 [Headscale](https://github.com/juanfont/headscale) 控制服务器的 OpenWrt LuCI 管理应用，由配套的 [`openwrt-headscale`](https://github.com/permails/openwrt-headscale) 守护进程软件包提供后端支持。

> **必需的后端软件包：** 本 LuCI 应用负责管理 [`openwrt-headscale`](https://github.com/permails/openwrt-headscale)（`+headscale`）的 UCI 配置、`ubus` RPC 操作及 Web 界面。后端软件包提供 `headscale` 可执行文件、`procd` 生命周期管理、`config.yaml` 生成器，以及硬件存储介质检测与内存运行闪存保护机制。

---

## 概述与架构

面向 OpenWrt 24.10 / 25.x+ 设计（同时兼容 `apk` 与 `opkg`），采用 LuCI 客户端 JavaScript 视图；静态 CSS 通过 `menu.d` 预载入 `<head>`，避免页面出现无样式闪烁（FOUC）；后端使用原生 `ucode` RPCD 服务。

```
+-----------------------------------------------------------------------+
|                     客户端浏览器（LuCI JS + CSS）                     |
|          页面：概览、设置、节点、用户、预授权密钥、ACL、日志          |
+----------------------------------+------------------------------------+
                                  | ubus JSON-RPC
                                  v
+-----------------------------------------------------------------------+
|            OpenWrt RPCD（通过 ucode 提供 luci.headscale）             |
|         （/usr/share/rpcd/ucode/headscale.uc 与 acl.d JSON）          |
+--------------------+-------------------------------+------------------+
                     |                               |
                     v                               v
+---------------------------------------+   +---------------------------+
|           openwrt-headscale           |   |       OpenWrt Procd       |
| /etc/init.d/headscale 与 headscale.sh |   | 与 Firewall4（nftables）  |
|    （存储探测、RAM/直写同步、CLI）    |   | （/etc/config/firewall）  |
+---------------------------------------+   +---------------------------+
                     |
        +------------+------------+
        v                         v
+-------------------+   +-------------------------------+
|   持久化密钥库    |   |         SQLite 数据库         |
|  /etc/headscale/  |   |  内存（/tmp）<-> 持久化磁盘   |
|     vault.db      |   | （由 openwrt-headscale 管理） |
+-------------------+   +-------------------------------+
```

---

## 核心功能

### 1. 原生 `ucode` RPCD 后端与直接 RPC 操作
- **`ucode` 服务对象（`luci.headscale`）**：使用 `/usr/share/rpcd/ucode/headscale.uc`（`rpcd-mod-ucode`）替代旧版 Shell RPCD 脚本，严格执行 `acl.d` 的只读/写入权限隔离，并以带超时的非阻塞方式执行。
- **集群操作即时生效**：节点、用户、预授权密钥和 ACL 的修改通过 `ubus` RPC 立即作用于运行中的 Headscale 守护进程；**设置**页则沿用 OpenWrt 标准 UCI 的「保存并应用」流程。

### 2. 闪存保护与智能存储集成（`openwrt-headscale`）
- 与 [`openwrt-headscale`](https://github.com/permails/openwrt-headscale) 的 `/usr/share/headscale/headscale.sh probe` 和 `/etc/init.d/headscale sync_db` 集成；搭配较旧版本的守护进程时也能优雅降级。
- **自动识别硬件存储介质**：在**概览 → 数据库存储**与**设置 → 数据库与存储**中显示检测到的底层存储介质：
  - **板载闪存（`UBIFS` / `JFFS2` / `MTD`）及 SD/TF 卡**：由 `openwrt-headscale` 自动以**激进 RAM 模式**运行（数据库位于 `tmpfs` 的 `/tmp/headscale/db.sqlite`），避免心跳写入磨损闪存，同时保留 `.tmp` + `.bak` 原子快照。
  - **板载 eMMC、USB 存储及机械硬盘 / SSD / NVMe**：自动以**直接读写磁盘模式**运行。
- **一键同步与自动持久化**：界面提供手动**立即同步数据库到闪存**控件，支持自定义 `sqlite_path`（例如 `/mnt/sda1/headscale/db.sqlite`）、覆盖 `storage_mode`（`自动检测（推荐）` / `激进 RAM 模式（保护闪存 / SD 卡）` / `直接读写磁盘（eMMC / U 盘 / 硬盘）`），并在创建或修改用户、密钥、节点后自动持久化。

### 3. 统一珍珠白设计体系与零 FOUC 加载
- 静态样式表 [`headscale.css`](htdocs/luci-static/resources/headscale.css) 通过 `menu.d` 的 `"css"` 条目直接注入 `<head>`，内置响应式断点、亮/暗色 CSS 变量、内联语义状态提示条以及完整的 `zh_Hans` 简体中文本地化。
- 概览页「服务详情与接入端点」的**当前值**采用醒目的语义配色：**绿色**表示正常、已启用或可用，**红色**表示服务未运行、功能已禁用、不可用或未检测到。普通数值使用加粗彩色文字并配淡色底纹和描边；LAN/WAN 接入 URL 则使用红/绿实底白字徽标，更加醒目。
- 概览页的服务“运行中”、节点在线数量及 WAN 防火墙“已开放”等正常状态使用明确的绿色标识，不再依赖主题的成功色变量；节点在线数量以中文显示（如「在线：1」「在线：1 / 1 台设备」）。
- 顶部页面选项卡「概览 / 设置 / 节点管理…」及设置页内选项卡不再覆盖 LuCI 主题的原生样式，配色、圆角、悬停和选中态跟随当前主题，与同主题下的其他应用保持一致（例如 Carbon 的胶囊选项卡及强调色选中态）。
- 路由批准、重命名、预授权密钥等弹窗的对话框外壳、标题与底部按钮不再覆盖 LuCI 主题样式，恢复主题原生的不透明卡片、遮罩、圆角与阴影；弹窗内部的路由列表、提示框使用 Carbon 的 `--cb-*` 设计变量并兼容其他主题的旧变量，避免透明叠加和文字看不清。
- 设置页及其他表单页的输入框、密码框、下拉框、动态列表不再覆盖 LuCI 主题的表单样式，恢复主题原生的字段底色、边框、圆角、焦点高亮与下拉箭头（Carbon 下为白底、明显描边及强调色焦点环）。
- 其余自定义组件（面板、汇总卡片、状态标签、提示条、表单卡片、日志/ACL 文本域等）的配色统一优先读取 Carbon 的 `--cb-*` 变量，并保留旧主题变量作为回退，确保亮/暗主题下都有正确的背景、边框和文字对比度。
- 简体中文完整性：界面代码中全部 461 条可翻译文本均在 `zh_Hans` 词典中解析为非空中文译文；修正了带尾随空格的 `msgid` 导致 LuCI 规范化哈希匹配失败的问题，并为新增的删除预授权密钥、完整密钥不可用等提示补齐中文词条。路由器热修复包同时携带编译后的 `headscale.zh-cn.lmo`，无需重刷固件即可立即显示中文。

### 4. 完整的 Headscale 控制面管理
- **概览**：服务控制（启动 / 停止 / 重启）、集群指标、LAN/WAN 接入地址、WAN 防火墙（`fw4` / `fw3`）实时规则探测与一键开关、存储同步状态，以及「当前值」红/绿状态高亮。
- **设置**：分页式 UCI 配置，涵盖初始设置（用于自动运行 `headscale-setup` 的 Headscale 域名、HTTPS 端口、ACME 邮箱、MagicDNS 基础域名和阿里云 DNS AccessKey）、常规、IP 分配（`v4`/`v6`）、MagicDNS、内置与公共 DERP 中继、TLS 证书（自动检测 `uhttpd`/`nginx`）以及数据库与存储。
- **节点、用户与预授权密钥**：实时节点遥测、行内重命名、子网路由/出口节点批准、过期时间设置与删除、用户命名空间增删改查，以及独立的 `/etc/headscale/vault.db`（权限 `0600`），完整保留明文预授权令牌与接入命令。
- **ACL 策略、日志与接入向导**：HuJSON 可视化策略编辑器与原始文本语法校验（`headscale policy check`）、守护进程日志查看器（`/var/log/headscale/headscale.log`，不可用时回退到 `logread`），以及多平台客户端接入说明。

---

## 目录结构

```
luci-app-headscale/
├── Makefile                                       # OpenWrt LuCI 软件包构建规则
├── htdocs/luci-static/resources/
│   ├── headscale.css                              # 共享作用域样式表（预载入 <head>）
│   ├── headscale_ui.js                            # 共享 UI 辅助函数、DOM 格式化工具与 CSS 回退
│   └── view/headscale/                            # LuCI JavaScript 视图
│       ├── overview.js                            # 遥测、服务控制、防火墙与存储状态
│       ├── settings.js                            # UCI 设置与数据库/存储配置页
│       ├── nodes.js                               # 节点管理与路由批准
│       ├── users.js                               # 用户命名空间增删改查
│       ├── preauthkeys.js                         # 预授权密钥创建与明文密钥库
│       ├── acls.js                                # 可视化与原始 HuJSON ACL 编辑器
│       ├── log.js                                 # 守护进程实时日志查看器
│       └── guide.js                               # 客户端接入向导
├── po/
│   ├── templates/headscale.pot                    # 翻译模板
│   └── zh_Hans/headscale.po                       # 简体中文翻译
└── root/
    ├── etc/uci-defaults/80_luci-app-headscale     # 升级/安装时的 UCI 选项迁移
    └── usr/share/
        ├── luci/menu.d/luci-app-headscale.json    # LuCI 路由与静态 CSS 声明
        └── rpcd/
            ├── acl.d/luci-app-headscale.json      # 分离的 ubus 读写权限与文件访问控制
            └── ucode/headscale.uc                 # ucode RPCD 后端（`luci.headscale`）
```

---

## 依赖与系统要求

- **目标系统**：OpenWrt 24.10 / 25.x / SNAPSHOT（同时兼容 `apk` 和 `opkg`）。
- **架构说明**：虽然 `luci-app-headscale` 本身是 `all` 架构，但其必需的 `headscale` 后端（[`openwrt-headscale`](https://github.com/permails/openwrt-headscale)）受上游 `modernc.org/libc` 的 SQLite 实现限制，**不支持 32 位 `mips` / `mipsel`（`mipsel_24kc`，例如 MT7621）**。请使用 `x86_64` 或 `aarch64` 目标平台。
- **软件包依赖（`LUCI_DEPENDS`）**：
  - `headscale`（来自配套仓库 [`openwrt-headscale`](https://github.com/permails/openwrt-headscale)）
  - `luci-base`
  - `rpcd-mod-ucode`

---

## 构建与安装

### 从 OpenWrt SDK / Buildroot 构建

1. 将两个仓库克隆到 OpenWrt 源码树中：
   ```bash
   cd /path/to/openwrt
   git clone https://github.com/permails/openwrt-headscale.git package/headscale
   git clone https://github.com/permails/luci-app-headscale.git package/luci-app-headscale
   ```

2. 更新软件源，并在 `menuconfig` 中选中这两个软件包：
   ```bash
   ./scripts/feeds update -a
   ./scripts/feeds install -a
   make menuconfig
   ```
   选择：
   - `Network -> VPN -> headscale`（`<*>`）
   - `LuCI -> 3. Applications -> luci-app-headscale`（`<*>`）

3. 编译：
   ```bash
   make package/headscale/compile V=s
   make package/luci-app-headscale/compile V=s
   ```

### 在目标设备上手动安装

请先在 OpenWrt 上通过 `apk` 或 `opkg` 安装 `headscale`（也可以与 LuCI 应用一起安装）：

```bash
# OpenWrt 25.x+（apk）
apk add --allow-untrusted headscale-*.apk luci-app-headscale-*.apk

# OpenWrt 24.10 及更早版本（opkg）
opkg install headscale_*.ipk luci-app-headscale_*.ipk

/etc/init.d/rpcd restart
rm -rf /tmp/luci-indexcache.* /tmp/luci-modulecache/*
```

---

## 安全与持久化

- **密钥库隔离**：`/etc/headscale/vault.db` 以 `0600` 权限创建，仅 `root` 可读。
- **预授权密钥复制与删除**：Headscale 0.29.9 的密钥列表只返回 `hskey-auth-<前缀>-***` 掩码，完整密钥仅在创建时显示一次。应用会把完整密钥保存在本地密钥库，并按前缀恢复完整值供「复制密钥」「复制入网命令」使用；若旧密钥的完整值未保存在本地，界面会提示完整密钥不可用，而不会复制无效的掩码值。旧密钥无法恢复时请重新创建。预授权密钥（包括已失效的密钥）可在列表中确认后永久删除。
- **RPC 保护**：所有 `luci.headscale` 方法均受 `/usr/share/rpcd/acl.d/luci-app-headscale.json` 保护。
- **闪存寿命**：搭配 [`openwrt-headscale`](https://github.com/permails/openwrt-headscale) 运行时，使用板载闪存或 SD/TF 卡的设备默认以内存模式运行（`/tmp/headscale/db.sqlite`），并通过原子快照持久化，避免持续写入闪存。

---

## 作者、配套仓库与许可证

- **作者与维护者**：permails <logo@permails.com>
- **配套守护进程软件包**：[`openwrt-headscale`](https://github.com/permails/openwrt-headscale)
- **项目仓库**：[https://github.com/permails/luci-app-headscale](https://github.com/permails/luci-app-headscale)
- **许可证**：Apache License 2.0（`Apache-2.0`）
