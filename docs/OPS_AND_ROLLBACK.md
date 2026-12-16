# Codex Hub 运维留痕与回滚手册

本文档记录 `Codex Hub` 在 Windows 发送端主机与 Linux 中转服务器上所做的防火墙、计划任务、systemd 与 Nginx 变更，以及对应的一键回滚命令（实际节点 IP 与主机名存放在本地 `.gitignore` 的 `.local-config.json` 中）。

## 1. 远程 Windows 主机（Host-A）

- **部署目录**：`C:\CodexMobileBridge`
- **Windows 防火墙规则**：
  - 名称：`CodexMobileBridge`
  - 方向：Inbound，协议：TCP，端口：`17880`，动作：Allow
- **Windows 计划任务**：
  - `CodexMobileBridge`：开机登录自启 Node.js Bridge（失败自动重启）
  - `CodexMobileTray`：开机登录自启托盘图标与 15s 自愈守护
- **一键回滚**：
  ```powershell
  Stop-ScheduledTask -TaskName 'CodexMobileBridge','CodexMobileTray' -EA SilentlyContinue
  Unregister-ScheduledTask -TaskName 'CodexMobileBridge','CodexMobileTray' -Confirm:$false -EA SilentlyContinue
  Remove-NetFirewallRule -DisplayName 'CodexMobileBridge' -EA SilentlyContinue
  ```

## 2. 本地 Windows 主机（Host-B）

- **部署目录**：`<repo>\bridge`
- **Windows 防火墙规则**：
  - 名称：`CodexMobileBridgeLocal`
  - 方向：Inbound，协议：TCP，端口：`17880`，动作：Allow
- **Windows 计划任务**：
  - `CodexMobileBridgeLocal`：开机登录自启本机 Node.js Bridge
  - `CodexMobileTrayLocal`：开机登录自启本机托盘图标与自愈守护
- **一键回滚**：
  ```powershell
  Stop-ScheduledTask -TaskName 'CodexMobileBridgeLocal','CodexMobileTrayLocal' -EA SilentlyContinue
  Unregister-ScheduledTask -TaskName 'CodexMobileBridgeLocal','CodexMobileTrayLocal' -Confirm:$false -EA SilentlyContinue
  Remove-NetFirewallRule -DisplayName 'CodexMobileBridgeLocal' -EA SilentlyContinue
  ```

## 3. Linux 中转服务器（Relay）

- **部署目录**：`/opt/codex-mobile-relay`
- **systemd 服务**：`/etc/systemd/system/codex-mobile-relay.service`（监听 `127.0.0.1:17881`）
- **Nginx 反代变更**：
  - 新增 `location ^~ /codex-relay/` 反代至 `http://127.0.0.1:17881/`
  - 原配置备份：`/etc/nginx/conf.d/capable-https.conf.bak.codex-mobile`
- **一键回滚**：
  ```bash
  systemctl disable --now codex-mobile-relay
  rm -f /etc/systemd/system/codex-mobile-relay.service
  systemctl daemon-reload
  cp /etc/nginx/conf.d/capable-https.conf.bak.codex-mobile /etc/nginx/conf.d/capable-https.conf
  nginx -t && systemctl reload nginx
  ```
