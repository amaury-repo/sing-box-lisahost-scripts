# LisaHost VPS 专用 sing-box 部署与巡检脚本

本仓库中的部署与巡检脚本是为 LisaHost VPS 使用场景编写的个人适配脚本，不是通用的一键安装程序。代码明确限定 Ubuntu 22.04 和 IPv4，并使用固定端口、网络参数和服务设置；其他主机或系统未经验证，请勿视为受支持。

优惠码: TS-CBP205DQJE

## 内容

- [`deploy-sing-box-final.sh`](./deploy-sing-box-final.sh)：在满足前置条件的 Ubuntu 22.04 IPv4 VPS 上安装 sing-box，设置 VLESS Reality 与 Hysteria2、UDP 端口跳跃、2G Swap、若干 sysctl 参数及 systemd 服务，并生成 Mihomo 节点配置。
- [`check-sing-box-final.sh`](./check-sing-box-final.sh)：检查部署配置、服务、监听端口、nftables 规则、网络参数、Swap、证书及 UFW 状态。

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

## 适用范围与部署前检查

部署脚本要求 Ubuntu 22.04、root 权限、IPv4，并要求 TCP/UDP 443 及 UDP 50000–51000 端口可用。脚本在部署前检查本地监听端口，并在 `/etc/sing-box/config.json` 已存在、sing-box 已运行或 nftables 已存在 `inet singbox_hy2hop` 表时停止，以避免覆盖相关对象。还需要能访问软件源和脚本依赖的外部服务。LisaHost 的套餐、镜像或网络配置可能不同；请先核对 VPS 实际条件。本仓库不承诺其他供应商或未验证 VPS 配置兼容。

## 部署脚本的实际操作

脚本会安装依赖并添加 sing-box 官方 APT 软件源，安装 sing-box；生成 VLESS Reality 与 Hysteria2 配置及随机认证信息，并生成 Hysteria2 自签名证书；写入 `/etc/sing-box/`、systemd 和 sysctl 配置，配置 nftables UDP 端口跳跃及相关服务；尝试设置 2G Swap，在 `/swapfile` 不存在时创建并可能写入 `/etc/fstab`；启用并启动 `sing-box` 与 `sing-box-hop`；最后生成 Mihomo 节点配置到 `/root/mihomo-proxies.yaml`，权限为 `0600`。如果内核不支持 BBR，脚本会跳过 BBR 设置并告警。具体行为以脚本代码为准。

这些操作会改变服务器状态，脚本没有自动回滚功能。若执行中断，应先查看错误输出与主机状态，不要盲目重复执行或删除现有规则。

## 部署后巡检

可在部署完成或系统重启后，以 root 身份运行快速开始中的巡检命令。`check-sing-box-final.sh` 检查 `/etc/sing-box/config.json` 及若干预期值、sing-box 和 `sing-box-hop` 服务状态、TCP/UDP 443 监听、nftables 跳跃表与规则、BBR/FQ 和缓冲区参数、Swap、Hysteria2 证书有效期和证书/私钥匹配，以及 UFW 状态。

存在失败项时脚本以非零状态退出；无失败项时以零状态退出（可能仍有警告）。巡检只覆盖脚本所列项目，不执行客户端端到端连通性测试，不检查云厂商安全组。脚本不会修改 UFW 或云安全组；请按实际网络要求自行核对防火墙规则。部署显示完成不代表客户端已验证连接成功。

## 凭据安全

部署脚本在 VPS 本地生成密钥和密码。生成的 `/root/mihomo-proxies.yaml` 含客户端连接凭据，不要提交到公开仓库或发送到不可信渠道。公开仓库只应包含脚本和文档，不应包含真实密码、私钥、令牌或个人服务器敏感信息。
