# master5（Xray）
按 master3 逻辑重写的 Xray 版：直连 XTLS 最新版 core，配置 /usr/local/etc/xray/config.json，服务 xray，unit 用 `xray run -config`。多 inbound/outbound、Nginx 同步、菜单逻辑与 master3 相同。

私人使用感谢wulabing
wget -O VMess-fAEAD-disable.sh https://raw.githubusercontent.com/KukiSa/VMess-fAEAD-disable/main/main.sh && bash VMess-fAEAD-disable.sh


### 安装/更新方式（h2 和 ws 版本已合并）
Vmess+websocket+TLS+Nginx+Website
```
wget -N --no-check-certificate -q -O install.sh "https://raw.githubusercontent.com/akira-chan/ws-tls/master5/install.sh" && chmod +x install.sh && bash install.sh
```

### 多 inbound / outbound（3.0.0.0）
安装时可逐个添加多个 inbound 和 outbound，每个都有名字输入框（名字即配置里的 `tag`，可中文，不能重复）：
* inbound 默认 `vmess`（也可改 `shadowsocks`），每个独立名字、伪装路径、内部端口（默认在上一个基础上 +1）；`alterId` 安装时统一输入（默认 0，旧客户端兼容可填手动配置里的数值）
* 出口默认 `direct` 本机 IP 直接出，不设置多出口时走原版逻辑、不需要 SS 出口；设置多出口时每个出口逐个选类型：`direct` 本机 IP 直接出（名字默认 `direct`、`direct1`…）或 Shadowsocks 中转 IP（名字默认 `transit`、`transit1`…，端口/加密/密码默认沿用上一个）；第一个出口默认 direct，后面的默认 SS
* 路由：不设多出口全部走 `direct`；设多出口默认按顺序对应中转出口，也可逐个改选 `direct` 本机 IP
* ws 模式下 Nginx 按每个 inbound 同步生成 `location`，不会漏掉后面的 inbound
* 安装后随时添加：菜单 20 添加 inbound（UUID 自动随机生成、路径可留空随机、生成新客户端链接并写入信息文件、同步 Nginx），菜单 21 添加 outbound（手动填中转 IP，可把已有 inbound 改走新 outbound）；添加后先自动重启 Nginx，再自动重启 V2Ray
* 菜单 22-27 服务控制：启动/停止/重启 V2Ray 与 Nginx
* 菜单 10 查看配置信息显示全部 VMess 节点（每个名字/UUID/alterId/路径/链接，从当前配置生成）
* 菜单 4 / 19 可按 inbound 名字改 UUID/SS 密码、伪装路径，改路径时同步改 Nginx `location`
* 域名 DNS 检查改为 DoH 分别查 A / AAAA 并与本机 IPv4 / IPv6 比对，能区分无记录、查询失败、不匹配和 CDN 代理

### 鸣谢
* ~~本脚本的另一个分支版本（Use Host）地址： https://github.com/dylanbai8/V2Ray_ws-tls_Website_onekey 请根据需求进行选择~~ 该作者可能已停止维护
* 本脚本中 MTProxy-go TLS 版本项目引用 https://github.com/whunt1/onekeymakemtg 在此感谢 whunt1
* 本脚本中 锐速4合1脚本原项目引用 https://www.94ish.me/1635.html 在此感谢
* 本脚本中 锐速4合1脚本修改版项目引用 https://github.com/ylx2016/Linux-NetSpeed 在此感谢 ylx2016

### 证书
> 如果你已经拥有了你所使用域名的证书文件，可以将 crt 和 key 文件命名为 v2ray.crt v2ray.key 放在 /data 目录下（若目录不存在请先建目录），请注意证书文件权限及证书有效期，自定义证书有效期过期后请自行续签

脚本支持自动生成 let's encrypted 证书，有效期3个月，理论上自动生成的证书支持自动续签

### 查看客户端配置
`cat ~/v2ray_info.txt`

### V2ray 简介

* V2Ray是一个优秀的开源网络代理工具，可以帮助你畅爽体验互联网，目前已经全平台支持Windows、Mac、Android、IOS、Linux等操作系统的使用。
* 本脚本为一键完全配置脚本，在所有流程正常运行完毕后，直接按照输出结果设置客户端即可使用
* 请注意：我们依然强烈建议你全方面的了解整个程序的工作流程及原理

### 建议单服务器仅搭建单个代理
* 本脚本默认安装最新版本的V2ray core
* V2ray core 目前最新版本为 4.22.1（同时请注意客户端 core 的同步更新，需要保证客户端内核版本 >= 服务端内核版本）
* 建议使用默认的443端口作为连接端口
* 伪装内容可自行替换。

### 注意事项
* 推荐在纯净环境下使用本脚本，如果你是新手，请不要使用Centos系统。
* 在尝试本脚本确实可用之前，请不要将本程序应用于生产环境中。
* 该程序依赖 Nginx 实现相关功能，请使用 [LNMP](https://lnmp.org) 或其他类似携带 Nginx 脚本安装过 Nginx 的用户特别留意，使用本脚本可能会导致无法预知的错误（未测试，若存在，后续版本可能会处理本问题）。
* V2Ray 的部分功能依赖于系统时间，请确保您使用V2RAY程序的系统 UTC 时间误差在三分钟之内，时区无关。
* 本 bash 依赖于 [V2ray 官方安装脚本](https://install.direct/go.sh) 及 [acme.sh](https://github.com/Neilpang/acme.sh) 工作。
* Centos 系统用户请预先在防火墙中放行程序相关端口（默认：80，443）


### 启动方式

启动 V2ray：`systemctl start v2ray`

停止 V2ray：`systemctl stop v2ray`

启动 Nginx：`systemctl start nginx`

停止 Nginx：`systemctl stop nginx`

### 相关目录

Web 目录：`/home/wwwroot/3DCEList`

V2ray 服务端配置：`/etc/v2ray/config.json`

V2ray 客户端配置: `~/v2ray_info.inf`

Nginx 目录： `/etc/nginx`

证书文件: `/data/v2ray.key 和 /data/v2ray.crt` 请注意证书权限设置


## 一台机器多出口（3.0.0.0）

结构：一台机器，Nginx 对外 443，按路径转发到本机多个 inbound；出口由 outbound 决定。

```
客户端 -> Nginx :443 -> 127.0.0.1:内部端口（每个 inbound 只监听本地）-> 出口
出口 direct  = freedom，本机 IP 直接出（默认，不需要 SS 出口）
出口 transit = Shadowsocks 中转 IP（可选，多出口时逐个手动填）
```

* 安装时先问是否设置多出口：默认否，走原版逻辑，全部 inbound 走 `direct` 本机 IP 直接出，不问 SS。
* 选是则逐个设置出口：第一个出口、第二个出口……每个都可选 direct 本机 IP 或 SS 中转 IP，路由默认按顺序对应。
* 所有 ws inbound 只监听 `127.0.0.1`，不对外、不连别的 v2ray；h2 模式无 Nginx，inbound 直接对外监听。
