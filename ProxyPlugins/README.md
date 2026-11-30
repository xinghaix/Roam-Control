# 代理软件本机隧道插件与使用说明（方案 A）

本目录提供将 **`10.7.0.1/32` 本机开发者通道（IP 反射）** 迁移到第三方 iOS 代理软件的模块、插件与配置片段，供需要与代理软件共存、或在其他支持 `10.7.0.1` 反射的场景下使用。

> [!NOTE]
> **与内置隧道（方案 B）的关系**
> 当前版本的 Roam Control 已内置 `PacketTunnelProvider` 本地 VPN，**不再依赖 LocalDevVPN**。开始模拟定位时会自动拉起内置 VPN（同时会断开其他 Device VPN）。
> 本目录的代理软件插件作为 **方案 A** 沉淀在仓库中，便于后续切换为外部代理通道，或给同样依赖 `10.7.0.1` 反射的工具（如 SideStore、StikDebug 等）直接使用。

---

## 工作原理

iOS 的开发者远程配对服务（`remotepairingd`）不接受来自 `127.0.0.1` 或本机 Wi-Fi/USB 地址的自连接校验。
代理软件替代 LocalDevVPN 的核心要求是 **L3 层数据包反射（Packet Reflection）**：

1. 将目标地址 `10.7.0.1/32` 纳入代理软件的虚拟网卡（TUN / VIF）路由；
2. 收到发往 `10.7.0.1` 的 IPv4 数据包后，将源 IP 与目的 IP 互换并写回本机网络栈；
3. 关闭或避免 IPv6 VIF 干扰该 IPv4 通道。

> [!IMPORTANT]
> 仅在代理规则里添加 `IP-CIDR, 10.7.0.1/32, DIRECT` **无效**！普通直连规则不会交换源/目的 IP，必须使用代理软件原生支持的 `reflect` / `loopback_address` 能力。

---

## 各代理软件支持总览

| 代理软件 | 支持状态 | 最低版本要求 | 本仓库文件 / 配置方式 |
| --- | :---: | --- | --- |
| **Surge** | ✅ 支持 | Surge iOS **5.23.0+** (`CORE_VERSION >= 6010000`) | [`Surge/RoamControl-Tunnel.sgmodule`](Surge/RoamControl-Tunnel.sgmodule) |
| **Loon** | ✅ 支持 | Loon **3.5.3 (Build 1007)+** | [`Loon/RoamControl-Tunnel.lpx`](Loon/RoamControl-Tunnel.lpx) |
| **Shadowrocket（小火箭）** | ✅ 支持 | 包含「包含路由 10.7.0.1/32」开关的新版本 | App 内建开关，无需插件文件（见下方说明） |
| **sing-box** | ✅ 支持 | sing-box **1.11.0 / 1.12.0+** | [`sing-box/roamcontrol-tun-inbound.json`](sing-box/roamcontrol-tun-inbound.json) |
| **Quantumult X（QX）** | ❌ 暂不支持 | — | 无 L3 IP `reflect` 能力（见下方说明） |
| **Stash / Egern** | ⚠️ 暂未官方支持 | — | 公开文档未提供通用 L3 IP `reflect` 语法 |

---

## 各客户端配置指南

### 1. Surge（iOS 5.23.0+）

插件文件：[`Surge/RoamControl-Tunnel.sgmodule`](Surge/RoamControl-Tunnel.sgmodule)

```ini
#!name=Roam Control Local Tunnel
#!desc=将 10.7.0.1/32 的本机开发者服务流量反射回本机，用于替代 LocalDevVPN（需 Surge iOS 5.23.0+）
#!category=Developer
#!requirement=CORE_VERSION>=6010000 && SYSTEM=='iOS'

[General]
ipv6-vif = disabled
tun-included-routes = %INSERT% 10.7.0.1/32

[IP Rewrite]
10.7.0.1 = reflect
```

#### 安装步骤
1. 确认 Surge iOS 版本为 **5.23.0 或更高**（5.22.x 及更早版本不支持 `[IP Rewrite]` 的 `reflect` 动作）。
2. 打开 Surge → **模块（Module）** → **安装新模块**。
3. 方式一（本地导入）：将 `ProxyPlugins/Surge/RoamControl-Tunnel.sgmodule` 传到 iPhone，在 Surge 中导入并开启。
4. 方式二（URL 安装）：推送到 GitHub 后，填入该文件的 Raw 链接安装并开启。
5. 如使用自建非托管配置，也可直接把 `[General]` 与 `[IP Rewrite]` 中的三行合并到现有配置中（注意不要出现重复的区段头）。
6. 确保 Surge 处于 **VIF 接管（默认增强模式）** 状态并重新启动 Surge。

