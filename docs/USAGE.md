# LisaHost VPS 使用说明

本说明仅描述仓库中现有 `deploy-sing-box-final.sh` 与 `check-sing-box-final.sh` 的行为。它们是针对 LisaHost VPS 使用场景的个人脚本，不是通用 VPS 部署器；脚本本身明确只接受 Ubuntu 22.04 与 IPv4。不同 LisaHost 套餐、镜像或网络环境仍应先核对实际系统、端口与资源情况，仓库未提供对所有实例配置的兼容性保证。

LisaHost 服务信息/推广链接：<https://lisahost.com/aff.php?aff=17652>。该链接由仓库维护者提供，可能包含推广归因。

## 部署前检查

- 确认目标主机是 Ubuntu 22.04，并可通过 IPv4 访问公网。
- 以 root 身份执行。脚本需要安装软件、写入系统目录、修改 sysctl、配置 nftables 和 systemd。
- 确认 TCP 443、UDP 443、UDP 50000–51000 未被现有监听程序占用。
- 脚本会因 `/etc/sing-box/config.json` 已存在、sing-box 已运行或 nftables 已存在 `inet singbox_hy2hop` 表而停止。不要为了强行运行而盲目删除已有配置或规则。
- 确认可以接受下文列出的主机修改；部署期间需要访问软件源和脚本使用的外部服务。

## 推荐运行方式

1. 先在 GitHub 页面阅读完整的 `deploy-sing-box-final.sh`，检查其系统写入和网络规则变更。以下示例下载后即执行；仅在审阅确认后运行。
2. 以 root 身份在 VPS 上运行：

   ```bash
   curl -fL --proto '=https' --tlsv1.2 -o deploy-sing-box-final.sh https://raw.githubusercontent.com/amaury-repo/sing-box-lisahost-scripts/main/deploy-sing-box-final.sh && chmod 700 deploy-sing-box-final.sh && bash ./deploy-sing-box-final.sh
   ```

   若当前登录用户不是 root，可先用 `sudo -i` 切换到 root shell，再执行上述命令。命令各段以 `&&` 连接，只有前一步成功才会继续。
3. 部署脚本会尝试自动获取公网 IPv4；获取失败时会提示输入，并检查输入的地址。
4. 完成后按终端提示，在服务器本地读取 `/root/mihomo-proxies.yaml`。文件权限由脚本设为 `0600`，内容包括客户端连接凭据；请勿提交到公开仓库，也不要发到不可信渠道。
5. 根据实际连接需求，在 LisaHost 管理面板和服务器系统中检查所需入站端口的安全策略。脚本不会设置云平台安全组，也不会改写 UFW 规则。

## 部署脚本所做的工作

脚本当前会：

- 安装依赖并添加 sing-box 官方 APT 软件源、安装 sing-box。
- 生成 VLESS Reality 与 Hysteria2 入站配置及随机认证信息，并生成 Hysteria2 自签名 TLS 证书。
- 写入 sing-box 配置和证书，生成 Mihomo 节点文件 `/root/mihomo-proxies.yaml`。
- 尝试设置 2G Swap；如果 `/swapfile` 已存在则不覆盖。新建时会配置 `/etc/fstab`。
- 写入并应用 `/etc/sysctl.d/99-sing-box.conf` 中的参数。若当前内核不支持 BBR，会跳过设置并输出警告。
- 创建用于 UDP 50000–51000 转发到 UDP 443 的 nftables 规则及 `sing-box-hop` systemd 服务，之后启用并启动相关服务。

部署会改变服务器状态，包含安装软件包及修改系统配置。脚本没有自动回滚功能；执行中断后应检查脚本输出和主机状态再处理。

## 部署后巡检

巡检脚本可在部署完成后或重启后，以 root 身份在脚本所在目录运行：

```bash
curl -fL --proto '=https' --tlsv1.2 -o check-sing-box-final.sh https://raw.githubusercontent.com/amaury-repo/sing-box-lisahost-scripts/main/check-sing-box-final.sh && chmod 700 check-sing-box-final.sh && bash ./check-sing-box-final.sh
```

脚本检查 sing-box 配置和预期值、两个 systemd 服务状态、TCP/UDP 443 监听、nftables 端口跳跃表、BBR/FQ 和缓冲区参数、Swap、Hysteria2 证书有效期及证书/私钥匹配，并检查 UFW 状态。存在失败项时返回非零退出码；无失败项时返回零，可能仍报告警告。

巡检范围以脚本代码为准；它不执行客户端端到端连通性测试，也不检查云厂商安全组规则。UFW 启用时脚本仅提醒确认规则，不会修改防火墙。

## 凭据与公开仓库

部署脚本在 VPS 本地生成密钥和密码。公开仓库只应保存脚本和文档，不应保存运行后生成的 `/root/mihomo-proxies.yaml` 或任何真实连接凭据、私钥、令牌及服务器专属敏感数据。推广 URL 是维护者提供的公开链接，不是脚本运行所需配置。
