#!/bin/bash
# master5: Xray VLESS + REALITY 无域名版（按 master3 多 inbound/outbound 逻辑重写）
shell_version="3.1.1.0"
Green="\033[32m"; Red="\033[31m"; Font="\033[0m"; GreenBG="\033[42;37m"; RedBG="\033[41;37m"
OK="${Green}[OK]${Font}"; Error="${Red}[错误]${Font}"
xray_conf_dir="${XRAY_CONF_DIR:-/usr/local/etc/xray}"
xray_conf="${xray_conf_dir}/config.json"
xray_meta="${xray_conf_dir}/meta.json"
xray_bin="${XRAY_BIN:-/usr/local/bin/xray}"
xray_systemd_file="${XRAY_SYSTEMD_FILE:-/etc/systemd/system/xray.service}"
xray_info_file="${XRAY_INFO_FILE:-$HOME/xray_info.inf}"
xray_log_dir="${XRAY_LOG_DIR:-/var/log/xray}"
judge() { if [[ $? -eq 0 ]]; then echo -e "${OK} ${GreenBG} $1 完成 ${Font}"; else echo -e "${Error} ${RedBG} $1 失败 ${Font}"; exit 1; fi; }
is_root() {
    if [[ $UID -ne 0 ]]; then echo -e "${Error} 当前用户不是 root，请切换到 root 后重新执行"; exit 1; fi
}
dependency_install() {
    # REALITY 版不需要 Nginx / acme / 证书，只需要下载与改 JSON 的工具
    if command -v curl >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1 && command -v ss >/dev/null 2>&1; then return 0; fi
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update && apt-get install -y curl unzip python3 ca-certificates iproute2
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y curl unzip python3 ca-certificates iproute
    elif command -v yum >/dev/null 2>&1; then
        yum install -y curl unzip python3 ca-certificates iproute
    else
        echo -e "${Error} 未找到 apt/dnf/yum，请先手动安装 curl unzip python3"; exit 1
    fi
    judge "安装依赖 curl/unzip/python3"
}
xray_install() {
    local arch zip_url tmp_dir
    case "$(uname -m)" in
    x86_64 | amd64) arch="64" ;;
    aarch64 | arm64) arch="arm64-v8a" ;;
    armv7l) arch="arm32-v7a" ;;
    *) echo -e "${Error} ${RedBG} 不支持的架构 $(uname -m) ${Font}"; exit 4 ;;
    esac
    zip_url="https://github.com/XTLS/Xray-core/releases/latest/download/Xray-linux-${arch}.zip"
    tmp_dir=$(mktemp -d)
    echo -e "${OK} ${GreenBG} 下载 Xray core：${zip_url} ${Font}"
    if ! curl -L --retry 3 -o "${tmp_dir}/xray.zip" "$zip_url" || ! unzip -o -q "${tmp_dir}/xray.zip" -d "${tmp_dir}/xray"; then
        echo -e "${Error} ${RedBG} Xray core 下载失败，请检查网络 ${Font}"; rm -rf "$tmp_dir"; exit 4
    fi
    systemctl stop xray 2>/dev/null
    install -m 755 "${tmp_dir}/xray/xray" "$xray_bin"
    mkdir -p /usr/local/share/xray "$xray_conf_dir" "$xray_log_dir"
    install -m 644 "${tmp_dir}/xray/geoip.dat" "${tmp_dir}/xray/geosite.dat" /usr/local/share/xray/ 2>/dev/null
    cat >"$xray_systemd_file" <<EOF
