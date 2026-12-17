# master5（Xray VLESS + REALITY 无域名版）

按 master3 的多 inbound / 多 outbound 逻辑重写的 Xray 版，但传输层是 Xray 主流的 **VLESS + REALITY + xtls-rprx-vision**：

- **不需要自己的域名、不需要证书、不需要 Nginx**，Xray 直接监听对外端口，客户端连服务器 IP
- 安装时只问借用的伪装 SNI（默认 `www.cloudflare.com`，那是大站域名，不是你的域名，不用解析、不用申请证书），脚本自动生成 UUID、X25519 密钥对和 shortId
- 直连 XTLS 最新版 core 安装，配置 `/usr/local/etc/xray/config.json`，服务 `xray`，unit 用 `xray run -config`

私人使用，感谢 wulabing 原版 ws-tls 与 XTLS / Xray-core。

### 安装

```
wget -N --no-check-certificate -q -O install.sh "https://raw.githubusercontent.com/akira-chan/ws-tls/master5/install.sh" && chmod +x install.sh && bash install.sh
```

选菜单 `1` 安装。装完输出全部 `vless://` 链接，导入支持 REALITY 的客户端（v2rayN / v2rayNG 等）即可。

### 多 inbound / outbound（3.1.0.0）

安装时逐个添加，名字即配置里的 `tag`（可中文，不能重复、不能纯数字），输入输错会报错重输：

* inbound：逐个设名字、对外端口、UUID（留空随机）。REALITY 没有 Nginx 路径分流，**每个 inbound 必须占独立端口**，默认从 443 开始逐个 +1，端口重复会被拦下重输
* outbound：不设多出口时全部走 `direct`（本机 IP 直接出）；设多出口时逐个选 `direct` 或 Shadowsocks 中转 IP（手动填地址/端口/加密/密码，默认名 `transit`、`transit1`…）
* 路由：每个 inbound 逐个选走哪个出口，默认按顺序对应
* 菜单 `10` 查看全部 VLESS 节点与链接（从当前配置生成）
* 菜单 `20` 随时添加 inbound：UUID 随机生成，可当场新建 outbound（direct / Shadowsocks 中转），改完自动检查配置并重启 Xray
* 菜单 `21` 修改 outbound 配置：只展示可修改的 Shadowsocks 出口，`direct` 直接出口和 `blocked` 不展示；改完自动检查配置并重启 Xray 生效
* 菜单 `22` / `23` / `24`：启动 / 停止 / 重启 Xray

### 注意事项

* 服务器防火墙 / 安全组要放行每个 inbound 的 TCP 端口（默认 443、444…）
* 若机器上还有旧 ws+tls 的 Nginx 占着 443，Xray 会起不来；脚本重启前会检查端口占用并询问是否停止并禁用 nginx 让出端口
* 伪装 SNI 要选支持 TLS 1.3、能正常访问的大站，`dest` 与 `serverNames` 由脚本保持一致
* `/usr/local/etc/xray/config.json` 与 `meta.json` 内含 REALITY 私钥，脚本已设为仅 root 可读（600），不要把私钥发给别人；客户端链接里只有公钥
* 系统时间误差不要太大；推荐 Debian / Ubuntu，CentOS 亦可（脚本自动装 curl / unzip / python3）

### 相关目录

* Xray 服务端配置：`/usr/local/etc/xray/config.json`
* 节点信息：`~/xray_info.inf`
* 日志：`/var/log/xray/access.log`、`/var/log/xray/error.log`

启动 / 停止 / 重启：`systemctl start|stop|restart xray`
