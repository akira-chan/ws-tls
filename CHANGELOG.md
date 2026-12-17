## 3.1.1.0（master5 分支）
- [修复] 日志/配置目录不存在时 Xray 起不来（failed to initialize access logger）：安装、生成配置、重启前都自动创建 /usr/local/etc/xray 与 /var/log/xray
- [修复] 旧 ws+tls 的 Nginx 占着 443 时 Xray 无法监听且只报重启失败：重启前检查每个 inbound 端口占用，nginx 占用时询问是否停止并禁用 nginx 让出端口，其它程序占用时明确报出进程与端口
- [改] 默认伪装 SNI 改为 www.cloudflare.com（新版 core 对 microsoft/apple 目标会警告更容易被封）

## 3.1.0.0（master5 分支）
- [改] master5 重写为真正的 Xray 用法：VLESS + REALITY + xtls-rprx-vision，无域名、无证书、无 Nginx，Xray 直接监听对外端口，客户端连服务器 IP；只问借用的伪装 SNI（默认 www.microsoft.com），自动生成 UUID、X25519 密钥对与 shortId
- [改] 保留 master3 多 inbound / 多 outbound 逻辑：inbound 逐个名字/独立端口（默认 443 起逐个 +1，重复拦截）/UUID，outbound 逐个 direct 或 Shadowsocks 中转 IP，路由逐个选出口；菜单 10 查看全部 VLESS 链接，20 添加 inbound 可当场新建 outbound，21 修改 outbound（不展示 direct/blocked），22-24 启停重启 Xray，改完先检查配置再重启
- [修复] 3.0.0.0 只是把 ws+tls 脚本换成 Xray core，仍要填域名/证书/Nginx，并非 Xray 主流用法，本版已去掉域名、acme、Nginx 与 VMess 相关流程；config/meta 含 REALITY 私钥设为 600

## 3.0.0.0（master5 分支）
- Xray 版：直连 XTLS 最新版 release 安装 core，配置目录 /usr/local/etc/xray，服务 xray.service，unit 启动命令 `xray run -config`；其余多 inbound/outbound 逻辑与 master3 相同

## 1.4.8.0（二改，master3 分支）
- [改] 菜单 21 只展示可修改的 outbound，direct 直接出口和 blocked 不展示

## 1.4.7.0（二改，master3 分支）
- [改] 菜单 21 改为修改 outbound 配置（协议/名字/中转 IP/端口/加密/密码，留空保持不变），改完自动重启 Nginx 再重启 V2Ray 生效

## 1.4.6.0（二改，master3 分支）
- [改] 菜单 20 添加 inbound 时可当场新增并设置 outbound（direct/SS 中转 IP/端口/加密/密码），不再只能选已有出口

## 1.4.5.0（二改，master3 分支）
- [修复] 读取旧配置识别全部 inbound/outbound/路由（从旧 config.json 读入数组），不再只生效第一条直连 VMess

## 1.4.4.0（二改，master3 分支）
- [改] 安装 V2Ray 恢复 master2 原版原封不动：原 v2ray_install（拉 wulabing v2ray.sh、bash v2ray.sh --force），去掉直连兜底与版本固定；v2ray.sh 文件恢复 master2 原版

## 1.4.3.0（二改，master3 分支）
- [修复] 固定旧版 V2Ray core v4.45.2（同最初脚本旧式 -config 启动），不再装最新版 core；unit 启动命令保持旧式

## 1.4.2.0（二改，master3 分支）
- [修复] v2ray.service 启动命令旧式 -config 改为新 core 的 run -config（install.sh 补写/修复已有 unit、v2ray.sh 模板同步），修复 status=2/INVALIDARGUMENT 导致 V2Ray 起不来、节点 502

## 1.4.1.0（二改，master3 分支）
- [改] Nginx 配置按手动版：不设固定 root 伪装站点、不克隆伪装站，只按路径 location 区分各 inbound 转发

## 1.4.0.0（二改，master3 分支）
- [修复] v2ray.sh 下载 core 失败时自动直连 GitHub release 重试安装 core（按架构选包、api 取最新版失败用固定版），装不上才报错停下

## 1.3.9.0（二改，master3 分支）
- [改] 菜单 28 一键诊断修复 502：按当前 config.json 重建 Nginx location、检查重启 Nginx/V2Ray、逐个测试 ws 握手并显示 Nginx 错误日志

## 1.3.8.0（二改，master3 分支）
- [改] 安装时自动进行 MD5 兼容旧版客户端（ws/h2 都自动跑 VMess-fAEAD-disable，失败不中断安装、可选菜单 17 重试）

## 1.3.7.0（二改，master3 分支）
- [改] 菜单 10 查看配置先选择链接种类 1=V2RayN / 2=Quantumult（圈），全部 VMess 按所选格式显示；quantumult 二维码也生成全部

## 1.3.6.0（二改，master3 分支）
- [修复] 所有编号选择输错检测：非数字/超出范围报错并返回重新输入（加密方式、协议、出口类型、链接种类、TLS 版本、菜单、添加 inbound/outbound 等），不再静默用默认值

