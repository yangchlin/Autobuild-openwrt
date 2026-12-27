# openwrt-headscale

用于 [Headscale](https://github.com/juanfont/headscale) 的 OpenWrt 软件包。Headscale 是 Tailscale 控制服务器的开源、自托管实现。

> **配套 Web 界面：** 如需完整的 LuCI 网页管理功能（概览、设置、节点、用户、预授权密钥、ACL 策略、实时日志、客户端接入向导与闪存保护状态），请同时安装 [`luci-app-headscale`](https://github.com/permails/luci-app-headscale)。

---

## 功能特性

- **原生 OpenWrt 生命周期**：由 OpenWrt `procd` 管理（`START=90`、`STOP=10`），并使用标准 UCI 配置（`/etc/config/headscale`）。
- **动态运行时配置**：生成 `/var/etc/headscale/config.yaml`，并将守护进程日志写入 `/var/log/headscale/headscale.log`（两者均位于 `tmpfs` 内存中）；同时提供 `/etc/headscale/config.yaml` 符号链接，确保 `headscale` CLI 可无缝使用。
- **智能存储介质自动检测与闪存保护**：自动探测数据库 `database.sqlite_path` 所在的硬件存储，并在**激进 RAM 模式**（适用于原始闪存 / SD 卡）与**直接读写磁盘模式**（适用于 eMMC / USB / SSD / HDD）之间切换。
- **Sysupgrade 升级保留数据**：通过 `conffiles` 保留 `/etc/config/headscale`、ACL 策略、SQLite 数据库与私钥（`noise_private.key`、`derp_server_private.key`）。

---

## 智能存储检测与闪存保护（`storage_mode`）

Headscale 会持续更新其 SQLite 数据库（`last_seen` 节点心跳、临时节点超时、WAL 帧）。对于没有硬件磨损均衡的路由器，频繁的同步写入会加速闪存老化。

`/usr/share/headscale/headscale.sh` 会自动解析 `headscale.database.sqlite_path` 背后真实的物理存储设备（通过 `/proc/mounts` 与 `/sys/block` 追踪 OpenWrt `overlayfs` 的 `upperdir` 挂载及 `/dev/loop*` 后备文件），并在 `storage_mode` 为 `auto`（默认）时应用相应策略：

| 检测到的存储介质 | 检测依据 | 默认（`auto`）行为 |
| :--- | :--- | :--- |
| **板载原始闪存** | `ubifs`、`jffs2`、`/dev/ubi*`、`/dev/mtdblock*`、sysfs 中的 `/mtd/` 或 `/ubi/` | **激进 RAM 模式** |
| **TF / SD 卡** | `/dev/mmcblk*` 且 `device/type == SD` | **激进 RAM 模式** |
| **内存盘（RAM Disk）** | `tmpfs`、`ramfs` | **激进 RAM 模式** |
| **板载 eMMC** | `/dev/mmcblk*` 且 `device/type == MMC` | **直接读写磁盘模式** |
| **USB 存储** | `/dev/sd*`，其 sysfs 路径包含 `/usb` | **直接读写磁盘模式** |
| **机械硬盘 / SSD / NVMe / 虚拟机磁盘** | `nvme*`、非 USB 的 `sd*`、`vd*`、`hd*`、`xvd*` | **直接读写磁盘模式** |

### 激进 RAM 模式的工作原理

1. **日常零闪存写入**：启动时，将持久化数据库（`sqlite_path`，默认 `/etc/headscale/db.sqlite`）暂存到 `/tmp/headscale/db.sqlite`（`tmpfs`），Headscale 全程只读写内存中的数据库。
2. **原子持久化与 `.bak` 快照**：
   - 正常停止、重启服务或系统重启时（`service_stopped()` 会等待 `procd_kill` 完成 Headscale 关闭并对 SQLite WAL 执行检查点），对 `/tmp/headscale/db.sqlite` 做哈希/内容比较（`cmp -s`），写入 `${sqlite_path}.tmp` 并同步落盘，轮转覆盖 `${sqlite_path}.bak`，最后原子移动到 `sqlite_path`。数据库未变化时不产生任何闪存写入。
   - 通过 `/etc/init.d/headscale sync_db` 手动或由管理界面触发的快照：若已安装 `sqlite3`，使用 `sqlite3 .backup`；否则执行一次快速、干净的 WAL 检查点静默流程。
   - 搭配 [`luci-app-headscale`](https://github.com/permails/luci-app-headscale) 时，管理操作（创建/删除用户、预授权密钥，或修改/删除节点）会自动触发 `sync_db`，确保结构性变更在突然断电后仍能保留。

---

## 配套 LuCI 软件包

[`luci-app-headscale`](https://github.com/permails/luci-app-headscale)（`+headscale`）直接构建在本软件包之上：
- 调用 `/usr/share/headscale/headscale.sh probe`，在**概览**和**设置 → 数据库与存储**中实时显示检测到的存储介质、当前模式与同步状态。
- 调用 `/etc/init.d/headscale sync_db`，实现一键手动同步及变更后的自动持久化。

---

## 支持的架构

- **支持**：`x86_64`、`aarch64_generic`、`aarch64_cortex-a53`（已在 Releases 中预构建 OpenWrt 24.10 `.ipk` 与 OpenWrt 25.12+ `.apk`）。
- **不支持（`mips` / `mipsel`，例如 `mipsel_24kc` / MT7621）**：上游 Headscale `0.29.x` 依赖 `modernc.org/libc`（纯 Go 的 SQLite 实现），其**不支持 32 位 `linux/mipsle`**。基于 `mips` / `mipsel` 的设备无法编译或运行本软件包。

---

## 构建

1. 将本软件包以及 [`luci-app-headscale`](https://github.com/permails/luci-app-headscale)（可选 Web 界面）加入你的 OpenWrt buildroot：
   ```bash
   cd /path/to/openwrt
   git clone https://github.com/permails/openwrt-headscale.git package/headscale
   git clone https://github.com/permails/luci-app-headscale.git package/luci-app-headscale
   ```

2. 更新软件源并安装依赖：
   ```bash
   ./scripts/feeds update -a
   ./scripts/feeds install -a
   ```

3. 在 `menuconfig` 中选择软件包：
   - `Network -> VPN -> headscale`（`<*>`）
   - `LuCI -> 3. Applications -> luci-app-headscale`（`<*>`，如使用 Web 界面）

4. 编译：
   ```bash
   make package/headscale/compile V=s
   ```

---

## 自动初始化（非交互）

本分支为 `/usr/sbin/headscale-setup` 增加了一个小型自动封装：

- `/etc/config/headscale` 的 `setup` 段：填写 `domain`、`aliyun_access_key_id` 和 `aliyun_access_key_secret`；`https_port`（默认 `8443`）、`acme_email` 与 `tailnet_domain` 为可选项。安装 `luci-app-headscale` 后，可在**设置 → 初始设置**中填写这些字段。
- `/etc/init.d/headscale-setup`：开机服务（`START=99`），在 `/etc/config/headscale` 发生变化时也会重新加载。只要 `setup` 段已填写，它就会自动运行初始化；成功后会将初始化值的哈希写入 `/etc/headscale-setup.done`。修改域名或凭据后再次保存，会触发重新运行。
- `/usr/sbin/headscale-auto-setup`：非交互式封装脚本，输出日志写入 `/var/log/headscale-setup.log`。

在 LuCI 中填写字段后，点击**保存并应用**。也可以手动执行以下命令触发：

```sh
/etc/init.d/headscale-setup start
```

保持这三个必填项为空即可跳过自动初始化；仍可像以前一样手动运行 `/usr/sbin/headscale-setup`。

---

## 配置与 CLI 使用

配置文件位于 `/etc/config/headscale`。关键数据库选项如下：

```uci
config headscale 'database'
	option type 'sqlite'
	option storage_mode 'auto'
	option sqlite_path '/etc/headscale/db.sqlite'
```

- `storage_mode`：`'auto'`（自动检测硬件）、`'ram'`（强制使用激进 RAM 模式）或 `'direct'`（强制使用直接读写磁盘模式）。
- `sqlite_path`：持久化 SQLite 文件路径（例如 `/etc/headscale/db.sqlite`，或外部挂载点如 `/mnt/sda1/headscale/db.sqlite`）。

启用并启动服务：
```bash
uci set headscale.server.enabled='1'
uci commit headscale
/etc/init.d/headscale enable
/etc/init.d/headscale start
```

存储辅助脚本与 Headscale CLI 命令：
```bash
# 查看检测到的存储介质与同步状态（JSON）
/usr/share/headscale/headscale.sh probe

# 强制将内存数据库同步到持久化存储
/etc/init.d/headscale sync_db

# 标准 Headscale CLI 操作
headscale users create myuser
headscale preauthkeys create -u myuser --reusable --expiration 24h
headscale nodes list
```

---

## 防火墙

将 Headscale 暴露到 WAN/外部网络时，请确保在 `/etc/config/firewall` 中放行 HTTP 监听端口（默认 TCP `8080`；通过 `luci-app-headscale` 配置时为 `8188`）以及内置 DERP 的 STUN 端口（默认 UDP `3478`）。

---

## 维护者与许可证

- **维护者**：permails <logo@permails.com>
- **配套 Web 界面**：[`luci-app-headscale`](https://github.com/permails/luci-app-headscale)
- **许可证**：BSD 3-Clause License
