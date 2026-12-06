# LisaHost VPS 专用 sing-box 部署与巡检脚本

本仓库中的部署与巡检脚本是为 LisaHost VPS 使用场景编写的个人适配脚本，不是通用的一键安装程序。代码明确限定 Ubuntu 22.04 和 IPv4，并使用固定端口、网络参数和服务设置；其他主机或系统未经验证，请勿视为受支持。

## 内容

- [`deploy-sing-box-final.sh`](./deploy-sing-box-final.sh)：在满足前置条件的 Ubuntu 22.04 IPv4 VPS 上安装 sing-box，设置 VLESS Reality 与 Hysteria2、UDP 端口跳跃、2G Swap、若干 sysctl 参数及 systemd 服务，并生成 Mihomo 节点配置。
- [`check-sing-box-final.sh`](./check-sing-box-final.sh)：检查部署配置、服务、监听端口、nftables 规则、网络参数、Swap、证书及 UFW 状态。
- [`docs/USAGE.md`](./docs/USAGE.md)：前置条件、操作步骤、检查范围与安全注意事项。

## LisaHost

如需了解或购买 LisaHost 服务，可使用此推广链接：<https://lisahost.com/aff.php?aff=17652>。这是用户提供的推广链接；使用该链接可能产生推广归因。

## 快速开始

在目标 VPS 上先检查并下载部署脚本，然后以 root 身份执行（若普通用户有 sudo 权限，可用 `sudo -i` 切换到 root）：

```bash
curl -fL --proto '=https' --tlsv1.2 -o deploy-sing-box-final.sh https://raw.githubusercontent.com/amaury-repo/sing-box-lisahost-scripts/main/deploy-sing-box-final.sh && chmod 700 deploy-sing-box-final.sh && bash ./deploy-sing-box-final.sh
```

该命令会立即执行下载后的脚本。运行前请先在 GitHub 阅读脚本，确认代码与 VPS 状态符合预期；不要对未经审阅的远程脚本直接执行 `curl | bash`。

脚本完成后，服务器上的 `/root/mihomo-proxies.yaml` 含连接凭据，只应在可信环境中读取和传输。部署后巡检脚本的手动运行方式：

```bash
curl -fL --proto '=https' --tlsv1.2 -o check-sing-box-final.sh https://raw.githubusercontent.com/amaury-repo/sing-box-lisahost-scripts/main/check-sing-box-final.sh && chmod 700 check-sing-box-final.sh && bash ./check-sing-box-final.sh
```

更详细说明见 [`docs/USAGE.md`](./docs/USAGE.md)。

## 重要限制与系统影响

部署脚本要求 Ubuntu 22.04、root 权限、IPv4，并要求 TCP/UDP 443 及 UDP 50000–51000 端口可用。它会安装软件包并添加 sing-box 软件源，写入 `/etc/sing-box/`、systemd 和 sysctl 配置，配置 nftables，并可能创建 `/swapfile` 和修改 `/etc/fstab`。检测到已有配置、运行中的 sing-box 或同名 nftables 表时会停止；脚本没有自动回滚功能。

脚本不会修改 UFW 或云厂商安全组。部署输出并不代表客户端连通性已验证。该项目只记录此 LisaHost 适配的当前实现，不承诺其他供应商或 VPS 配置兼容。

> 请勿把生成的 `/root/mihomo-proxies.yaml`、真实密码、私钥、令牌或个人服务器信息提交到仓库。