## 1.3.5.0（二改，master3 分支）
- [修复] inbound/outbound 名字不能是纯数字，避免把编号误填成名字；选择提示改为「请输入编号」

## 1.3.4.0（二改，master3 分支）
- [修复] v2ray.service not found：不再先删旧服务/配置，装完校验 core 二进制，unit 缺失时自动补写并 daemon-reload
- [修复] VMess 只显示一条：每个 VMess inbound 都生成二维码/链接，显示信息从当前配置列全部 VMess

## 1.3.3.0（二改，master3 分支）
- [改] 多出口提示改为「请输入需要的出口数」，再逐个选 1=direct 直接出 / 2=SS 中转

## 1.3.2.0（二改，master3 分支）
- [修复] 多出口时每个出口逐个可选 direct 本机 IP 直接出或 Shadowsocks 中转 IP（第一个出口默认 direct，后面的默认 SS），不再强制全部 SS

## 1.3.1.0（二改，master3 分支）
- [改] 菜单 22-27 服务控制：启动/停止/重启 V2Ray 与 Nginx
- [改] 脚本自更新与安装命令改用 master3 分支

## 1.3.0.0（二改）
- [改] 一台机器多出口：所有 ws inbound 只监听 127.0.0.1，Nginx 转发进来
- [改] 默认出口 direct 本机 IP 直接出；不设置多出口时走原版逻辑，不需要 SS 出口；设置多出口才逐个填中转 IP，direct 始终可选
- [改] 菜单 20 添加 inbound 默认走 direct；菜单 10 显示监听地址

## 1.2.3.0（二改）
- [改] 菜单 10 查看配置信息显示全部 VMess 节点及链接

## 1.2.2.0（二改）
- [改] 多 inbound / 多 outbound：逐个输入名字(tag)，inbound 默认 VMess，outbound 逐个手动填 Shadowsocks 中转 IP（transit 系列 + direct），路由默认按顺序对应
- [改] 菜单 20/21 随时添加 inbound/outbound，UUID 随机、生成新链接、同步 Nginx，先重启 Nginx 再重启 V2Ray
- [修复] DNS 识别改 DoH 分查 A/AAAA；安装/自更新改拉 akira-chan/ws-tls master2；多 inbound 时 sed 全量覆盖问题；菜单编号、Nginx IPv6 listen 少 ssl、location 漏写；模拟安装发现的 rm 锁文件/getcwd/chown 报错行

## 2020-06-11
* 从 v2ray 切换至 v2fly
* mtproxy 安装下线

## 2020-6-5
* 添加 ws tls Quantmumult 导入
* 添加 多线程编译
* 修复 重复添加 cron 问题
## 2020-6-3
* 添加 Nginx ipv6 监听 TLS1.3 0 RTT (merge)
* 适配 Nginx ipv6 监听端口修改
* 变更 Nginx 版本 1.16.1 更新至 1.18.0
* 变更 ws path 长度从固定8位变为范围随机长度

## 2020-2-16
1.1.0
* 修复 证书更新后未正确应用的问题
* 添加 旧配置文件保留
* 添加 安装流程 TLS 版本选择
* 变更 v2ray_qr_config_file位置
* 修复 v2ray daemon判断逻辑错误
* 添加 Nginx 冲突检测

## 2020-2-7
1.0.7
* 修复 自动更新证书 Nginx 重启异常
* 修复 bbr4合1 403 forbidden 问题
* 修复 部分临时文件清理异常 问题
* 变更 默认仅保留 TLS1.3
* 添加 卸载提供 Nginx 保留选项
* 添加 Nginx配置文件 XFF 感谢 tg:@Cliwired
* 添加 ws DOH配置 感谢 tg:@auth_chain_b

## 2020-01-25
* 修复 curl依赖缺失
* 添加 MT-proxy-go 安装代码，在此感谢 whunt1 的贡献
* 修复 测试签发成功，正式签发失败，后续重装导致的跳过证书签发问题

## 2019-12-30 
> 本次更新内容较多，并存在部分代码重构及合并，请留意，建议用户使用新版管理脚本时 先执行卸载后 重新安装对应版本
* 新增 交互式菜单，重构为安装管理脚本，版本号初始化为1.0，诸多功能合并
* 合并 h2 版合并至主版本并跟随更新，h2版（旧版）停止维护
* 新增 变更UUID ALTERID PORT TLS 版本选项
* 新增 V2ray 日志记录及查看
* 新增 4合1 bbr锐速脚本引入，感谢 94ish.me 
* 新增 卸载选项
* 新增 证书手动更新，原理与计划任务更新相同，证书有效期仅小于30天可更新，默认不启用强制更新

