# 使用说明

本文档对应仓库中的 `deploy-sing-box-final.sh` 与 `check-sing-box-final.sh`。请在目标 VPS 上运行；它们不是本机客户端安装程序。

## 适用范围与前置条件

部署脚本明确要求：

- Ubuntu 22.04；其他发行版或版本会被脚本拒绝。
- IPv4 公网地址。脚本先尝试从 `https://api.ipify.org` 获取公网 IPv4；获取失败时会提示手动输入，并验证输入为全局 IPv4 地址。
- 以 root 身份运行，具备安装 APT 软件包、写入系统目录、调整 sysctl、配置 nftables 与 systemd 服务的权限。
- TCP 443、UDP 443，以及 UDP 50000–51000 端口范围没有冲突。脚本在部署前检查这些本地监听端口。
- 目标机可以访问软件源和脚本使用的外部地址。

脚本还要求 `/etc/sing-box/config.json` 不存在、sing-box 服务当前未运行，并且 nftables 中不存在 `inet singbox_hy2hop` 表；发现这些现有对象时会停止以避免覆盖。

## 部署步骤

1. 先审阅 `deploy-sing-box-final.sh`，确认目标系统与操作内容符合预期。部署会改变系统状态，不要在不清楚影响的主机上直接执行。
2. 在 VPS 上取得仓库并进入目录：

   ```bash
   git clone https://github.com/amaury-repo/sing-box-ubuntu-deploy.git
   cd sing-box-ubuntu-deploy
   ```

3. 以 root 身份执行：

   ```bash
   sudo bash deploy-sing-box-final.sh
   ```

   如果已切换到 root shell，也可以运行 `bash deploy-sing-box-final.sh`。
4. 脚本输出客户端配置文件路径 `/root/mihomo-proxies.yaml`。该文件含 VLESS UUID、Hysteria2 密码和混淆密码等连接凭据；仅在可信环境中查看和传输，不要提交到 Git 仓库或公开粘贴。
5. 按实际网络环境检查 VPS 主机防火墙与云平台安全组。脚本会在 UFW 已启用时给出提醒，但不会更改 UFW 或云安全组规则。

## 部署脚本实际执行的主要操作

- 使用 APT 安装基础依赖，并添加 sing-box 官方软件源后安装 sing-box。
- 生成 VLESS Reality 和 Hysteria2 配置及随机认证信息；为 Hysteria2 生成自签名证书。
- 在 `/etc/sing-box/` 下写入服务配置、证书和 UDP 跳跃 nftables 规则文件，并创建 `sing-box-hop` systemd 单元。
- 尝试创建并启用 2G `/swapfile`；若文件已存在则不覆盖，并提示检查现有 Swap。必要时把挂载条目追加到 `/etc/fstab`。
- 写入 `/etc/sysctl.d/99-sing-box.conf` 并应用其中的内核参数；如果内核不支持 BBR，会跳过 BBR 设置并告警。
- 启用并启动 `sing-box` 和 `sing-box-hop` 服务。
- 生成 Mihomo 节点配置到 `/root/mihomo-proxies.yaml`，文件权限设为 `0600`。

具体行为以脚本当前代码为准；如脚本后续变化，请同步检查本说明。

## 运行部署后巡检

部署脚本末尾会输出部署阶段检查信息；独立的巡检脚本可在部署后或系统重启后再次运行：

```bash
sudo bash check-sing-box-final.sh
```

巡检需要目标机上已有部署配置和相应命令、服务，并检查：

- `/etc/sing-box/config.json` 是否存在、能否通过 `sing-box check`，以及若干预期配置项；
- `sing-box`、`sing-box-hop` 服务是否运行并启用；
- TCP 与 UDP 443 监听；
- `inet singbox_hy2hop` 表及 UDP 50000–51000 转发至 443 的规则；
- BBR、FQ、swappiness、接收和发送缓冲区参数；
- 总 Swap 容量与 `/swapfile` 是否启用；
- 配置中证书和私钥是否存在、是否匹配、证书是否至少还有 30 天有效期、私钥文件权限；
- UFW 是否存在及其状态。UFW 启用时仅提醒检查规则，不代表脚本验证了云安全组或端到端连通性。

巡检脚本汇总通过、警告和失败数量：有失败项时以非零状态退出；无失败项时以零状态退出（存在警告会单独报告）。这只是脚本所列检查项的结果，不是客户端连通性测试或安全审计。

## 故障排查提示

- 若提示端口占用，先查明占用进程与服务用途，再决定是否调整；不要盲目停止现有服务。
- 若 BBR 不可用，脚本可能因内核不支持而跳过；巡检对非 BBR 状态会报告失败。
- 若巡检提示防火墙警告，分别检查主机防火墙与云平台安全组的规则。脚本不会替你更改这些规则。
- 如果部署中途失败，先查看终端的具体错误以及对应服务状态；脚本并未提供自动回滚功能。

## 凭据与公开仓库

仓库中的脚本会在目标服务器本地生成随机密钥和密码，源码本身不需要包含这些运行时凭据。部署后的 `/root/mihomo-proxies.yaml` 是敏感客户端配置，不要上传到公开仓库、工单或聊天记录。提交更改前确认没有加入真实密钥、密码、令牌、私钥或个人服务器信息。