[Unit]
Description=Xray Service
After=network.target nss-lookup.target
[Service]
User=root
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
Environment=XRAY_LOCATION_ASSET=/usr/local/share/xray/
ExecStart=${xray_bin} run -config ${xray_conf}
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload; local rc=$?; rm -rf "$tmp_dir"; [[ $rc -eq 0 ]]; judge "安装 Xray"
}
check_port_conflicts() {
    # REALITY 直接监听对外端口；旧 ws+tls 的 Nginx 若还占着 443，Xray 必起不来，先查清楚再重启
    [[ -f $xray_conf ]] || return 0
    command -v ss >/dev/null 2>&1 || return 0
    local ports port line ans
    ports=$(python3 -c 'import json,sys; print(" ".join(str(i["port"]) for i in json.load(open(sys.argv[1])).get("inbounds",[])))' "$xray_conf" 2>/dev/null) || return 0
    for port in $ports; do
        line=$(ss -tlnpH "sport = :$port" 2>/dev/null | head -1)
        [[ -z $line || $line == *'"xray"'* ]] && continue
        echo -e "${Error} 端口 $port 已被其它程序占用，Xray 无法监听：$line"
        if [[ $line == *'"nginx"'* ]]; then
            read -r -p "这是旧 ws+tls 的 Nginx。REALITY 不需要 Nginx，是否停止并禁用 nginx 让出 $port？[y/n]（default:n）：" ans
            if [[ $ans =~ ^[yY] ]]; then
                systemctl stop nginx; systemctl disable nginx
                echo -e "${OK} 已停止并禁用 nginx"
            else
                echo -e "${Error} 未停止 nginx，Xray 起不来。手动停掉 nginx 后重新运行脚本选 24，或把 inbound 改到未占用端口"
                exit 1
            fi
        else
            echo -e "${Error} 请先停止占用 $port 的程序，或把 inbound 改到未占用端口，再重新运行脚本选 24"
            exit 1
        fi
    done
}
restart_xray() {
    mkdir -p "$xray_conf_dir" "$xray_log_dir"
    if [[ -x $xray_bin && -f $xray_conf ]]; then
        "$xray_bin" run -test -config "$xray_conf" >/dev/null 2>&1 || { echo -e "${Error} 配置检查未通过，未重启 Xray：$xray_conf"; "$xray_bin" run -test -config "$xray_conf"; exit 1; }
    fi
    check_port_conflicts
    systemctl reset-failed xray 2>/dev/null; systemctl restart xray; judge "Xray 重启"
}
run_editor() {
    local mode=$1 tmp_py rc
    command -v python3 >/dev/null 2>&1 || { echo -e "${Error} 需要 python3"; return 1; }
    # 编辑器先落临时文件再执行，stdin 留给交互输入（python3 - <<EOF 会把输入吃掉）
    tmp_py=$(mktemp /tmp/xray-editor.XXXXXX.py)
    cat >"$tmp_py" <<'PYEOF'
import json, os, secrets, subprocess, sys, urllib.parse, uuid
mode = os.environ["EDIT_MODE"]
conf_path, meta_path = os.environ["XRAY_CONF"], os.environ["XRAY_META"]
info_path, xray_bin = os.environ.get("INFO_FILE",""), os.environ.get("XRAY_BIN","/usr/local/bin/xray")
def ask_choice(default, lo, hi, prompt="请输入编号"):
    while True:
        sel = input(f"{prompt}（default:{default}）：").strip()
        if not sel: return default
        if sel.isdigit() and lo <= int(sel) <= hi: return int(sel)
        print(f"输入错误：「{sel}」不是 {lo}-{hi} 的编号，请重新输入")
def ask_yes_no(prompt, default=False):
    while True:
        sel = input(f"{prompt} [y/n]（default:{'y' if default else 'n'}）：").strip().lower()
        if not sel: return default
        if sel in ("y","yes"): return True
        if sel in ("n","no"): return False
        print(f"输入错误：「{sel}」不是 y/n，请重新输入")
def ask_name(kind, existing, default):
    while True:
        name = input(f"请输入这个 {kind} 的名字/tag（default:{default}）：").strip() or default
        if name.isdigit(): print("输入错误：名字不能是纯数字，请重新输入"); continue
        if name in existing: print(f"输入错误：名字「{name}」已存在，请重新输入"); continue
        return name
def ask_port(prompt, default, used=()):
    while True:
        s = input(f"{prompt}（default:{default}）：").strip() or str(default)
        if s.isdigit() and 1 <= int(s) <= 65535 and int(s) not in used: return int(s)
        if s.isdigit() and int(s) in used:
            print(f"输入错误：端口 {s} 已被其它 inbound 占用，REALITY 每个 inbound 需独立端口，请重新输入")
        else:
            print(f"输入错误：「{s}」不是合法端口，请重新输入")
def ask_ss_method(current=""):
    methods = ["aes-256-gcm","aes-128-gcm","chacha20-ietf-poly1305","chacha20-poly1305","none"]
    print("请选择 Shadowsocks 加密方式：" + "  ".join(f"{i+1}: {m}" for i,m in enumerate(methods)))
    default = methods.index(current)+1 if current in methods else 1
    return methods[ask_choice(default,1,len(methods))-1]
def load_cfg():
    if os.path.exists(conf_path):
        return json.load(open(conf_path, encoding="utf-8"))
    return {"log":{"loglevel":"warning"},"inbounds":[],"outbounds":[],"routing":{"rules":[]}}
def load_meta():
    if os.path.exists(meta_path):
        return json.load(open(meta_path, encoding="utf-8"))
    return {}
def save(cfg, meta):
    os.makedirs(os.path.dirname(conf_path), exist_ok=True)
    json.dump(cfg, open(conf_path,"w",encoding="utf-8"), ensure_ascii=False, indent=2)
    json.dump(meta, open(meta_path,"w",encoding="utf-8"), ensure_ascii=False, indent=2)
    # config/meta 内含 REALITY 私钥，只允许 root 读取
    for p in (conf_path, meta_path):
        try: os.chmod(p, 0o600)
        except OSError: pass
def public_ip():
    for url in ("https://api.ip.sb/ip","https://ifconfig.me/ip","https://api.ipify.org"):
        try:
            out = subprocess.run(["curl","-s","--max-time","8",url],capture_output=True,text=True,timeout=10).stdout.strip()
            if out and all(c in "0123456789abcdefABCDEF.:" for c in out): return out
        except Exception: pass
    return ""
def gen_keys():
    out = subprocess.run([xray_bin,"x25519"],capture_output=True,text=True).stdout
    priv = pub = ""
    for line in out.splitlines():
        low = line.lower()
        if "private" in low: priv = line.split(":",1)[-1].strip()
        elif "public" in low or "password" in low: pub = line.split(":",1)[-1].strip()
    return priv, pub
def make_inbound(name, port, uid, sni, priv, short_id):
    return {"tag":name,"port":port,"protocol":"vless",
      "settings":{"clients":[{"id":uid,"flow":"xtls-rprx-vision"}],"decryption":"none"},
      "streamSettings":{"network":"tcp","security":"reality",
        "realitySettings":{"show":False,"dest":f"{sni}:443","xver":0,"serverNames":[sni],"privateKey":priv,"shortIds":[short_id]}},
      "sniffing":{"enabled":True,"destOverride":["http","tls","quic"]}}
def link(meta, ib):
    rs = ib["streamSettings"]["realitySettings"]
    q = urllib.parse.urlencode({"encryption":"none","flow":"xtls-rprx-vision","security":"reality",
      "sni":rs["serverNames"][0],"fp":"chrome","pbk":meta.get("publicKey",""),"sid":rs["shortIds"][0],"type":"tcp"})
    host = meta.get("ip","")
    if ":" in host and not host.startswith("["): host = f"[{host}]"
    return f"vless://{ib['settings']['clients'][0]['id']}@{host}:{ib['port']}?{q}#{urllib.parse.quote(ib['tag'])}"
def create_outbound(cfg):
    print("请选择 outbound 协议：1: freedom（本机 IP 直接出）  2: blackhole（阻断）  3: shadowsocks（手动填中转 IP）")
    proto = {1:"freedom",2:"blackhole"}.get(ask_choice(3,1,3),"shadowsocks")
    existing = [x.get("tag","") for x in cfg["outbounds"]]
    default = "direct" if proto=="freedom" else "blocked" if proto=="blackhole" else "transit"
    n = 1
    while default in existing:
        default = ("transit"+str(n)) if proto=="shadowsocks" else default+str(n); n += 1
    name = ask_name("outbound", existing, default)
    ob = {"tag":name,"protocol":proto,"settings":{}}
    if proto == "shadowsocks":
        addr = ""
        while not addr: addr = input("请输入这个 outbound 的 Shadowsocks 中转 IP/地址（手动设置）：").strip()
        port = ask_port("请输入 Shadowsocks 端口", 8388); method = ask_ss_method(); password = ""
        while not password: password = input("请输入 Shadowsocks 密码：").strip()
        ob["settings"] = {"servers":[{"address":addr,"port":port,"method":method,"password":password}]}
    cfg["outbounds"].append(ob); return name
def show(cfg, meta):
    if not meta.get("ip"): meta["ip"] = public_ip()
    rules = {r["inboundTag"][0]:r["outboundTag"] for r in cfg.get("routing",{}).get("rules",[]) if r.get("inboundTag")}
    lines = [f"全部 VLESS+REALITY 节点（共 {len(cfg['inbounds'])} 个 inbound）服务器 IP：{meta.get('ip','')}"]
    for i, ib in enumerate(cfg["inbounds"],1):
        lines += [f"[{i}] 名字：{ib['tag']}  端口：{ib['port']}  UUID：{ib['settings']['clients'][0]['id']}",
                  f"    SNI：{ib['streamSettings']['realitySettings']['serverNames'][0]}  路由到 outbound：{rules.get(ib['tag'],'(默认)')}",
                  f"    {link(meta, ib)}"]
    lines.append("--- outbounds ---")
    for ob in cfg["outbounds"]:
        srv = (ob.get("settings",{}).get("servers") or [{}])[0]
        extra = f"  {srv.get('address','')}:{srv.get('port','')}" if ob["protocol"]=="shadowsocks" else ""
        lines.append(f"{ob['tag']}  {ob['protocol']}{extra}")
    text = "\n".join(lines); print(text)
    if info_path: open(info_path,"w",encoding="utf-8").write(text+"\n")
if mode == "install":
    log_dir = os.environ.get("XRAY_LOG_DIR","/var/log/xray")
    os.makedirs(log_dir, exist_ok=True)
    cfg = {"log":{"loglevel":"warning","access":f"{log_dir}/access.log","error":f"{log_dir}/error.log"},
           "inbounds":[],"outbounds":[],"routing":{"domainStrategy":"AsIs","rules":[]}}
    meta = load_meta()
    if not meta.get("privateKey"):
        priv, pub = gen_keys()
        if not priv: print("生成 REALITY 密钥失败，请确认 xray 已安装"); sys.exit(1)
        meta.update({"privateKey":priv,"publicKey":pub})
    meta["ip"] = public_ip() or meta.get("ip","")
    while True:
        sni = input("请输入 REALITY 伪装 SNI（借用大站域名，不是你自己的域名，default:www.cloudflare.com）：").strip() or "www.cloudflare.com"
        sni = sni.removeprefix("https://").removeprefix("http://").split("/")[0].split(":")[0]
        if all(c.isalnum() or c in ".-" for c in sni) and "." in sni: break
        print(f"输入错误：「{sni}」不是合法的伪装 SNI，请重新输入")
    meta["sni"] = sni
    short_id = meta.get("shortId") or secrets.token_hex(4); meta["shortId"] = short_id
    count = ask_choice(2,1,20,"请输入 inbound 数量")
    in_names = []; used_ports = []; next_port = 443
    for i in range(count):
        name = ask_name("inbound", in_names, "vless-in" if i==0 else f"vless-in{i}")
        port = ask_port("请输入这个 inbound 的对外端口", next_port, used_ports)
        used_ports.append(port); next_port = port+1
        uid = input("请输入 UUID（留空随机生成）：").strip() or str(uuid.uuid4())
        in_names.append(name)
        cfg["inbounds"].append(make_inbound(name,port,uid,sni,meta["privateKey"],short_id))
        print(f"  {name}  端口 {port}  UUID {uid}")
    if ask_yes_no("是否设置多出口（outbound）？", False):
        out_count = ask_choice(count,1,18,"请输入需要的出口数"); out_names = []
        for i in range(out_count):
            print(f"--- 第 {i+1} 个出口 ---")
            print("请选择出口类型：1: direct（本机 IP 直接出）  2: shadowsocks（手动填中转 IP）")
            if ask_choice(1 if i==0 else 2,1,2) == 1:
                name = ask_name("outbound", out_names, "direct" if i==0 else f"direct{i}")
                cfg["outbounds"].append({"tag":name,"protocol":"freedom","settings":{}})
            else:
                name = ask_name("outbound", out_names, "transit" if i<=1 else f"transit{i-1}")
                addr = ""
                while not addr: addr = input("请输入 Shadowsocks 中转 IP/地址（手动设置）：").strip()
                port = ask_port("请输入 Shadowsocks 端口",8388); method = ask_ss_method(); password = ""
                while not password: password = input("请输入 Shadowsocks 密码：").strip()
                cfg["outbounds"].append({"tag":name,"protocol":"shadowsocks",
                  "settings":{"servers":[{"address":addr,"port":port,"method":method,"password":password}]}})
            out_names.append(name)
        if not any(ob["protocol"]=="freedom" for ob in cfg["outbounds"]):
            cfg["outbounds"].append({"tag":"direct","protocol":"freedom","settings":{}}); out_names.append("direct")
    else:
        cfg["outbounds"].append({"tag":"direct","protocol":"freedom","settings":{}}); out_names = ["direct"]
    cfg["outbounds"].append({"tag":"blocked","protocol":"blackhole","settings":{}})
    for i, name in enumerate(in_names):
        print(f"inbound「{name}」走哪个出口？")
        for idx, ob in enumerate(cfg["outbounds"],1): print(f"{idx}: {ob['tag']}  {ob['protocol']}")
        sel = ask_choice(min(i+1,len(out_names)),1,len(cfg["outbounds"]))
        cfg["routing"]["rules"].append({"type":"field","inboundTag":[name],"outboundTag":cfg["outbounds"][sel-1]["tag"]})
    save(cfg, meta); show(cfg, meta)
elif mode == "show":
    show(load_cfg(), load_meta())
elif mode == "add_inbound":
    cfg, meta = load_cfg(), load_meta()
    if not meta.get("privateKey"): print("尚未安装（没有 REALITY 密钥），请先选菜单 1 安装"); sys.exit(1)
    meta["ip"] = public_ip() or meta.get("ip","")
    existing = [x["tag"] for x in cfg["inbounds"]]; default = "vless-in"; n = 1
    while default in existing: default = f"vless-in{n}"; n += 1
    name = ask_name("inbound", existing, default)
    used_ports = [x["port"] for x in cfg["inbounds"]]
    port = ask_port("请输入这个 inbound 的对外端口", max(used_ports,default=442)+1, used_ports)
    uid = str(uuid.uuid4()); print(f"已随机生成 UUID: {uid}")
    ib = make_inbound(name,port,uid,meta.get("sni","www.cloudflare.com"),meta["privateKey"],meta.get("shortId",secrets.token_hex(4)))
    for idx, ob in enumerate(cfg["outbounds"],1): print(f"{idx}: {ob['tag']}  {ob['protocol']}")
    print(f"{len(cfg['outbounds'])+1}: 新增 outbound（设置 direct / shadowsocks 中转 IP）")
    def_out = next((i+1 for i,ob in enumerate(cfg["outbounds"]) if ob["protocol"]=="freedom"),1)
    sel = ask_choice(def_out,1,len(cfg["outbounds"])+1,"这个 inbound 走哪个出口？输入编号")
    out_tag = create_outbound(cfg) if sel == len(cfg["outbounds"])+1 else cfg["outbounds"][sel-1]["tag"]
    cfg["inbounds"].append(ib)
    cfg["routing"]["rules"].append({"type":"field","inboundTag":[name],"outboundTag":out_tag})
    save(cfg, meta); print(f"新增 inbound「{name}」链接：\n{link(meta, ib)}"); show(cfg, meta)
elif mode == "modify_outbound":
    cfg, meta = load_cfg(), load_meta()
    editable = [ob for ob in cfg["outbounds"] if ob["protocol"] not in ("freedom","blackhole")]
    if not editable: print("没有可修改的 outbound（只有 direct 直接出口和 blocked）"); sys.exit(1)
    for idx, ob in enumerate(editable,1):
        srv = (ob.get("settings",{}).get("servers") or [{}])[0]
        print(f"{idx}: {ob['tag']}  {ob['protocol']}  {srv.get('address','')}:{srv.get('port','')}")
    ob = editable[ask_choice(1,1,len(editable),"修改哪个 outbound？输入编号")-1]
    old_name, srv = ob["tag"], (ob.get("settings",{}).get("servers") or [{}])[0]
    name = ask_name("outbound", [x["tag"] for x in cfg["outbounds"] if x is not ob], old_name)
    addr = input(f"请输入 Shadowsocks 中转 IP/地址（default:{srv.get('address','')}）：").strip() or srv.get("address","")
    port = ask_port("请输入 Shadowsocks 端口", srv.get("port",8388))
    method = ask_ss_method(srv.get("method",""))
    password = input("请输入 Shadowsocks 密码（留空保持不变）：").strip() or srv.get("password","")
    ob["tag"] = name
    ob["settings"] = {"servers":[{"address":addr,"port":port,"method":method,"password":password}]}
    if name != old_name:
        for r in cfg["routing"]["rules"]:
            if r.get("outboundTag") == old_name: r["outboundTag"] = name
    save(cfg, meta); print(f"outbound「{name}」已修改")
PYEOF
    EDIT_MODE="$mode" XRAY_CONF="$xray_conf" XRAY_META="$xray_meta" XRAY_BIN="$xray_bin" INFO_FILE="$xray_info_file" XRAY_LOG_DIR="$xray_log_dir" python3 "$tmp_py"
    rc=$?; rm -f "$tmp_py"; return $rc
}
install_xray() {
    is_root; dependency_install
    mkdir -p "$xray_conf_dir" "$xray_log_dir"
    if [[ ! -x $xray_bin || ! -f $xray_systemd_file ]]; then xray_install; fi
    run_editor install || { echo -e "${Error} 配置生成失败，未重启 Xray"; exit 1; }
    systemctl enable xray 2>/dev/null
    restart_xray
    echo -e "${OK} ${GreenBG} Xray VLESS+REALITY 安装成功（无域名）${Font}"
    echo -e "请确认服务器防火墙/安全组已放行上面每个 inbound 的 TCP 端口"
}
menu() {
    echo -e "——————————————————————————————————————————————————————————————————"
    echo -e "${Green}Xray VLESS+REALITY 无域名一键脚本${Font}  版本：${shell_version}（master5）"
    echo -e "——————————————————————————————————————————————————————————————————"
    echo -e "${Green}1.${Font}  安装 Xray（多 inbound / outbound）"
    echo -e "${Green}10.${Font} 查看配置信息（全部 VLESS 链接）"
    echo -e "${Green}20.${Font} 随时添加 inbound（UUID 随机，可当场新建 outbound，自动重启）"
    echo -e "${Green}21.${Font} 修改 outbound 配置（改完自动重启 Xray 生效）"
    echo -e "${Green}22.${Font} 启动 Xray"
    echo -e "${Green}23.${Font} 停止 Xray"
    echo -e "${Green}24.${Font} 重启 Xray"
    echo -e "${Green}0.${Font}  退出脚本"
    echo -e "——————————————————————————————————————————————————————————————————"
    while true; do
        read -r -p "请输入数字：" num
        case "$num" in
        1) install_xray; break ;;
        10) run_editor show; break ;;
        20) is_root; dependency_install; run_editor add_inbound && restart_xray; break ;;
        21) is_root; dependency_install; run_editor modify_outbound && restart_xray; break ;;
        22) systemctl start xray; judge "Xray 启动"; break ;;
        23) systemctl stop xray; judge "Xray 停止"; break ;;
        24) restart_xray; break ;;
        0) exit 0 ;;
        *) echo -e "${Error} 输入错误：「${num}」不是菜单编号，请重新输入" ;;
        esac
    done
}
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then menu; fi
