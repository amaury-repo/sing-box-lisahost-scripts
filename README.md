# sing-box Ubuntu 22.04 部署与巡检

这份仓库包含一份部署脚本和一份部署后巡检脚本，面向 **Ubuntu 22.04、IPv4 VPS**。部署脚本配置 sing-box 的 VLESS Reality 与 Hysteria2 入站，并建立 Hysteria2 UDP 端口跳跃规则；巡检脚本用于检查配置和主机上的服务、端口、网络及证书状态。

## 文件

- [`deploy-sing-box-final.sh`](./deploy-sing-box-final.sh)：安装官方 sing-box 稳定版，生成服务端配置和自签名 Hysteria2 证书，设置 2G Swap 与部分网络参数，配置 nftables UDP 端口跳跃，生成 Mihomo 节点配置并启动服务。
- [`check-sing-box-final.sh`](./check-sing-box-final.sh)：检查 `/etc/sing-box/config.json`、sing-box 与端口跳跃 systemd 服务、TCP/UDP 443、nftables 规则、BBR/FQ 与缓冲区参数、Swap、Hysteria2 证书及 UFW 状态，并汇总通过、警告和失败项。
- [`docs/USAGE.md`](./docs/USAGE.md)：前置条件、运行步骤、脚本影响范围及检查项说明。

## 快速使用

先将仓库克隆到目标 VPS，并检查脚本内容：

```bash
git clone https://github.com/amaury-repo/sing-box-ubuntu-deploy.git
cd sing-box-ubuntu-deploy
less deploy-sing-box-final.sh
```

确认目标主机符合前置条件且接受脚本的系统修改后，以 root 身份运行部署脚本。若当前用户有 sudo 权限，可执行：

```bash
sudo bash deploy-sing-box-final.sh
```

脚本结束后，根据输出提示在服务器上查看 Mihomo 配置，并运行部署后巡检：

```bash
sudo cat /root/mihomo-proxies.yaml
sudo bash check-sing-box-final.sh
```

更完整的说明见 [`docs/USAGE.md`](./docs/USAGE.md)。

## 重要说明

部署会安装软件包、添加 sing-box APT 源、写入 `/etc/sing-box/` 和 systemd 配置、修改 sysctl 设置；在 `/swapfile` 不存在时创建并启用 2G Swap，还会写入 `/etc/fstab`；并创建名为 `singbox_hy2hop` 的 nftables 表和相关 systemd 服务。请先审阅脚本并确认主机状态。脚本检测到已有 sing-box 配置、运行中的 sing-box 或同名 nftables 表时会停止，避免覆盖相关现有对象。

脚本不会修改 UFW 或云厂商安全组规则。请根据实际客户端连接需要自行检查主机防火墙和云平台入站规则。脚本报告“部署完成”不等于客户端连接已经实测成功。

> 客户端配置文件包含连接凭据，脚本将其写到 `/root/mihomo-proxies.yaml` 并设为仅 root 可读。不要公开分享该文件或提交真实凭据。