---

### 2. Loon（3.5.3 Build 1007+）

插件文件：[`Loon/RoamControl-Tunnel.lpx`](Loon/RoamControl-Tunnel.lpx)

```ini
#!name=Roam Control Local Tunnel
#!desc=将 10.7.0.1/32 的本机开发者服务流量反射回本机，用于替代 LocalDevVPN（需 Loon 3.5.3 Build 1007+）
#!author=Roam Control
#!tag=Developer
#!loon_version=3.5.3(1007)

[General]
ipv6-vif = off
include-tun = 10.7.0.1/32

[IP Rewrite]
10.7.0.1 = reflect
```

#### 安装步骤
1. 确认 Loon 版本为 **3.5.3 (Build 1007) 或更高**。
2. 打开 Loon → **配置 → 插件（Plugins）** → 点击右上角 **`+`**。
3. 导入本地文件 `ProxyPlugins/Loon/RoamControl-Tunnel.lpx`（或填入该文件的 Raw URL）。
4. 开启该插件并重启 Loon 的 VPN 开关，使路由和 IP Rewrite 生效。

> [!TIP]
> Loon 要求本机回环所需的 `[IP Rewrite]` 在插件中声明，建议直接导入 `.lpx` 插件，不要仅在主配置里写 `include-tun`。

---

### 3. Shadowrocket（小火箭）

Shadowrocket 已内置该功能开关，**不需要导入任何模块或修改规则文件**：

1. 将 Shadowrocket 更新至最新版本。
2. 打开 Shadowrocket → **设置（Settings） → 其它（Other）**。
3. 找到并开启 **「包含路由 10.7.0.1/32」**（Include Routes `10.7.0.1/32`）。
4. 断开并重新连接 Shadowrocket 的 VPN 开关，使新路由生效。

---

### 4. sing-box（1.11.0 / 1.12.0+）

配置片段：[`sing-box/roamcontrol-tun-inbound.json`](sing-box/roamcontrol-tun-inbound.json)

```json
{
  "inbounds": [
    {
      "type": "tun",
      "tag": "tun-in",
      "address": [
        "172.18.0.1/30"
      ],
      "auto_route": true,
      "strict_route": true,
      "loopback_address": [
        "10.7.0.1"
      ]
    }
  ]
}
```

#### 配置步骤
1. 确认客户端（如 SFI / sing-box）内核版本为 **1.11.0+ / 1.12.0+**。
2. 在你现有配置的 `inbounds` 中找到 `"type": "tun"` 节点。
3. 合并添加 `"loopback_address": ["10.7.0.1"]`（确保你原有的 `address` 与 `10.7.0.1` 不冲突，不要直接覆盖原有 `outbounds` 和 `route`）。
4. 保存配置并重启 TUN 连接。

---

### 5. 关于 Quantumult X（QX）、Stash、Egern

* **Quantumult X（QX）**：QX 的 `[rewrite_local]` 仅支持应用层 HTTP/HTTPS 重写，`[dns]` 里的 `dns_reject_domain_behavior = loopback` 仅用于 DNS 拦截返回 `127.0.0.1`，**不具备 L3 层 `10.7.0.1` 源/目 IP 互换反射能力**，因此无法通过插件在 QX 中实现此功能。
* **Stash / Egern**：公开文档目前未提供与 Surge/Loon 等效的原生 IP `reflect` 动作，单靠分流 `DIRECT` 规则无法建立本机开发者通道。

---

## 使用注意事项与排查

1. **优先在 Wi-Fi 下验证**：代理软件反射通道在 Wi-Fi 下最稳定。在纯 4G/5G 蜂窝网络下，iOS 可能不会广播 `_remotepairing._tcp.` mDNS 服务，容易出现发现超时。
2. **避免 IPv6 VIF 干扰**：Surge 需保持 `ipv6-vif = disabled`，Loon 需保持 `ipv6-vif = off`，防止工具优先走到 IPv6 虚拟网卡。
3. **修改后必须重连 VPN**：启用模块/插件或开关「包含路由 10.7.0.1/32」后，务必关闭再重新开启代理软件的 VPN 开关，否则系统路由表不会刷新。
4. **若出现端口连通但配对校验失败**：先重启一次 Wi-Fi 或重启 iPhone 以重置 `remotepairingd` 守护进程，再重新测试。