## 2019-11-28
* 添加依赖 rng-tools haveged 提高系统熵池的补充速率
* 又双叒叕...修复 Nginx 重启后无法开机自启问题
## 2019-11-27
* 调整证书签发检测 从周日凌晨0点 至 周日凌晨3点
* 添加参数 boost 可以直接使用 四合一 bbr/锐速 脚本
* 调整参数 tls_modify 兼容 TLS1.1 按需选择
## 2019-11-26
>  本版本有可能解决 ws tls 的祖传断流玄学问题，如有需要请执行安装脚本进行更新
* TLS配置修改为支持1.2 1.3 可通过 tls_modify 选项切换
* 卸载功能支持 可通过 uninstall 选项卸载
### 2019-10-17
> 建议遇到问题的用户重置系统后重新安装
* 变更 添加 Nginx systemd serverfile
* 修复 又双叒叕尝试修复 Nginx 开机自启动问题
### 2019-10-16
* 适配 Centos8 Debian10 Ubuntu19.04
* 修复 部分系统下 计划任务不生效的问题
* 修复 时间同步服务 在 Centos8 下无法安装的错误
* 修复 部分系统下 证书不会自动更新的问题
* 修复 部分系统下 Nginx 开机自启配置失效的问题
* 变更 重复安装时，将不对相同的域名进行重复的证书申请，防止出现 Let's encrypt API 次数限制
* 变更 默认 alterID 64 -> 4 ，减少资源占用
* 变更 nginx 安装方式从源获取 变更为 编译安装，并使用新版Openssl，支持tls1.3
* 变更 nginx 配置文件 ssl_protocols ssl_ciphers，适配 tls1.3
* 变更 取消对Debian8 Ubuntu 16.04 的适配工作（本版本可能依旧可用）
* 变更 默认页面伪装为 html5 小游戏
* 新增 安装完成，节点配置信息留档
* 新增 使用自定义证书
* 新增 链接方式导入导入
* 新增 二维码方式导入
## 2018-04-10
* vmess+http2 over tls 脚本更新
## 2018-04-08
v3.3.1（Beta）
* 安装依赖小幅调整
* Readme内容调整
## 2018-04-06
v3.3(Beta)
* 修复 Ubuntu 16.04/17.10 安装后的Nginx启动失败
* 修复 由于重复执行脚本导致的 Nginx 安装源的重复添加问题
* 修复 由于重复执行脚本导致的 Nginx 配置文件异常，从而导致 Nginx 启动失败的问题
* 修复 Nginx Ubuntu 源错误添加导致的 Nginx 版本问题
## 2018-04-03
V3.2(Beta)
* Nginx 版本更新至mainline版本
* Nginx 配置中添加 TLS1.3 http2
## 2018-03-26
V3.1(Beta)
* 1.去除无关的依赖
* 2.安装顺序变更，SSL生成放在程序末尾
* 3.NGINX 安装版本统一为最新 stable 版本（为将来可能进行的 http2 及 tls1.3 适配做好准备,debian 源默认 NGINX 版本过低不支持 http2）
## 2018-03-18
V3.0(Stable)
* 1.修复 Path 分流时访问特定的伪装 Path 时出现的 Bad Request 问题 （统一为404 Not Found）
## 2018-03-10
V3.0(beta)
* 1.部分功能进行代码重构
* 2.添加了 301 重定向，即 http 强制跳转 https 
* 3.添加了 页面伪装（一个计算器程序）
* 4.伪装path 从原来的/ray/ 变为 随机生成
## 2018-03-05
V2.1.1(stable)
* 1.变更 检测到端口占用后，尝试自动kill相关进程
* 2.尝试修复 GCE 默认纯净模板80端口占用问题（等待更多反馈）
## 2018-02-04
V2.1.1(stable)
* 1.变更 local_ip 判断方式，从 本地网卡获取 变更至 命令获取 公网IP。
* 1.修复 域名dns解析IP 与 本机IP 不匹配 误报问题
## 2018-01-28
v2.1.1(stable)
* 1.修复 缺乏 lsof 依赖导致的端口占用判断异常问题
## 2018-01-27
v2.1.1(stable）
* 1.修复 部分机型因缺乏 crontab （计划任务）依赖导致的安装失败问题
* 2.完善 端口占用 判断
## 2017-12-06
V2.1（stable）
* 1.修复 Centos7 找不到 Nginx 安装包的问题
* 2.完善 SElinux 配置过程提醒标识

V2.0（stable）
* 1.增加 Centos7 系统支持
* 2.增加 自定义端口 和 自定义alterID
* 3.完善 安装所需依赖
* 4.修复 Ubuntu 系列系统版本判断异常导致的安装中断问题
* 5.修复 bug

V1.02（beta）
* 1.增加 系统判定，目前打算仅支持带systemd的较新主流开发版系统
* 2.本机 IP 获取方式重构

## 2017-12-05

V1.01（beta）
* 1.完善 支持 Debian9
* 2.修复 由于 Debian9 默认未安装 net-tools 导致的本机ip判定错误
* 3.修复 bc 安装问题
* 4.增加 ip 判定不一致时继续安装的选项（由于某些vps情况比较特殊，判定到内网IP或本身网卡信息，或公网ip与服务期内信息不一致等情况）

V1.0（beta）
* 1.目前仅支持 Debian 8+ / Ubuntu 16.04+ 
* 2.逐渐完善中
