#!/bin/bash

#====================================================
#	System Request:Debian 9+/Ubuntu 18.04+/Centos 7+
#	Author:	wulabing
#	Dscription: V2ray ws+tls onekey Management
#	Version: 1.0
#	email:admin@wulabing.com
#	Official document: www.v2ray.com
#====================================================

# ============================================================
# [二改说明 1.4.8.0] 本次改动与修复总览（代码内以 [改]/[修复] 标记，可 grep 查找）
# [改] 多 inbound / 多 outbound：安装时逐个输入名字(tag)、路径、端口；
#      inbound 默认 VMess，outbound 逐个手动填 Shadowsocks 中转 IP
#      (默认名 transit/transit1/...，最后一个默认 direct)，路由默认按顺序对应。
# [改] 一台机器多出口：所有 ws inbound 只监听本机 127.0.0.1（Nginx 转发进来，
#      不是连别的 v2ray）；出口由 outbound 决定，direct=本机 IP 直接出，
#      transit=Shadowsocks 中转 IP。不设置多出口时走原版逻辑：默认 direct 直接出。
# [改] 菜单 20/21 安装后随时添加 inbound/outbound：UUID 随机、生成新链接、
#      同步 Nginx location，添加后先重启 Nginx 再重启 V2Ray。
# [修复] DNS 识别：原版只查一个 IP 硬比，双栈/IPv6写法不同/查询失败都会误判；
#      改为 DoH 分查 A/AAAA + 本机 v4/v6 多源获取 + IPv6 规范化比较。
# [修复] 安装/自更新原来拉 wulabing 原仓库，会覆盖二改；改为拉 akira-chan/ws-tls master4，
#      V2Ray 配置改为脚本内生成，不再下载外部 config.json。
# [修复] 多 inbound 时原版 sed 全量改 port/path/id 与 Nginx location/proxy_pass，
#      会把多个 inbound 改成同一端口/路径；改为按名字定向修改并同步 Nginx。
# [修复] 菜单伪装路径标 18 号实际 case 是 19 号；Nginx IPv6 listen 少 ssl；
#      手动多 inbound 时 Nginx location 容易漏写，生成时逐个同步。
# [修复] 模拟安装发现的报错行：rm apt 锁文件不存在、删临时目录 getcwd、
#      chown root.root 警告，均已修复。
# ============================================================

PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:~/bin
export PATH

cd "$(
    cd "$(dirname "$0")" || exit
    pwd
)" || exit

#fonts color
Green="\033[32m"
Red="\033[31m"
# Yellow="\033[33m"
GreenBG="\033[42;37m"
RedBG="\033[41;37m"
Font="\033[0m"

#notification information
# Info="${Green}[信息]${Font}"
OK="${Green}[OK]${Font}"
Error="${Red}[错误]${Font}"

# 版本
shell_version="2.0.0.0"
shell_mode="None"
# [修复] 原版 github_branch="master" 且下载地址指向 wulabing 原仓库，二改配置不生效且自更新会覆盖二改
github_branch="master4"
github_repo="akira-chan/ws-tls"
mode_file="/usr/local/ws_tls_mode"
alterID="0"
# 多 inbound / outbound 配置（安装时逐个输入名字）
# [改] 多 inbound/outbound 的数据都存这些数组：名字(tag)/协议/端口/路径/密钥/加密/路由目标/alterId
declare -a in_names=() in_protocols=() in_ports=() in_paths=() in_secrets=() in_methods=() in_outbound_tags=() in_alter_ids=()
declare -a out_names=() out_protocols=() out_addresses=() out_ports=() out_methods=() out_passwords=()
version_cmp="/tmp/version_cmp.tmp"
v2ray_conf_dir="/etc/v2ray"
nginx_conf_dir="/etc/nginx/conf/conf.d"
v2ray_conf="${v2ray_conf_dir}/config.json"
nginx_conf="${nginx_conf_dir}/v2ray.conf"
nginx_dir="/etc/nginx"
web_dir="/home/wwwroot"
nginx_openssl_src="/usr/local/src"
v2ray_bin_dir_old="/usr/bin/v2ray"
v2ray_bin_dir="/usr/local/bin/v2ray"
v2ctl_bin_dir="/usr/local/bin/v2ctl"
v2ray_info_file="$HOME/v2ray_info.inf"
v2ray_qr_config_file="/usr/local/vmess_qr.json"
nginx_systemd_file="/etc/systemd/system/nginx.service"
v2ray_systemd_file="/etc/systemd/system/v2ray.service"
v2ray_access_log="/var/log/v2ray/access.log"
v2ray_error_log="/var/log/v2ray/error.log"
amce_sh_file="/root/.acme.sh/acme.sh"
ssl_update_file="/usr/bin/ssl_update.sh"
nginx_version="1.20.1"
openssl_version="1.1.1k"
jemalloc_version="5.2.1"
old_config_status="off"
# v2ray_plugin_version="$(wget -qO- "https://github.com/shadowsocks/v2ray-plugin/tags" | grep -E "/shadowsocks/v2ray-plugin/releases/tag/" | head -1 | sed -r 's/.*tag\/v(.+)\">.*/\1/')"

#移动旧版本配置信息 对小于 1.1.0 版本适配
[[ -f "/etc/v2ray/vmess_qr.json" ]] && mv /etc/v2ray/vmess_qr.json $v2ray_qr_config_file

#简易随机数
random_num=$((RANDOM%12+4))
#生成伪装路径
camouflage="/$(head -n 10 /dev/urandom | md5sum | head -c ${random_num})/"

THREAD=$(grep 'processor' /proc/cpuinfo | sort -u | wc -l)

source '/etc/os-release'

#从VERSION中提取发行版系统的英文名称，为了在debian/ubuntu下添加相对应的Nginx apt源
VERSION=$(echo "${VERSION}" | awk -F "[()]" '{print $2}')

check_system() {
    if [[ "${ID}" == "centos" && ${VERSION_ID} -ge 7 ]]; then
        echo -e "${OK} ${GreenBG} 当前系统为 Centos ${VERSION_ID} ${VERSION} ${Font}"
        INS="yum"
    elif [[ "${ID}" == "debian" && ${VERSION_ID} -ge 8 ]]; then
        echo -e "${OK} ${GreenBG} 当前系统为 Debian ${VERSION_ID} ${VERSION} ${Font}"
        INS="apt"
        $INS update
        ## 添加 Nginx apt源
    elif [[ "${ID}" == "ubuntu" && $(echo "${VERSION_ID}" | cut -d '.' -f1) -ge 16 ]]; then
        echo -e "${OK} ${GreenBG} 当前系统为 Ubuntu ${VERSION_ID} ${UBUNTU_CODENAME} ${Font}"
        INS="apt"
        # [修复] 原版 rm 锁文件，文件不存在时报错；改 rm -f
        rm -f /var/lib/dpkg/lock
        dpkg --configure -a
        rm -f /var/lib/apt/lists/lock
        rm -f /var/cache/apt/archives/lock
        $INS update
    else
        echo -e "${Error} ${RedBG} 当前系统为 ${ID} ${VERSION_ID} 不在支持的系统列表内，安装中断 ${Font}"
        exit 1
    fi

    $INS install dbus

    systemctl stop firewalld
    systemctl disable firewalld
    echo -e "${OK} ${GreenBG} firewalld 已关闭 ${Font}"

    systemctl stop ufw
    systemctl disable ufw
    echo -e "${OK} ${GreenBG} ufw 已关闭 ${Font}"
}

is_root() {
    if [ 0 == $UID ]; then
        echo -e "${OK} ${GreenBG} 当前用户是root用户，进入安装流程 ${Font}"
        sleep 3
    else
        echo -e "${Error} ${RedBG} 当前用户不是root用户，请切换到root用户后重新执行脚本 ${Font}"
        exit 1
    fi
}

judge() {
    if [[ 0 -eq $? ]]; then
        echo -e "${OK} ${GreenBG} $1 完成 ${Font}"
        sleep 1
    else
        echo -e "${Error} ${RedBG} $1 失败${Font}"
        exit 1
    fi
}

chrony_install() {
    ${INS} -y install chrony
    judge "安装 chrony 时间同步服务 "

    timedatectl set-ntp true

    if [[ "${ID}" == "centos" ]]; then
        systemctl enable chronyd && systemctl restart chronyd
    else
        systemctl enable chrony && systemctl restart chrony
    fi

    judge "chronyd 启动 "

    timedatectl set-timezone Asia/Shanghai

    echo -e "${OK} ${GreenBG} 等待时间同步 ${Font}"
    sleep 10

    chronyc sourcestats -v
    chronyc tracking -v
    date
    read -rp "请确认时间是否准确,误差范围±3分钟(Y/N): " chrony_install
    [[ -z ${chrony_install} ]] && chrony_install="Y"
    case $chrony_install in
    [yY][eE][sS] | [yY])
        echo -e "${GreenBG} 继续安装 ${Font}"
        sleep 2
        ;;
    *)
        echo -e "${RedBG} 安装终止 ${Font}"
        exit 2
        ;;
    esac
}

dependency_install() {
    ${INS} install wget git lsof -y

    if [[ "${ID}" == "centos" ]]; then
        ${INS} -y install crontabs
    else
        ${INS} -y install cron
    fi
    judge "安装 crontab"

    if [[ "${ID}" == "centos" ]]; then
        touch /var/spool/cron/root && chmod 600 /var/spool/cron/root
        systemctl start crond && systemctl enable crond
    else
        touch /var/spool/cron/crontabs/root && chmod 600 /var/spool/cron/crontabs/root
        systemctl start cron && systemctl enable cron

    fi
    judge "crontab 自启动配置 "

    ${INS} -y install bc
    judge "安装 bc"

    ${INS} -y install unzip
    judge "安装 unzip"

    ${INS} -y install qrencode
    judge "安装 qrencode"

    ${INS} -y install curl
    judge "安装 curl"

    # [改] 新增依赖 python3：菜单按名字改/添加 inbound、outbound 时用它安全改 JSON
    ${INS} -y install python3
    judge "安装 python3"

    if [[ "${ID}" == "centos" ]]; then
        ${INS} -y groupinstall "Development tools"
    else
        ${INS} -y install build-essential
    fi
    judge "编译工具包 安装"

    if [[ "${ID}" == "centos" ]]; then
        ${INS} -y install pcre pcre-devel zlib-devel epel-release
    else
        ${INS} -y install libpcre3 libpcre3-dev zlib1g-dev dbus
    fi

    #    ${INS} -y install rng-tools
    #    judge "rng-tools 安装"

    ${INS} -y install haveged
    #    judge "haveged 安装"

    #    sed -i -r '/^HRNGDEVICE/d;/#HRNGDEVICE=\/dev\/null/a HRNGDEVICE=/dev/urandom' /etc/default/rng-tools

    if [[ "${ID}" == "centos" ]]; then
        #       systemctl start rngd && systemctl enable rngd
        #       judge "rng-tools 启动"
        systemctl start haveged && systemctl enable haveged
        #       judge "haveged 启动"
    else
        #       systemctl start rng-tools && systemctl enable rng-tools
        #       judge "rng-tools 启动"
        systemctl start haveged && systemctl enable haveged
        #       judge "haveged 启动"
    fi

    mkdir -p /usr/local/bin >/dev/null 2>&1
}

basic_optimization() {
    # 最大文件打开数
    sed -i '/^\*\ *soft\ *nofile\ *[[:digit:]]*/d' /etc/security/limits.conf
    sed -i '/^\*\ *hard\ *nofile\ *[[:digit:]]*/d' /etc/security/limits.conf
    echo '* soft nofile 65536' >>/etc/security/limits.conf
    echo '* hard nofile 65536' >>/etc/security/limits.conf

    # 关闭 Selinux
    if [[ "${ID}" == "centos" ]]; then
        sed -i 's/^SELINUX=.*/SELINUX=disabled/' /etc/selinux/config
        setenforce 0
    fi

}


# [改] 以下整段为新增：多 inbound/outbound 输入、配置生成、Nginx 同步、菜单编辑器
# ================= 多 inbound / outbound =================
# [改] 名字可中文，写入 JSON 前转义，避免名字含特殊字符把 config.json 写坏
json_escape() {
    local str=$1
    str=${str//\\/\\\\}
    str=${str//\"/\\\"}
    str=${str//$'\n'/\\n}
    str=${str//$'\r'/\\r}
    str=${str//$'\t'/\\t}
    printf '%s' "$str"
}

url_encode() {
    local str=$1 i c
    for ((i = 0; i < ${#str}; i++)); do
        c=${str:i:1}
        case $c in
        [a-zA-Z0-9.~_-]) printf '%s' "$c" ;;
        *) printf '%%%02X' "'$c" ;;
        esac
    done
}

random_password() {
    head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24
    echo
}

random_path() {
    echo "/$(head -n 10 /dev/urandom | md5sum | head -c 8)/"
}

is_port() {
    [[ $1 =~ ^[0-9]+$ ]] && ((10#$1 >= 1 && 10#$1 <= 65535))
}

valid_name() {
    # [修复] 名字不能是纯数字，避免把选类型的编号误填进名字框（如 outbound 名字变成 "2"）
    [[ -n $1 && $1 != *\"* && $1 != *\\* && ${#1} -le 64 && ! $1 =~ ^[0-9]+$ ]]
}

in_name_exists() {
    local n
    for n in "${in_names[@]}"; do [[ $n == "$1" ]] && return 0; done
    return 1
}

out_name_exists() {
    local n
    for n in "${out_names[@]}"; do [[ $n == "$1" ]] && return 0; done
    return 1
}

in_path_exists() {
    local n
    for n in "${in_paths[@]}"; do [[ $n == "$1" ]] && return 0; done
    return 1
}

in_port_exists() {
    local n
    for n in "${in_ports[@]}"; do [[ $n == "$1" ]] && return 0; done
    return 1
}

# 结果放在 REPLY_PATH，失败返回 1
normalize_path() {
    local p=$1
    p=${p//[[:space:]]/}
    [[ $p != /* ]] && p="/$p"
    [[ $p != */ ]] && p="$p/"
    if [[ $p == "/" || $p == *"//"* || ! $p =~ ^/[A-Za-z0-9._~/-]+/$ ]]; then
        return 1
    fi
    REPLY_PATH=$p
}

random_internal_port() {
    local p
    while true; do
        p=$((RANDOM % 50000 + 10000))
        if ! in_port_exists "$p" && [[ $p != "${port:-}" ]]; then
            REPLY_PORT=$p
            return 0
        fi
    done
}

# [修复] 编号选择输错检测：非数字/超出范围时报错并返回重新输入，不再静默用默认值
# 用法 ask_choice 默认编号 最小编号 最大编号，结果放在 REPLY_CHOICE
ask_choice() {
    local def=$1 min=$2 max=$3 input
    while true; do
        read -rp "请输入编号（default:$def）：" input
        input=${input:-$def}
        if [[ $input =~ ^[0-9]+$ ]] && ((input >= min && input <= max)); then
            REPLY_CHOICE=$input
            return 0
        fi
        echo -e "${RedBG} 输入错误：「$input」不是 $min-$max 的编号，请重新输入 ${Font}"
    done
}

# 结果放在 REPLY_METHOD
# [改] SS 加密选择，$1 是默认编号，添加多个中转 IP 时沿用上一个的选择
choose_ss_method() {
    local choice def=${1:-1}
    echo "请选择 Shadowsocks 加密方式："
    echo "1: aes-256-gcm"
    echo "2: aes-128-gcm"
    echo "3: chacha20-ietf-poly1305"
    echo "4: chacha20-poly1305"
    echo "5: none"
    ask_choice "$def" 1 5
    choice=$REPLY_CHOICE
    case $choice in
    2) REPLY_METHOD="aes-128-gcm" ;;
    3) REPLY_METHOD="chacha20-ietf-poly1305" ;;
    4) REPLY_METHOD="chacha20-poly1305" ;;
    5) REPLY_METHOD="none" ;;
    *) REPLY_METHOD="aes-256-gcm" ;;
    esac
}

first_vmess_index() {
    local i
    FIRST_VMESS=-1
    for ((i = 0; i < ${#in_protocols[@]}; i++)); do
        if [[ ${in_protocols[$i]} == "vmess" ]]; then
            FIRST_VMESS=$i
            return 0
        fi
    done
}

sync_legacy_vars() {
    if [[ ${#in_names[@]} -gt 0 ]]; then
        PORT=${in_ports[0]}
        camouflage=${in_paths[0]}
    fi
    first_vmess_index
    if [[ $FIRST_VMESS -ge 0 ]]; then
        UUID=${in_secrets[$FIRST_VMESS]}
        camouflage=${in_paths[$FIRST_VMESS]}
        PORT=${in_ports[$FIRST_VMESS]}
        alterID=${in_alter_ids[$FIRST_VMESS]:-0}
    fi
}

ss_method_index() {
    case $1 in
    aes-128-gcm) echo 2 ;;
    chacha20-ietf-poly1305) echo 3 ;;
    chacha20-poly1305) echo 4 ;;
    none) echo 5 ;;
    *) echo 1 ;;
    esac
}

# [改] 读取旧配置/未走多配置输入时，补齐单 VMess + direct/blocked，保证生成函数可用
# [修复] 读取旧配置时识别全部 inbound/outbound/路由，不只第一条直连 VMess
load_old_multi_config() {
    [[ -f $v2ray_conf ]] || return 1
    command -v python3 >/dev/null 2>&1 || return 1
    local out line kind
    out=$(V2RAY_CONF="$v2ray_conf" python3 - <<'PYEOF'
import base64, json, os
cfg = json.load(open(os.environ["V2RAY_CONF"], encoding="utf-8"))
inbounds = cfg.get("inbounds") or ([cfg["inbound"]] if "inbound" in cfg else [])
outbounds = cfg.get("outbounds") or ([cfg["outbound"]] if "outbound" in cfg else [])
rules = cfg.get("routing", {}).get("rules", [])
def enc(x):
    return base64.b64encode(str(x).encode()).decode()
for ob in outbounds:
    proto = ob.get("protocol", "")
    srv = (ob.get("settings", {}).get("servers") or [{}])[0]
    print("|".join(["OUT", enc(ob.get("tag", "")), enc(proto),
                     enc(srv.get("address", "")), enc(srv.get("port", "")),
                     enc(srv.get("method", "")), enc(srv.get("password", ""))]))
for ib in inbounds:
    proto = ib.get("protocol", "")
    ss = ib.get("streamSettings", {})
    path = (ss.get("wsSettings") or ss.get("httpSettings") or {}).get("path", "")
    clients = ib.get("settings", {}).get("clients") or [{}]
    secret = clients[0].get("id", "") if proto == "vmess" else ib.get("settings", {}).get("password", "")
    method = ib.get("settings", {}).get("method", "")
    alter = clients[0].get("alterId", 0) if proto == "vmess" else 0
    out_tag = ""
    for r in rules:
        if ib.get("tag", "") in r.get("inboundTag", []):
            out_tag = r.get("outboundTag", ""); break
    if not out_tag and outbounds:
        out_tag = outbounds[0].get("tag", "")
    print("|".join(["IN", enc(ib.get("tag", "")), enc(proto), enc(ib.get("port", "")),
                     enc(path), enc(secret), enc(method), enc(alter), enc(out_tag)]))
PYEOF
) || return 1
    [[ -n $out ]] || return 1
    in_names=(); in_protocols=(); in_ports=(); in_paths=(); in_secrets=(); in_methods=(); in_alter_ids=(); in_outbound_tags=()
    out_names=(); out_protocols=(); out_addresses=(); out_ports=(); out_methods=(); out_passwords=()
    local f1 f2 f3 f4 f5 f6 f7 f8
    while IFS='|' read -r kind f1 f2 f3 f4 f5 f6 f7 f8; do
        if [[ $kind == "OUT" ]]; then
            out_names+=("$(echo "$f1" | base64 -d)")
            out_protocols+=("$(echo "$f2" | base64 -d)")
            out_addresses+=("$(echo "$f3" | base64 -d)")
            out_ports+=("$(echo "$f4" | base64 -d)")
            out_methods+=("$(echo "$f5" | base64 -d)")
            out_passwords+=("$(echo "$f6" | base64 -d)")
        elif [[ $kind == "IN" ]]; then
            in_names+=("$(echo "$f1" | base64 -d)")
            in_protocols+=("$(echo "$f2" | base64 -d)")
            in_ports+=("$(echo "$f3" | base64 -d)")
            in_paths+=("$(echo "$f4" | base64 -d)")
            in_secrets+=("$(echo "$f5" | base64 -d)")
            in_methods+=("$(echo "$f6" | base64 -d)")
            in_alter_ids+=("$(echo "$f7" | base64 -d)")
            in_outbound_tags+=("$(echo "$f8" | base64 -d)")
        fi
    done <<<"$out"
    [[ ${#in_names[@]} -gt 0 && ${#out_names[@]} -gt 0 ]] || return 1
    echo -e "${OK} ${GreenBG} 已读取旧配置：${#in_names[@]} 个 inbound、${#out_names[@]} 个 outbound ${Font}"
    sync_legacy_vars
    return 0
}
ensure_default_multi_config() {
    if [[ ${#in_names[@]} -gt 0 && ${#out_names[@]} -gt 0 ]]; then
        sync_legacy_vars
        return 0
    fi
    # [修复] 读取旧配置先识别全部 inbound/outbound，识别不到才走单条默认
    if [[ "on" == "$old_config_status" ]] && load_old_multi_config; then
        return 0
    fi
    if [[ "on" == "$old_config_status" && -f $v2ray_qr_config_file ]]; then
        camouflage="$(info_extraction '\"path\"')"
        UUID="$(info_extraction '\"id\"')"
        port="$(info_extraction '\"port\"')"
    fi
    [[ -z ${camouflage:-} ]] && camouflage=$(random_path)
    [[ -z ${UUID:-} ]] && UUID=$(cat /proc/sys/kernel/random/uuid)
    [[ -z ${port:-} ]] && port=443
    in_names=("vmess-in")
    in_protocols=("vmess")
    if [[ "$shell_mode" == "h2" ]]; then
        in_ports=("$port")
    else
        random_internal_port
        in_ports=("$REPLY_PORT")
    fi
    in_paths=("$camouflage")
    in_secrets=("$UUID")
    in_methods=("")
    in_alter_ids=("${alterID:-0}")
    in_outbound_tags=("direct")
    out_names=("direct" "blocked")
    out_protocols=("freedom" "blackhole")
    out_addresses=("" "")
    out_ports=("" "")
    out_methods=("" "")
    out_passwords=("" "")
    sync_legacy_vars
}

# 安装时逐个输入：每个 inbound / outbound 都有名字输入框，
# inbound 支持 vmess / shadowsocks，outbound 支持 freedom / blackhole / shadowsocks，
# 最后逐个 inbound 选择走哪个 outbound（按名字对应 routing）。
# [改] 安装时逐个输入多 inbound/outbound（每个都有名字输入框），见函数内注释
multi_config_input() {
    local in_count out_count i j choice name def_name path_input secret method addr oport confirm default_out
    while true; do
        in_names=(); in_protocols=(); in_ports=(); in_paths=(); in_secrets=(); in_methods=(); in_outbound_tags=(); in_alter_ids=()
        out_names=(); out_protocols=(); out_addresses=(); out_ports=(); out_methods=(); out_passwords=()

        echo -e "${GreenBG} 多 inbound / outbound 配置 ${Font}"
        echo "每个 inbound / outbound 都要起一个名字（tag），可中文，留空用默认名；名字不能重复。"
        while true; do
            read -rp "请输入 inbound 数量（default:2，1-20）：" in_count
            in_count=${in_count:-2}
            [[ $in_count =~ ^[0-9]+$ ]] && ((in_count >= 1 && in_count <= 20)) && break
            echo -e "${RedBG} 数量请输入 1-20 的数字 ${Font}"
        done
        while true; do
            read -rp "请输入 VMess alterId（default:0，旧客户端兼容可填手动配置里的数值如 237）：" alterID
            alterID=${alterID:-0}
            [[ $alterID =~ ^[0-9]+$ ]] && ((alterID <= 65535)) && break
            echo -e "${RedBG} alterId 请输入 0-65535 的数字 ${Font}"
        done

        for ((i = 1; i <= in_count; i++)); do
            echo -e "\n--- inbound $i/$in_count ---"
            echo "请选择 inbound 协议：1: vmess  2: shadowsocks"
            ask_choice 1 1 2
            choice=$REPLY_CHOICE
            local proto="vmess"
            [[ $choice == "2" ]] && proto="shadowsocks"
            if [[ $proto == "vmess" ]]; then def_name="vmess-in"; else def_name="ss-in"; fi
            in_name_exists "$def_name" && def_name="${def_name}-$i"
            while true; do
                read -rp "请输入这个 inbound 的名字/tag（default:$def_name）：" name
                name=${name:-$def_name}
                if valid_name "$name" && ! in_name_exists "$name"; then break; fi
                echo -e "${RedBG} 名字为空、纯数字、含引号/反斜杠或与已有 inbound 重复，请重新输入（留空用默认名） ${Font}"
            done
            while true; do
                local def_path
                def_path=$(random_path)
                read -rp "请输入伪装路径（default:$def_path）：" path_input
                path_input=${path_input:-$def_path}
                if normalize_path "$path_input" && ! in_path_exists "$REPLY_PATH"; then break; fi
                echo -e "${RedBG} 路径不合法或与已有 inbound 重复，请重新输入 ${Font}"
            done
            local iport
            if [[ "$shell_mode" == "h2" ]]; then
                local def_port=$((port + i - 1))
                while true; do
                    read -rp "请输入这个 inbound 的对外端口（default:$def_port）：" iport
                    iport=${iport:-$def_port}
                    if is_port "$iport" && [[ $iport != "80" ]] && ! in_port_exists "$iport"; then break; fi
                    echo -e "${RedBG} 端口不合法、为 80 或与已有 inbound 重复 ${Font}"
                done
            else
                local def_port
                if [[ $i -gt 1 ]]; then
                    def_port=$((${in_ports[$((i - 2))]} + 1))
                    while in_port_exists "$def_port" || [[ $def_port == "$port" ]]; do def_port=$((def_port + 1)); done
                else
                    random_internal_port
                    def_port=$REPLY_PORT
                fi
                while true; do
                    read -rp "请输入内部端口（Nginx 转发用，default:随机 $def_port）：" iport
                    iport=${iport:-$def_port}
                    if is_port "$iport" && [[ $iport != "80" && $iport != "$port" ]] && ! in_port_exists "$iport"; then break; fi
                    echo -e "${RedBG} 端口不合法或与已有 inbound / 对外端口重复 ${Font}"
                done
            fi
            method=""
            if [[ $proto == "vmess" ]]; then
                local def_uuid
                def_uuid=$(cat /proc/sys/kernel/random/uuid)
                while true; do
                    read -rp "请输入 UUID（default:随机生成 $def_uuid）：" secret
                    secret=${secret:-$def_uuid}
                    [[ $secret =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] && break
                    echo -e "${RedBG} UUID 格式不正确 ${Font}"
                done
            else
                choose_ss_method
                method=$REPLY_METHOD
                local def_pass
                def_pass=$(random_password)
                read -rp "请输入 Shadowsocks 密码（default:随机生成 $def_pass）：" secret
                secret=${secret:-$def_pass}
            fi
            in_names+=("$name"); in_protocols+=("$proto"); in_ports+=("$iport")
            in_paths+=("$REPLY_PATH"); in_secrets+=("$secret"); in_methods+=("$method"); in_alter_ids+=("$alterID")
            in_outbound_tags+=("")
        done

        # [改] 出口设置：不设置多出口 = 原版逻辑，默认 direct 本机 IP 直接出，不需要 SS 出口
        local use_multi_exit
        echo -e "\n--- 出口设置 ---"
        echo "默认出口 direct：直接用这台机器的 IP 出，不需要 Shadowsocks 出口。"
        while true; do
            read -rp "是否设置多出口（每个出口可选 direct 本机 IP 或 Shadowsocks 中转 IP）？[y/N]（default:N 直接出）：" use_multi_exit
            [[ -z $use_multi_exit || $use_multi_exit =~ ^[yYnN]$ ]] && break
            echo -e "${RedBG} 输入错误：「$use_multi_exit」不是 y 或 n，请重新输入 ${Font}"
        done
        if [[ ! $use_multi_exit =~ ^[yY] ]]; then
            out_names=("direct" "blocked")
            out_protocols=("freedom" "blackhole")
            out_addresses=("" ""); out_ports=("" ""); out_methods=("" ""); out_passwords=("" "")
            for ((i = 0; i < ${#in_names[@]}; i++)); do
                in_outbound_tags[$i]="direct"
            done
            echo "已设置默认出口：direct（本机 IP 直接出），全部 inbound 都走 direct。"
        else
            # [改] 每个出口逐个选类型：1=direct 本机 IP 直接出，2=Shadowsocks 中转 IP
            local exit_count direct_count=0 transit_count=0 has_direct=0
            while true; do
                read -rp "请输入需要的出口数（default:$in_count，1-18）：" exit_count
                exit_count=${exit_count:-$in_count}
                [[ $exit_count =~ ^[0-9]+$ ]] && ((exit_count >= 1 && exit_count <= 18)) && break
                echo -e "${RedBG} 数量请输入 1-18 的数字 ${Font}"
            done
            local last_ss_port=8388 last_ss_method="aes-256-gcm" last_ss_password=""
            for ((j = 1; j <= exit_count; j++)); do
                echo -e "\n--- 第 $j 个出口 / 共 $exit_count 个 ---"
                # 第一个出口默认 direct 本机 IP，后面的默认 Shadowsocks 中转，都可改选
                if [[ $j -eq 1 ]]; then choice=1; else choice=2; fi
                echo "请选择这个出口的类型：1: direct（本机 IP 直接出）  2: shadowsocks（手动填中转 IP）"
                ask_choice "$choice" 1 2
                choice=$REPLY_CHOICE
                local oproto="freedom"
                [[ $choice == "2" ]] && oproto="shadowsocks"
                if [[ $oproto == "freedom" ]]; then
                    direct_count=$((direct_count + 1)); has_direct=1
                    if [[ $direct_count -eq 1 ]]; then def_name="direct"; else def_name="direct$((direct_count - 1))"; fi
                else
                    transit_count=$((transit_count + 1))
                    if [[ $transit_count -eq 1 ]]; then def_name="transit"; else def_name="transit$((transit_count - 1))"; fi
                fi
                out_name_exists "$def_name" && def_name="${def_name}-$j"
                while true; do
                    read -rp "请输入这个出口的名字/tag（default:$def_name）：" name
                    name=${name:-$def_name}
                    if valid_name "$name" && ! out_name_exists "$name"; then break; fi
                    echo -e "${RedBG} 名字为空、纯数字、含引号/反斜杠或与已有 outbound 重复，请重新输入（留空用默认名） ${Font}"
                done
                addr=""; oport=""; method=""; secret=""
                if [[ $oproto == "shadowsocks" ]]; then
                    while [[ -z $addr ]]; do
                        read -rp "请输入这个出口的 Shadowsocks 中转 IP/地址（手动设置）：" addr
                    done
                    while true; do
                        read -rp "请输入 Shadowsocks 端口（default:$last_ss_port）：" oport
                        oport=${oport:-$last_ss_port}
                        is_port "$oport" && break
                        echo -e "${RedBG} 端口不合法 ${Font}"
                    done
                    choose_ss_method "$(ss_method_index "$last_ss_method")"
                    method=$REPLY_METHOD
                    if [[ -n $last_ss_password ]]; then
                        read -rp "请输入 Shadowsocks 密码（留空沿用上一个出口的密码）：" secret
                        secret=${secret:-$last_ss_password}
                    else
                        while [[ -z $secret ]]; do
                            read -rp "请输入 Shadowsocks 密码：" secret
                        done
                    fi
                    last_ss_port=$oport; last_ss_method=$method; last_ss_password=$secret
                else
                    echo "出口「$name」= direct，直接用这台机器的 IP 出。"
                fi
                out_names+=("$name"); out_protocols+=("$oproto"); out_addresses+=("$addr")
                out_ports+=("$oport"); out_methods+=("$method"); out_passwords+=("$secret")
            done
            # 一个 direct 都没选时，末尾补一个 direct，保证本机 IP 出口始终可选；blocked 始终保留
            if [[ $has_direct -eq 0 ]]; then
                out_names+=("direct"); out_protocols+=("freedom")
                out_addresses+=(""); out_ports+=(""); out_methods+=(""); out_passwords+=("")
            fi
            out_names+=("blocked"); out_protocols+=("blackhole")
            out_addresses+=(""); out_ports+=(""); out_methods+=(""); out_passwords+=("")

            echo -e "\n--- 路由：每个 inbound 走哪个出口 ---"
            for ((i = 0; i < ${#in_names[@]}; i++)); do
                # 默认按顺序对应出口（第 1 个 inbound 走第 1 个出口），超出则走第一个 direct
                if [[ $i -lt $exit_count ]]; then default_out=$((i + 1));
                else
                    default_out=1
                    for ((j = 0; j < ${#out_protocols[@]}; j++)); do
                        [[ ${out_protocols[$j]} == "freedom" ]] && { default_out=$((j + 1)); break; }
                    done
                fi
                for ((j = 0; j < ${#out_names[@]}; j++)); do
                    local out_label="${out_protocols[$j]}"
                    [[ ${out_protocols[$j]} == "freedom" ]] && out_label="freedom，本机 IP 直接出"
                    [[ ${out_protocols[$j]} == "shadowsocks" ]] && out_label="shadowsocks 中转 ${out_addresses[$j]}"
                    echo "  $((j + 1)): ${out_names[$j]}（$out_label）"
                done
                while true; do
                    read -rp "inbound「${in_names[$i]}」走哪个出口？请输入编号（default:$default_out）：" choice
                    choice=${choice:-$default_out}
                    if [[ $choice =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= ${#out_names[@]})); then break; fi
                    echo -e "${RedBG} 编号超出范围 ${Font}"
                done
                in_outbound_tags[$i]=${out_names[$((choice - 1))]}
            done
        fi

        echo -e "\n${GreenBG} 配置汇总 ${Font}"
        for ((i = 0; i < ${#in_names[@]}; i++)); do
            echo "inbound : ${in_names[$i]}  ${in_protocols[$i]}  路径 ${in_paths[$i]}  端口 ${in_ports[$i]}  -> outbound ${in_outbound_tags[$i]}"
        done
        for ((j = 0; j < ${#out_names[@]}; j++)); do
            if [[ ${out_protocols[$j]} == "shadowsocks" ]]; then
                echo "outbound: ${out_names[$j]}  shadowsocks  ${out_addresses[$j]}:${out_ports[$j]}  ${out_methods[$j]}"
            else
                echo "outbound: ${out_names[$j]}  ${out_protocols[$j]}"
            fi
        done
        while true; do
            read -rp "确认使用以上配置继续安装？[Y/n]：" confirm
            case ${confirm:-Y} in
            [yY] | [nN]) break ;;
            *) echo -e "${RedBG} 输入错误：「$confirm」不是 y 或 n，请重新输入 ${Font}" ;;
            esac
        done
        case ${confirm:-Y} in
        [yY]) break ;;
        *) echo "重新输入多 inbound / outbound 配置" ;;
        esac
    done
    sync_legacy_vars
}

# [改] 按数组生成多 inbounds/outbounds/routing 的 config.json，并用 python3 校验 JSON
generate_v2ray_config() {
    ensure_default_multi_config
    mkdir -p "$(dirname "$v2ray_conf")"
    local tmp="${v2ray_conf}.tmp.$$" i j comma
    {
        echo '{'
        echo '  "log": {'
        echo '    "access": "/var/log/v2ray/access.log",'
        echo '    "error": "/var/log/v2ray/error.log",'
        echo '    "loglevel": "warning"'
        echo '  },'
        echo '  "inbounds": ['
        for ((i = 0; i < ${#in_names[@]}; i++)); do
            comma=","; [[ $i -eq $((${#in_names[@]} - 1)) ]] && comma=""
            echo '    {'
            echo "      \"tag\": \"$(json_escape "${in_names[$i]}")\","
            echo "      \"port\": ${in_ports[$i]},"
            [[ "$shell_mode" != "h2" ]] && echo '      "listen": "127.0.0.1",'
            echo "      \"protocol\": \"${in_protocols[$i]}\","
            echo '      "settings": {'
            if [[ ${in_protocols[$i]} == "vmess" ]]; then
                echo '        "clients": ['
                echo "          { \"id\": \"$(json_escape "${in_secrets[$i]}")\", \"alterId\": ${in_alter_ids[$i]:-0} }"
                echo '        ]'
            else
                echo "        \"method\": \"$(json_escape "${in_methods[$i]}")\","
                echo "        \"password\": \"$(json_escape "${in_secrets[$i]}")\","
                echo '        "network": "tcp,udp"'
            fi
            echo '      },'
            echo '      "streamSettings": {'
            if [[ "$shell_mode" == "h2" ]]; then
                echo '        "network": "h2",'
                echo "        \"httpSettings\": { \"path\": \"$(json_escape "${in_paths[$i]}")\" },"
                echo '        "security": "tls",'
                echo '        "tlsSettings": {'
                echo '          "certificates": ['
                echo '            { "certificateFile": "/data/v2ray.crt", "keyFile": "/data/v2ray.key" }'
                echo '          ]'
                echo '        }'
            else
                echo '        "network": "ws",'
                echo "        \"wsSettings\": { \"path\": \"$(json_escape "${in_paths[$i]}")\" }"
            fi
            echo '      }'
            echo "    }$comma"
        done
        echo '  ],'
        echo '  "outbounds": ['
        for ((j = 0; j < ${#out_names[@]}; j++)); do
            comma=","; [[ $j -eq $((${#out_names[@]} - 1)) ]] && comma=""
            echo '    {'
            echo "      \"tag\": \"$(json_escape "${out_names[$j]}")\","
            echo "      \"protocol\": \"${out_protocols[$j]}\","
            if [[ ${out_protocols[$j]} == "shadowsocks" ]]; then
                echo '      "settings": {'
                echo '        "servers": ['
                echo '          {'
                echo "            \"address\": \"$(json_escape "${out_addresses[$j]}")\","
                echo "            \"port\": ${out_ports[$j]},"
                echo "            \"method\": \"$(json_escape "${out_methods[$j]}")\","
                echo '            "ota": false,'
                echo "            \"password\": \"$(json_escape "${out_passwords[$j]}")\""
                echo '          }'
                echo '        ]'
                echo '      }'
            else
                echo '      "settings": {}'
            fi
            echo "    }$comma"
        done
        echo '  ],'
        echo '  "dns": {'
        echo '    "servers": ['
        echo '      "https+local://1.1.1.1/dns-query",'
        echo '      "1.1.1.1",'
        echo '      "1.0.0.1",'
        echo '      "8.8.8.8",'
        echo '      "8.8.4.4",'
        echo '      "localhost"'
        echo '    ]'
        echo '  },'
        echo '  "routing": {'
        echo '    "domainStrategy": "AsIs",'
        echo '    "rules": ['
        for ((i = 0; i < ${#in_names[@]}; i++)); do
            comma=","; [[ $i -eq $((${#in_names[@]} - 1)) ]] && comma=""
            echo '      {'
            echo '        "type": "field",'
            echo "        \"inboundTag\": [\"$(json_escape "${in_names[$i]}")\"],"
            echo "        \"outboundTag\": \"$(json_escape "${in_outbound_tags[$i]}")\""
            echo "      }$comma"
        done
        echo '    ]'
        echo '  }'
        echo '}'
    } >"$tmp"
    if command -v python3 >/dev/null 2>&1; then
        if ! python3 -m json.tool "$tmp" >/dev/null; then
            echo -e "${Error} ${RedBG} 生成的 V2Ray 配置 JSON 不合法，已保留临时文件 $tmp ${Font}"
            exit 1
        fi
    fi
    mv "$tmp" "$v2ray_conf"
    echo "$shell_mode" >"$mode_file" 2>/dev/null || true
    sync_legacy_vars
}

# 按每个 inbound 的名字/路径/内部端口同步生成 Nginx location
# [修复] 按每个 inbound 同步生成 Nginx location，避免手动改时漏掉后面的 inbound；IPv6 listen 补 ssl
generate_nginx_config() {
    ensure_default_multi_config
    mkdir -p "$nginx_conf_dir"
    local i
    {
        echo 'server {'
        echo "    listen ${port} ssl http2;"
        echo "    listen [::]:${port} ssl http2;"
        echo '    ssl_certificate       /data/v2ray.crt;'
        echo '    ssl_certificate_key   /data/v2ray.key;'
        echo '    ssl_protocols         TLSv1.3;'
        echo '    ssl_ciphers           TLS13-AES-256-GCM-SHA384:TLS13-CHACHA20-POLY1305-SHA256:TLS13-AES-128-GCM-SHA256:TLS13-AES-128-CCM-8-SHA256:TLS13-AES-128-CCM-SHA256:EECDH+CHACHA20:EECDH+CHACHA20-draft:EECDH+ECDSA+AES128:EECDH+aRSA+AES128:RSA+AES128:EECDH+ECDSA+AES256:EECDH+aRSA+AES256:RSA+AES256:EECDH+ECDSA+3DES:EECDH+aRSA+3DES:RSA+3DES:!MD5;'
        echo "    server_name           ${domain};"
        echo '    index index.html index.htm;'
        # [改] 不设固定 root 伪装站点，只按路径 location 区分各 inbound（同手动配置）
        echo '    error_page 400 = /400.html;'
        echo '    ssl_early_data on;'
        echo '    ssl_stapling on;'
        echo '    ssl_stapling_verify on;'
        echo '    add_header Strict-Transport-Security "max-age=31536000";'
        for ((i = 0; i < ${#in_names[@]}; i++)); do
            echo ''
            echo "    # inbound $((i + 1)): ${in_protocols[$i]} -> 127.0.0.1:${in_ports[$i]}"
            echo "    location ${in_paths[$i]} {"
            echo '        proxy_redirect off;'
            echo '        proxy_read_timeout 1200s;'
            echo "        proxy_pass http://127.0.0.1:${in_ports[$i]};"
            echo '        proxy_http_version 1.1;'
            echo '        proxy_set_header X-Real-IP $remote_addr;'
            echo '        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;'
            echo '        proxy_set_header Upgrade $http_upgrade;'
            echo '        proxy_set_header Connection "upgrade";'
            echo '        proxy_set_header Host $http_host;'
            echo '        proxy_set_header Early-Data $ssl_early_data;'
            echo '    }'
        done
        echo '}'
        echo ''
        echo 'server {'
        echo '    listen 80;'
        echo '    listen [::]:80;'
        echo "    server_name ${domain};"
        echo "    return 301 https://${domain}\$request_uri;"
        echo '}'
    } >"$nginx_conf"
}

# 菜单里改已安装的多 inbound 配置：secret / path / port / add_inbound / add_outbound，同步 Nginx
# [改] 菜单编辑器：按名字改密钥/路径/端口，或随时添加 inbound/outbound 并同步 Nginx
run_multi_editor() {
    local mode=$1 tmp_py
    if ! command -v python3 >/dev/null 2>&1; then
        echo -e "${Error} ${RedBG} 未找到 python3，无法安全修改多 inbound 配置，请先安装 python3 ${Font}"
        return 1
    fi
    if [[ ! -f $v2ray_conf ]]; then
        echo -e "${Error} ${RedBG} V2Ray 配置文件不存在：$v2ray_conf ${Font}"
        return 1
    fi
    tmp_py=$(mktemp /tmp/ws_tls_edit.XXXXXX.py)
    cat >"$tmp_py" <<'PYEOF'
import base64, json, os, re, secrets, sys, urllib.parse, uuid
mode = os.environ["EDIT_MODE"]
conf_path = os.environ["V2RAY_CONF"]
nginx_path = os.environ.get("NGINX_CONF", "")
qr_path = os.environ.get("QR_CONF", "")
with open(conf_path, encoding="utf-8") as f:
    cfg = json.load(f)
inbounds = cfg.get("inbounds") or ([cfg["inbound"]] if "inbound" in cfg else [])
if not inbounds:
    print("配置里没有 inbound"); sys.exit(1)
def path_of(ib):
    ss = ib.get("streamSettings", {})
    return (ss.get("wsSettings") or ss.get("httpSettings") or {}).get("path", "")

outbounds = cfg.get("outbounds") or ([cfg["outbound"]] if "outbound" in cfg else [])
def normalize_listen():
    # [改] 一台机器多出口：ws inbound 只监听本机 127.0.0.1，由 Nginx 转发进来
    for ib in inbounds:
        if ib.get("streamSettings", {}).get("network", "ws") == "ws":
            ib["listen"] = "127.0.0.1"
def save_cfg():
    normalize_listen()
    cfg["inbounds"] = inbounds
    cfg["outbounds"] = outbounds
    cfg.pop("inbound", None); cfg.pop("outbound", None)
    with open(conf_path, "w", encoding="utf-8") as f:
        json.dump(cfg, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print("配置已更新:", conf_path)
def ask_name(kind, existing, default):
    while True:
        name = input(f"请输入这个 {kind} 的名字/tag（default:{default}）：").strip() or default
        if name and not name.isdigit() and '"' not in name and "\\" not in name and name not in existing:
            return name
        print("名字为空、纯数字、含引号/反斜杠或重复，请重新输入（留空用默认名）")
def ask_choice(default, lo, hi, prompt="请输入编号"):
    # [修复] 输错报错并返回重新输入
    while True:
        sel = input(f"{prompt}（default:{default}）：").strip() or str(default)
        if sel.isdigit() and lo <= int(sel) <= hi:
            return int(sel)
        print(f"输入错误：「{sel}」不是 {lo}-{hi} 的编号，请重新输入")
def ask_ss_method(current=""):
    methods = ["aes-256-gcm", "aes-128-gcm", "chacha20-ietf-poly1305", "chacha20-poly1305", "none"]
    print("请选择 Shadowsocks 加密方式：" + "  ".join(f"{i+1}: {m}" for i, m in enumerate(methods)))
    default = methods.index(current) + 1 if current in methods else 1
    return methods[ask_choice(default, 1, len(methods)) - 1]
def create_outbound():
    print("请选择 outbound 协议：1: freedom（本机 IP 直接出）  2: blackhole（阻断）  3: shadowsocks（手动填中转 IP）")
    sel = ask_choice(3, 1, 3)
    proto = {1: "freedom", 2: "blackhole"}.get(sel, "shadowsocks")
    existing = [x.get("tag", "") for x in outbounds]
    default = "direct" if proto == "freedom" else "blocked" if proto == "blackhole" else "transit"
    n = 1
    while default in existing:
        default = ("transit" + str(n)) if proto == "shadowsocks" else default + str(n); n += 1
    name = ask_name("outbound", existing, default)
    ob = {"tag": name, "protocol": proto, "settings": {}}
    if proto == "shadowsocks":
        addr = ""
        while not addr:
            addr = input("请输入这个 outbound 的 Shadowsocks 中转 IP/地址（手动设置）：").strip()
        while True:
            port_s = input("请输入 Shadowsocks 端口（default:8388）：").strip() or "8388"
            if port_s.isdigit() and 1 <= int(port_s) <= 65535:
                break
            print(f"输入错误：「{port_s}」不是合法端口，请重新输入")
        method = ask_ss_method()
        password = ""
        while not password:
            password = input("请输入 Shadowsocks 密码：").strip()
        ob["settings"] = {"servers": [{"address": addr, "port": int(port_s), "method": method, "ota": False, "password": password}]}
    outbounds.append(ob)
    return name
if mode == "modify_outbound":
    # 只展示可修改的 outbound，direct 直接出口和 blocked 不展示
    editable = [ob for ob in outbounds if ob.get("protocol") not in ("freedom", "blackhole")]
    if not editable:
        print("没有可修改的 outbound（只有 direct 直接出口和 blocked）"); sys.exit(1)
    for idx, ob in enumerate(editable, 1):
        srv = (ob.get("settings", {}).get("servers") or [{}])[0]
        extra = f"  {srv.get('address','')}:{srv.get('port','')}" if ob.get("protocol") == "shadowsocks" else ""
        print(f"{idx}: {ob.get('tag','(无名字)')}  {ob.get('protocol','')}{extra}")
    sel = ask_choice(1, 1, len(editable), "修改哪个 outbound？输入编号")
    ob = editable[sel - 1]
    old_name = ob.get("tag", "")
    cur_proto = ob.get("protocol", "")
    print("请选择 outbound 协议：1: freedom（本机 IP 直接出）  2: blackhole（阻断）  3: shadowsocks（手动填中转 IP）")
    def_proto = {"freedom": 1, "blackhole": 2, "shadowsocks": 3}.get(cur_proto, 3)
    proto = {1: "freedom", 2: "blackhole"}.get(ask_choice(def_proto, 1, 3), "shadowsocks")
    existing = [x.get("tag", "") for x in outbounds if x is not ob]
    name = ask_name("outbound", existing, old_name or "transit")
    srv = (ob.get("settings", {}).get("servers") or [{}])[0]
    ob["tag"] = name
    ob["protocol"] = proto
    if proto == "shadowsocks":
        cur_addr = srv.get("address", "")
        addr = input(f"请输入 Shadowsocks 中转 IP/地址（default:{cur_addr}）：").strip() or cur_addr
        while not addr:
            addr = input("请输入 Shadowsocks 中转 IP/地址（手动设置）：").strip()
        cur_port = srv.get("port", 8388)
        while True:
            port_s = input(f"请输入 Shadowsocks 端口（default:{cur_port}）：").strip() or str(cur_port)
            if port_s.isdigit() and 1 <= int(port_s) <= 65535:
                break
            print(f"输入错误：「{port_s}」不是合法端口，请重新输入")
        method = ask_ss_method(srv.get("method", ""))
        cur_pw = srv.get("password", "")
        password = input("请输入 Shadowsocks 密码（留空保持不变）：" if cur_pw else "请输入 Shadowsocks 密码：").strip() or cur_pw
        while not password:
            password = input("请输入 Shadowsocks 密码：").strip()
        ob["settings"] = {"servers": [{"address": addr, "port": int(port_s), "method": method, "ota": False, "password": password}]}
    else:
        ob["settings"] = {}
    if name != old_name:
        for r in cfg.get("routing", {}).get("rules", []):
            if r.get("outboundTag") == old_name:
                r["outboundTag"] = name
    print(f"outbound「{name}」已修改")
    save_cfg(); sys.exit(0)
if mode == "add_inbound":
    shell_mode = os.environ.get("SHELL_MODE", "ws")
    print("请选择 inbound 协议：1: vmess  2: shadowsocks")
    proto = "shadowsocks" if ask_choice(1, 1, 2) == 2 else "vmess"
    existing = [x.get("tag", "") for x in inbounds]
    default = "ss-in" if proto == "shadowsocks" else "vmess-in"
    n = 1
    while default in existing:
        default = ("ss-in" if proto == "shadowsocks" else "vmess-in") + str(n); n += 1
    name = ask_name("inbound", existing, default)
    paths = [path_of(x) for x in inbounds]
    while True:
        path = input("请输入伪装路径（留空随机生成，可不加斜杠）：").strip() or ("/" + secrets.token_hex(4) + "/")
        if not path.startswith("/"):
            path = "/" + path
        if not path.endswith("/"):
            path += "/"
        if path != "/" and "//" not in path and re.fullmatch(r"/[A-Za-z0-9._~/-]+/", path) and path not in paths:
            break
        print("路径不合法或与已有 inbound 重复")
    ports = [int(x["port"]) for x in inbounds if str(x.get("port", "")).isdigit()]
    def_port = (max(ports) + 1) if ports else 10086
    while True:
        port_s = input(f"请输入{'对外' if shell_mode == 'h2' else '内部'}端口（default:{def_port}）：").strip() or str(def_port)
        if port_s.isdigit() and 1 <= int(port_s) <= 65535 and int(port_s) not in ports and int(port_s) != 80:
            break
        print("端口不合法或重复")
    ib = {"tag": name, "port": int(port_s), "protocol": proto}
    if shell_mode != "h2":
        ib["listen"] = "127.0.0.1"
    if proto == "vmess":
        while True:
            alter = input("请输入 alterId（default:0，旧客户端兼容可填如 237）：").strip() or "0"
            if alter.isdigit() and int(alter) <= 65535:
                break
            print(f"输入错误：「{alter}」不是合法 alterId，请重新输入")
        uid = str(uuid.uuid4())
        ib["settings"] = {"clients": [{"id": uid, "alterId": int(alter)}]}
        print("已随机生成 UUID:", uid)
    else:
        method = ask_ss_method()
        password = input("请输入 Shadowsocks 密码（留空随机生成）：").strip() or secrets.token_urlsafe(18)
        ib["settings"] = {"method": method, "password": password, "network": "tcp,udp"}
        print("密码:", password)
    if shell_mode == "h2":
        ib["streamSettings"] = {"network": "h2", "httpSettings": {"path": path}, "security": "tls",
            "tlsSettings": {"certificates": [{"certificateFile": "/data/v2ray.crt", "keyFile": "/data/v2ray.key"}]}}
    else:
        ib["streamSettings"] = {"network": "ws", "wsSettings": {"path": path}}
    # 选择走哪个 outbound，或当场新增并设置一个 outbound
    for idx, ob in enumerate(outbounds, 1):
        print(f"{idx}: {ob.get('tag','(无名字)')}  {ob.get('protocol','')}")
    print(f"{len(outbounds) + 1}: 新增 outbound（设置 direct / shadowsocks 中转 IP）")
    # [改] 默认出口 direct 本机 IP 直接出
    def_out = next((idx + 1 for idx, ob in enumerate(outbounds) if ob.get("protocol") == "freedom"), 1)
    sel = ask_choice(def_out, 1, len(outbounds) + 1, "这个 inbound 走哪个出口？输入编号")
    if sel == len(outbounds) + 1:
        out_tag = create_outbound()
    else:
        out_tag = outbounds[sel - 1].get("tag", "")
    inbounds.append(ib)
    cfg.setdefault("routing", {}).setdefault("rules", []).append(
        {"type": "field", "inboundTag": [name], "outboundTag": out_tag})
    save_cfg()
    if shell_mode != "h2":
        if nginx_path and os.path.exists(nginx_path):
            with open(nginx_path, encoding="utf-8") as f:
                nginx = f.read()
            location = (
                f"\n    # inbound: {proto} -> 127.0.0.1:{port_s}\n"
                f"    location {path} {{\n"
                "        proxy_redirect off;\n"
                "        proxy_read_timeout 1200s;\n"
                f"        proxy_pass http://127.0.0.1:{port_s};\n"
                "        proxy_http_version 1.1;\n"
                "        proxy_set_header X-Real-IP $remote_addr;\n"
                "        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;\n"
                "        proxy_set_header Upgrade $http_upgrade;\n"
                '        proxy_set_header Connection "upgrade";\n'
                "        proxy_set_header Host $http_host;\n"
                "        proxy_set_header Early-Data $ssl_early_data;\n"
                "    }\n"
            )
            m = re.search(r"\n\}\s*\n\s*server\s*\{", nginx)
            if m:
                nginx = nginx[:m.start()] + location + nginx[m.start():]
                with open(nginx_path, "w", encoding="utf-8") as f:
                    f.write(nginx)
                print("Nginx location 已同步添加:", path, "->", port_s)
            else:
                print("警告：没找到 Nginx 第一个 server 块的结束位置，请手动添加 location", path)
        else:
            print("警告：Nginx 配置不存在，请手动添加 location", path)
    print(f"inbound「{name}」已添加，路由到 outbound「{out_tag}」")
    # 生成新的客户端链接：域名/对外端口优先从 Nginx 读，其次从旧 QR 配置读
    domain_name, ext_port = "", ""
    if nginx_path and os.path.exists(nginx_path):
        with open(nginx_path, encoding="utf-8") as f:
            nginx_text = f.read()
        m = re.search(r"server_name\s+([^;\s]+);", nginx_text)
        if m:
            domain_name = m.group(1)
        m = re.search(r"listen\s+(\d+)\s+ssl", nginx_text)
        if m:
            ext_port = m.group(1)
    if (not domain_name or not ext_port) and qr_path and os.path.exists(qr_path):
        try:
            with open(qr_path, encoding="utf-8") as f:
                qr = json.load(f)
            domain_name = domain_name or qr.get("add", "")
            ext_port = ext_port or str(qr.get("port", ""))
        except Exception:
            pass
    if shell_mode == "h2":
        ext_port = str(port_s)
    link = ""
    if domain_name and ext_port:
        if proto == "vmess":
            payload = {"v": "2", "ps": name, "add": domain_name, "port": ext_port, "id": uid,
                       "aid": alter, "net": "h2" if shell_mode == "h2" else "ws", "type": "none",
                       "host": domain_name, "path": path, "tls": "tls"}
            link = "vmess://" + base64.b64encode(json.dumps(payload, ensure_ascii=False).encode()).decode()
        elif shell_mode != "h2":
            userinfo = base64.urlsafe_b64encode(f"{method}:{password}".encode()).decode().rstrip("=")
            plugin = urllib.parse.quote(f"v2ray-plugin;tls;host={domain_name};path={path}", safe="")
            link = f"ss://{userinfo}@{domain_name}:{ext_port}/?plugin={plugin}#{name}"
    if link:
        print("新客户端链接:", link)
        info_file = os.environ.get("INFO_FILE", "")
        if info_file:
            try:
                with open(info_file, "a", encoding="utf-8") as f:
                    f.write(f"\n新增 inbound「{name}」{proto} 路径 {path} -> outbound「{out_tag}」\n{link}\n")
            except OSError:
                pass
    sys.exit(0)
for idx, ib in enumerate(inbounds, 1):
    print(f"{idx}: {ib.get('tag', '(无名字)')}  {ib.get('protocol','')}  端口 {ib.get('port','')}  路径 {path_of(ib)}")
sel = ask_choice(1, 1, len(inbounds), "请选择要修改的 inbound 编号")
ib = inbounds[sel - 1]
first_vmess = next((x for x in inbounds if x.get("protocol") == "vmess"), None)
def update_qr(key, value):
    if ib is first_vmess and qr_path and os.path.exists(qr_path):
        with open(qr_path, encoding="utf-8") as f:
            qr = json.load(f)
        qr[key] = value
        with open(qr_path, "w", encoding="utf-8") as f:
            json.dump(qr, f, ensure_ascii=False, indent=2)
if mode == "secret":
    if ib.get("protocol") == "vmess":
        val = input("请输入新 UUID（留空随机生成）：").strip() or str(uuid.uuid4())
        if not re.fullmatch(r"[0-9a-fA-F-]{36}", val):
            print("UUID 格式不正确"); sys.exit(1)
        ib["settings"]["clients"][0]["id"] = val
        update_qr("id", val)
        print("新 UUID:", val)
    elif ib.get("protocol") == "shadowsocks":
        val = input("请输入新 Shadowsocks 密码（留空随机生成）：").strip() or secrets.token_urlsafe(18)
        ib["settings"]["password"] = val
        print("新密码:", val)
    else:
        print("该协议暂不支持在此修改密钥"); sys.exit(1)
elif mode == "path":
    old = path_of(ib)
    val = input(f"请输入新伪装路径（当前 {old}，可不加斜杠）：").strip()
    if not val:
        print("未输入，取消"); sys.exit(1)
    if not val.startswith("/"):
        val = "/" + val
    if not val.endswith("/"):
        val += "/"
    if val == "/" or "//" in val or not re.fullmatch(r"/[A-Za-z0-9._~/-]+/", val):
        print("路径不合法"); sys.exit(1)
    if any(path_of(x) == val for x in inbounds if x is not ib):
        print("路径与已有 inbound 重复"); sys.exit(1)
    ss = ib.setdefault("streamSettings", {})
    key = "httpSettings" if ss.get("network") == "h2" else "wsSettings"
    ss.setdefault(key, {})["path"] = val
    if nginx_path and os.path.exists(nginx_path) and old:
        with open(nginx_path, encoding="utf-8") as f:
            nginx = f.read()
        if f"location {old}" in nginx:
            nginx = nginx.replace(f"location {old}", f"location {val}", 1)
            with open(nginx_path, "w", encoding="utf-8") as f:
                f.write(nginx)
            print("Nginx location 已同步修改")
        else:
            print("警告：Nginx 里没找到旧 location，请手动同步")
    update_qr("path", val)
    print("新路径:", val)
elif mode == "port":
    val = input(f"请输入新端口（当前 {ib.get('port','')}）：").strip()
    if not val.isdigit() or not (1 <= int(val) <= 65535):
        print("端口不合法"); sys.exit(1)
    if any(str(x.get("port")) == val for x in inbounds if x is not ib):
        print("端口与已有 inbound 重复"); sys.exit(1)
    ib["port"] = int(val)
    update_qr("port", val)
    print("新端口:", val)
else:
    print("未知模式", mode); sys.exit(1)
normalize_listen()
cfg["inbounds"] = inbounds
cfg["outbounds"] = outbounds
with open(conf_path, "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
    f.write("\n")
print("配置已更新:", conf_path)
PYEOF
    EDIT_MODE="$mode" SHELL_MODE="${shell_mode:-ws}" V2RAY_CONF="$v2ray_conf" NGINX_CONF="$nginx_conf" QR_CONF="$v2ray_qr_config_file" INFO_FILE="$v2ray_info_file" python3 "$tmp_py"
    local rc=$?
    rm -f "$tmp_py"
    return $rc
}

# [改] 菜单 10 查看配置信息：显示全部 VMess 节点（含每个 UUID/alterId/路径/链接），
#      数据直接从当前 config.json + Nginx 配置生成，不读旧信息文件，避免漏显示/显示过期链接
show_existing_information() {
    if [[ ! -f $v2ray_conf ]]; then
        echo -e "${Error} ${RedBG} V2Ray 配置文件不存在 ${Font}"
        return 1
    fi
    # [改] 查看配置时和之前一样先选择链接种类：1=V2RayN，2=Quantumult（圈）
    local link_type=${1:-}
    if [[ -z $link_type ]]; then
        echo "请选择生成的链接种类"
        echo "1: V2RayNG/V2RayN"
        echo "2: quantumult（圈）"
        ask_choice 1 1 2
        link_type=$REPLY_CHOICE
    fi
    if command -v python3 >/dev/null 2>&1; then
        LINK_TYPE="$link_type" V2RAY_CONF="$v2ray_conf" NGINX_CONF="$nginx_conf" QR_CONF="$v2ray_qr_config_file" python3 - <<'PYEOF'
import base64, json, os, re, urllib.parse
with open(os.environ["V2RAY_CONF"], encoding="utf-8") as f:
    cfg = json.load(f)
inbounds = cfg.get("inbounds") or ([cfg["inbound"]] if "inbound" in cfg else [])
outbounds = cfg.get("outbounds") or ([cfg["outbound"]] if "outbound" in cfg else [])
rules = cfg.get("routing", {}).get("rules", [])
route_map = {}
for r in rules:
    for tag in r.get("inboundTag", []):
        route_map[tag] = r.get("outboundTag", "")
# 域名/对外端口：优先 Nginx，其次旧 QR 配置
domain_name, ext_port = "", ""
nginx_path = os.environ.get("NGINX_CONF", "")
if nginx_path and os.path.exists(nginx_path):
    with open(nginx_path, encoding="utf-8") as f:
        nginx_text = f.read()
    m = re.search(r"server_name\s+([^;\s]+);", nginx_text)
    if m:
        domain_name = m.group(1)
    m = re.search(r"listen\s+(\d+)\s+ssl", nginx_text)
    if m:
        ext_port = m.group(1)
qr_path = os.environ.get("QR_CONF", "")
if (not domain_name or not ext_port) and qr_path and os.path.exists(qr_path):
    try:
        with open(qr_path, encoding="utf-8") as f:
            qr = json.load(f)
        domain_name = domain_name or qr.get("add", "")
        ext_port = ext_port or str(qr.get("port", ""))
    except Exception:
        pass

def path_of(ib):
    ss = ib.get("streamSettings", {})
    return (ss.get("wsSettings") or ss.get("httpSettings") or {}).get("path", "")

def net_of(ib):
    return ib.get("streamSettings", {}).get("network", "ws")

vmess_list = [ib for ib in inbounds if ib.get("protocol") == "vmess"]
print(f"全部 VMess 节点（共 {len(vmess_list)} 个 inbound）：")
if not vmess_list:
    print("  （无 VMess inbound）")
for idx, ib in enumerate(vmess_list, 1):
    name = ib.get("tag", "(无名字)")
    net = net_of(ib)
    port = str(ib.get("port", "")) if net == "h2" else (ext_port or str(ib.get("port", "")))
    clients = ib.get("settings", {}).get("clients", [{}])
    for c in clients:
        print(f"[{idx}] 名字：{name}")
        print(f"    地址：{domain_name or '(未识别域名)'}  端口：{port}  传输：{net} + tls  路径：{path_of(ib)}")
        print(f"    UUID：{c.get('id','')}  alterId：{c.get('alterId', 0)}")
        print(f"    监听：{ib.get('listen','0.0.0.0')}:{ib.get('port','')}  路由到出口：{route_map.get(name, '(默认)')}")
        if domain_name and port:
            payload = {"v": "2", "ps": name, "add": domain_name, "port": port, "id": c.get("id", ""),
                       "aid": str(c.get("alterId", 0)), "net": net, "type": "none",
                       "host": domain_name, "path": path_of(ib), "tls": "tls"}
            if os.environ.get("LINK_TYPE") == "2":
                quan = (f"{name} = vmess, {domain_name}, {port}, chacha20-ietf-poly1305, "
                        f'"{c.get("id","")}", over-tls=true, certificate=1, obfs={net}, '
                        f'obfs-path="{path_of(ib)}",')
                print(f"    quantumult（圈）：{quan}")
                print("    quantumult 链接：vmess://" + base64.b64encode(quan.encode()).decode())
            else:
                link = "vmess://" + base64.b64encode(json.dumps(payload, ensure_ascii=False).encode()).decode()
                print(f"    vmess 链接（V2RayN）：{link}")
    print()
others = [ib for ib in inbounds if ib.get("protocol") != "vmess"]
if others:
    print(f"其他 inbound（共 {len(others)} 个）：")
    for ib in others:
        name = ib.get("tag", "(无名字)")
        net = net_of(ib)
        port = str(ib.get("port", "")) if net == "h2" else (ext_port or str(ib.get("port", "")))
        st = ib.get("settings", {})
        print(f"  名字：{name}  协议：{ib.get('protocol','')}  地址：{domain_name}  端口：{port}  路径：{path_of(ib)}")
        if ib.get("protocol") == "shadowsocks":
            print(f"    加密：{st.get('method','')}  密码：{st.get('password','')}  内部端口：{ib.get('port','')}  路由到 outbound：{route_map.get(name, '(默认)')}")
            if domain_name and port and net != "h2":
                userinfo = base64.urlsafe_b64encode(f"{st.get('method','')}:{st.get('password','')}".encode()).decode().rstrip("=")
                plugin = urllib.parse.quote(f"v2ray-plugin;tls;host={domain_name};path={path_of(ib)}", safe="")
                print(f"    ss 链接：ss://{userinfo}@{domain_name}:{port}/?plugin={plugin}#{name}")
    print()
print(f"outbounds（共 {len(outbounds)} 个）：")
for ob in outbounds:
    extra = ""
    if ob.get("protocol") == "shadowsocks":
        servers = ob.get("settings", {}).get("servers", [{}])
        if servers:
            extra = f"  {servers[0].get('address','')}:{servers[0].get('port','')}  {servers[0].get('method','')}"
    print(f"  {ob.get('tag','(无名字)')}  {ob.get('protocol','')}{extra}")
if rules:
    print("routing：")
    for r in rules:
        print(f"  {','.join(r.get('inboundTag', []))} -> {r.get('outboundTag','')}")
PYEOF
    else
        cat "$v2ray_conf"
    fi
}


# [修复] 对外端口做合法性校验，且不能填 80（证书验证/跳转占用）
port_alterid_set() {
    if [[ "on" != "$old_config_status" ]]; then
        while true; do
            read -rp "请输入连接端口（Nginx 对外端口，default:443）:" port
            port=${port:-443}
            if is_port "$port" && [[ $port != "80" ]]; then break; fi
            echo -e "${RedBG} 端口不合法或为 80（80 用于证书验证/跳转），请重新输入 ${Font}"
        done
        alterID="0"
    fi
}


# [修复] 原版 sed 全量改所有 path，多 inbound 会互相覆盖；改为按名字定向改
modify_path() {
    # 多 inbound 时不能再对所有 path 全量 sed，改走按名字选择的编辑器
    run_multi_editor path
}


modify_inbound_port() {
    run_multi_editor port
}


modify_UUID() {
    run_multi_editor secret
}


# [修复] 只改 Nginx 对外 listen 端口，不碰各 inbound 的内部端口和 location
modify_nginx_port() {
    # 只改 Nginx 对外 listen 端口，不碰各 inbound 的内部端口/location
    sed -i -E "s/^([[:space:]]*listen[[:space:]]+)[0-9]+([[:space:]]+ssl[[:space:]]+http2;)/\1${port}\2/" "$nginx_conf"
    sed -i -E "s/^([[:space:]]*listen[[:space:]]+\[::\]:)[0-9]+([[:space:]]+ssl[[:space:]]+http2;)/\1${port}\2/" "$nginx_conf"
    judge "Nginx 对外端口 修改"
    if [[ -f $v2ray_qr_config_file ]]; then
        sed -i "/\"port\"/c \\  \"port\": \"${port}\"," "$v2ray_qr_config_file"
    fi
    echo -e "${OK} ${GreenBG} 端口号:${port} ${Font}"
}


# [修复] 只改 server_name/跳转，不再全量改 location/proxy_pass
modify_nginx_other() {
    # 只改 server_name 和 80 跳转，不碰各 inbound 的 location/proxy_pass
    sed -i "s/server_name[[:space:]]*[^;]*;/server_name ${domain};/g" "$nginx_conf"
    sed -i "s|return 301 https://[^;]*;|return 301 https://${domain}\$request_uri;|" "$nginx_conf"
}

web_camouflage() {
    ##请注意 这里和LNMP脚本的默认路径冲突，千万不要在安装了LNMP的环境下使用本脚本，否则后果自负
    rm -rf /home/wwwroot
    mkdir -p /home/wwwroot
    cd /home/wwwroot || exit
    git clone https://github.com/wulabing/3DCEList.git
    judge "web 站点伪装"
}

# [修复] v2ray.service 不存在时自动补写 unit 并 daemon-reload（core 下载失败/旧服务被删时不再报 Unit not found）
ensure_v2ray_service() {
    if [[ ! -f $v2ray_systemd_file ]]; then
        if [[ ! -x /usr/local/bin/v2ray ]]; then
            echo -e "${Error} ${RedBG} 未找到 /usr/local/bin/v2ray，V2Ray core 没有装上，请重新运行菜单 1 安装（检查网络能否下载 core）${Font}"
            return 1
        fi
        mkdir -p "$(dirname "$v2ray_systemd_file")" /etc/v2ray /var/log/v2ray
        cat >"$v2ray_systemd_file" <<'EOF'
[Unit]
Description=V2Ray Service
After=network.target nss-lookup.target

[Service]
User=root
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
Environment=V2RAY_LOCATION_ASSET=/usr/local/lib/v2ray/
ExecStart=/usr/local/bin/v2ray run -config /etc/v2ray/config.json
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
        echo -e "${OK} ${GreenBG} 已补写 $v2ray_systemd_file ${Font}"
    fi
    # [修复] 旧版 core 启动命令是 v2ray -config，若 unit 写成新版 run -config 则改回
    if [[ -f $v2ray_systemd_file ]] && grep -q 'ExecStart=/usr/local/bin/v2ray -config' "$v2ray_systemd_file"; then
        sed -i 's|ExecStart=/usr/local/bin/v2ray -config|ExecStart=/usr/local/bin/v2ray run -config|' "$v2ray_systemd_file"
        echo -e "${OK} ${GreenBG} 已修复 v2ray.service 启动命令为旧版 -config ${Font}"
    fi
    systemctl daemon-reload
    systemctl reset-failed v2ray 2>/dev/null || true
}

v2ray_install() {
    # [master4] 新版 V2Ray：直连 v2fly 最新版 release 安装，不再使用 v2ray.sh
    local arch zip_url tmp_dir
    case "$(uname -m)" in
    x86_64 | amd64) arch="64" ;;
    aarch64 | arm64) arch="arm64-v8a" ;;
    armv7l) arch="arm32-v7a" ;;
    *) echo -e "${Error} ${RedBG} 不支持的架构 $(uname -m) ${Font}"; exit 4 ;;
    esac
    zip_url="https://github.com/v2fly/v2ray-core/releases/latest/download/v2ray-linux-${arch}.zip"
    tmp_dir=$(mktemp -d)
    echo -e "${OK} ${GreenBG} 下载新版 V2Ray core：${zip_url} ${Font}"
    if ! curl -L --retry 3 -o "${tmp_dir}/v2ray.zip" "$zip_url" || ! unzip -o -q "${tmp_dir}/v2ray.zip" -d "${tmp_dir}/v2ray"; then
        echo -e "${Error} ${RedBG} V2Ray core 下载失败，请检查网络 ${Font}"
        rm -rf "$tmp_dir"; exit 4
    fi
    systemctl stop v2ray 2>/dev/null
    install -m 755 "${tmp_dir}/v2ray/v2ray" /usr/local/bin/v2ray
    [[ -f ${tmp_dir}/v2ray/v2ctl ]] && install -m 755 "${tmp_dir}/v2ray/v2ctl" /usr/local/bin/v2ctl
    mkdir -p /usr/local/lib/v2ray /etc/v2ray /var/log/v2ray
    install -m 644 "${tmp_dir}/v2ray/geoip.dat" "${tmp_dir}/v2ray/geosite.dat" /usr/local/lib/v2ray/ 2>/dev/null
    cat >"$v2ray_systemd_file" <<'EOF'
[Unit]
Description=V2Ray Service
After=network.target nss-lookup.target

[Service]
User=root
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
Environment=V2RAY_LOCATION_ASSET=/usr/local/lib/v2ray/
ExecStart=/usr/local/bin/v2ray run -config /etc/v2ray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    rm -rf "$tmp_dir"
    judge "安装 V2ray"
}

nginx_exist_check() {
    if [[ -f "/etc/nginx/sbin/nginx" ]]; then
        echo -e "${OK} ${GreenBG} Nginx已存在，跳过编译安装过程 ${Font}"
        sleep 2
    elif [[ -d "/usr/local/nginx/" ]]; then
        echo -e "${OK} ${GreenBG} 检测到其他套件安装的Nginx，继续安装会造成冲突，请处理后安装${Font}"
        exit 1
    else
        nginx_install
    fi
}

nginx_install() {
    #    if [[ -d "/etc/nginx" ]];then
    #        rm -rf /etc/nginx
    #    fi

    wget -nc --no-check-certificate http://nginx.org/download/nginx-${nginx_version}.tar.gz -P ${nginx_openssl_src}
    judge "Nginx 下载"
    wget -nc --no-check-certificate https://www.openssl.org/source/openssl-${openssl_version}.tar.gz -P ${nginx_openssl_src}
    judge "openssl 下载"
    wget -nc --no-check-certificate https://github.com/jemalloc/jemalloc/releases/download/${jemalloc_version}/jemalloc-${jemalloc_version}.tar.bz2 -P ${nginx_openssl_src}
    judge "jemalloc 下载"

    cd ${nginx_openssl_src} || exit

    [[ -d nginx-"$nginx_version" ]] && rm -rf nginx-"$nginx_version"
    tar -zxvf nginx-"$nginx_version".tar.gz

    [[ -d openssl-"$openssl_version" ]] && rm -rf openssl-"$openssl_version"
    tar -zxvf openssl-"$openssl_version".tar.gz

    [[ -d jemalloc-"${jemalloc_version}" ]] && rm -rf jemalloc-"${jemalloc_version}"
    tar -xvf jemalloc-"${jemalloc_version}".tar.bz2

    [[ -d "$nginx_dir" ]] && rm -rf ${nginx_dir}

    echo -e "${OK} ${GreenBG} 即将开始编译安装 jemalloc ${Font}"
    sleep 2

    cd jemalloc-${jemalloc_version} || exit
    ./configure
    judge "编译检查"
    make -j "${THREAD}" && make install
    judge "jemalloc 编译安装"
    echo '/usr/local/lib' >/etc/ld.so.conf.d/local.conf
    ldconfig

    echo -e "${OK} ${GreenBG} 即将开始编译安装 Nginx, 过程稍久，请耐心等待 ${Font}"
    sleep 4

    cd ../nginx-${nginx_version} || exit

    ./configure --prefix="${nginx_dir}" \
        --with-http_ssl_module \
        --with-http_sub_module \
        --with-http_gzip_static_module \
        --with-http_stub_status_module \
        --with-pcre \
        --with-http_realip_module \
        --with-http_flv_module \
        --with-http_mp4_module \
        --with-http_secure_link_module \
        --with-http_v2_module \
        --with-cc-opt='-O3' \
        --with-ld-opt="-ljemalloc" \
        --with-openssl=../openssl-"$openssl_version"
    judge "编译检查"
    make -j "${THREAD}" && make install
    judge "Nginx 编译安装"

    # 修改基本配置
    sed -i 's/#user  nobody;/user  root;/' ${nginx_dir}/conf/nginx.conf
    sed -i 's/worker_processes  1;/worker_processes  3;/' ${nginx_dir}/conf/nginx.conf
    sed -i 's/    worker_connections  1024;/    worker_connections  4096;/' ${nginx_dir}/conf/nginx.conf
    sed -i '$i include conf.d/*.conf;' ${nginx_dir}/conf/nginx.conf

    # 删除临时文件
    rm -rf ../nginx-"${nginx_version}"
    rm -rf ../openssl-"${openssl_version}"
    rm -rf ../nginx-"${nginx_version}".tar.gz
    rm -rf ../openssl-"${openssl_version}".tar.gz

    # 添加配置文件夹，适配旧版脚本
    mkdir ${nginx_dir}/conf/conf.d
}

ssl_install() {
    if [[ "${ID}" == "centos" ]]; then
        ${INS} install socat nc -y
	elif [[ "${ID}" == "debian" && ${VERSION_ID} -ge 12 ]]; then
		${INS} install socat netcat-openbsd -y
    else
        ${INS} install socat netcat -y
        ${INS} install socat netcat-openbsd -y
    fi
    judge "安装 SSL 证书生成脚本依赖"

    curl https://get.acme.sh | sh
    judge "安装 SSL 证书生成脚本"
}


# [修复] 以下整段重写 DNS 识别：原版 ipget.net 单 IP 硬比会误判，见 domain_check
# ================= DNS 识别 =================
trim_str() {
    local str=$1
    str=${str#"${str%%[![:space:]]*}"}
    str=${str%"${str##*[![:space:]]}"}
    printf '%s' "$str"
}

# 清洗用户输入的域名，结果放在全局 domain，失败返回 1
sanitize_domain() {
    local d=$1
    d=$(trim_str "$d")
    d=${d#http://}
    d=${d#https://}
    d=${d%%/*}
    d=${d%%:*}
    d=${d%.}
    d=$(echo "$d" | tr '[:upper:]' '[:lower:]')
    if [[ ! $d =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]; then
        return 1
    fi
    domain=$d
}

is_ipv4() {
    local ip=$1 IFS=.
    local -a parts
    read -ra parts <<<"$ip"
    [[ ${#parts[@]} -eq 4 ]] || return 1
    local p
    for p in "${parts[@]}"; do
        [[ $p =~ ^[0-9]{1,3}$ ]] && ((10#$p <= 255)) || return 1
    done
}

# 把 IPv6 展开成 8 组 4 位十六进制，便于比较不同写法
# [修复] IPv6 同一地址不同写法（压缩/展开）原来字符串比较会误判不匹配
normalize_ipv6() {
    echo "$1" | tr '[:upper:]' '[:lower:]' | awk -F: '
    {
        n = split($0, a, ":")
        nonempty = 0
        for (i = 1; i <= n; i++) if (a[i] != "") nonempty++
        missing = 8 - nonempty
        out = ""; filled = 0
        for (i = 1; i <= n; i++) {
            if (a[i] == "") {
                if (!filled) {
                    for (k = 0; k < missing; k++) out = out (out == "" ? "" : ":") "0000"
                    filled = 1
                }
            } else {
                g = a[i]
                while (length(g) < 4) g = "0" g
                out = out (out == "" ? "" : ":") g
            }
        }
        print out
    }'
}

is_ipv6() {
    [[ $1 == *:* && $1 =~ ^[0-9a-fA-F:]+$ ]] || return 1
    local norm
    norm=$(normalize_ipv6 "$1")
    [[ $(echo "$norm" | awk -F: '{print NF}') -eq 8 ]]
}

# 从 DoH JSON 里提取指定 type 的 data，$1=type(1=A,28=AAAA)，JSON 从 stdin 读
parse_doh_answer() {
    grep -oE "\"type\"[[:space:]]*:[[:space:]]*$1[[:space:]]*,[^}]*\"data\"[[:space:]]*:[[:space:]]*\"[^\"]+\"" \
        | sed -E 's/.*"data"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/'
}

# 用 DoH 查域名记录，不依赖本机 DNS；成功（哪怕无记录）返回 0，全部查询失败返回 1
# [修复] 用 DoH 查 A/AAAA，不依赖本机 DNS；IPv6-only 时走 IPv6 DoH 地址
dns_query_doh() {
    local name=$1 type_name=$2 type_num=$3 url resp
    local -a urls=(
        "https://cloudflare-dns.com/dns-query?name=${name}&type=${type_name}"
        "https://dns.google/resolve?name=${name}&type=${type_name}"
        "https://[2606:4700:4700::1111]/dns-query?name=${name}&type=${type_name}"
        "https://1.1.1.1/dns-query?name=${name}&type=${type_name}"
    )
    for url in "${urls[@]}"; do
        resp=$(curl -gsS -m 8 -H 'accept: application/dns-json' "$url" 2>/dev/null) || continue
        if echo "$resp" | grep -q '"Status"'; then
            echo "$resp" | parse_doh_answer "$type_num"
            return 0
        fi
    done
    return 1
}

# 获取本机公网 IP，$1=4 或 6，多源尝试并校验格式
# [修复] 本机公网 IP 多源获取并校验格式，原版只用 ip.sb 且不校验，空值会误判匹配
get_public_ip() {
    local ver=$1 url ip
    local -a urls=()
    if [[ $ver == "4" ]]; then
        urls=("https://api.ipify.org" "https://ifconfig.co/ip" "https://ip.sb")
    else
        urls=("https://api6.ipify.org" "https://ifconfig.co/ip" "https://ip.sb")
    fi
    for url in "${urls[@]}"; do
        ip=$(curl -s"${ver}" -m 8 "$url" 2>/dev/null) || continue
        ip=$(trim_str "$ip")
        if [[ $ver == "4" ]] && is_ipv4 "$ip"; then echo "$ip"; return 0; fi
        if [[ $ver == "6" ]] && is_ipv6 "$ip"; then echo "$ip"; return 0; fi
    done
    return 1
}

# [修复] 先关 WARP/处理 DNS64 再查 DNS；区分无记录/查询失败/不匹配/CDN 代理
domain_check() {
    local input a_ips aaaa_ips a_status aaaa_status ip match_v4=0 match_v6=0 bad_v4=0 bad_v6=0 reason="" confirm
    while true; do
        read -rp "请输入你的域名信息(eg:www.akira.com):" input
        sanitize_domain "$input" && break
        echo -e "${RedBG} 域名格式不正确，请重新输入（不要带路径，带 https:// 也可以） ${Font}"
    done
    echo -e "${OK} ${GreenBG} 正在检查域名 DNS 与本机公网 IP，请耐心等待 ${Font}"

    # 先关 WARP 再取本机 IP / 查 DNS，避免误判
    if curl -s4m8 https://www.cloudflare.com/cdn-cgi/trace -k 2>/dev/null | grep -qE '^warp=(on|plus)$' \
        || curl -s6m8 https://www.cloudflare.com/cdn-cgi/trace -k 2>/dev/null | grep -qE '^warp=(on|plus)$'; then
        wg-quick down wgcf >/dev/null 2>&1
        echo -e "${OK} ${GreenBG} 已关闭 wgcf-warp ${Font}"
    fi

    local_ipv4=$(get_public_ip 4)
    local_ipv6=$(get_public_ip 6)

    if [[ -z $local_ipv4 && -n $local_ipv6 ]]; then
        if grep -q '127.0.0.53' /etc/resolv.conf 2>/dev/null; then
            echo -e "${OK} ${GreenBG} 识别为 IPv6 Only 的 VPS（systemd-resolved 环境，不改 resolv.conf，DNS 检查走 IPv6 DoH） ${Font}"
        else
            [[ -f /etc/resolv.conf && ! -f /etc/resolv.conf.ws-tls.bak ]] && cp /etc/resolv.conf /etc/resolv.conf.ws-tls.bak
            {
                echo 'nameserver 2a01:4f8:c2c:123f::1'
                grep '^nameserver' /etc/resolv.conf.ws-tls.bak 2>/dev/null | grep -v '2a01:4f8:c2c:123f::1'
            } >/etc/resolv.conf
            echo -e "${OK} ${GreenBG} 识别为 IPv6 Only 的 VPS，已添加 DNS64 服务器（原 resolv.conf 备份为 .ws-tls.bak） ${Font}"
        fi
    fi

    a_ips=$(dns_query_doh "$domain" A 1); a_status=$?
    aaaa_ips=$(dns_query_doh "$domain" AAAA 28); aaaa_status=$?
    if [[ $a_status -ne 0 && $aaaa_status -ne 0 ]]; then
        # DoH 全部失败时退回系统解析
        local sys_ips
        sys_ips=$(getent ahosts "$domain" 2>/dev/null | awk '{print $1}' | sort -u)
        if [[ -n $sys_ips ]]; then
            a_ips=$(echo "$sys_ips" | while read -r ip; do is_ipv4 "$ip" && echo "$ip"; done)
            aaaa_ips=$(echo "$sys_ips" | while read -r ip; do is_ipv6 "$ip" && echo "$ip"; done)
            a_status=0; aaaa_status=0
            echo -e "${OK} ${GreenBG} DoH 查询失败，已改用系统 DNS 解析结果 ${Font}"
        fi
    fi

    echo "域名：$domain"
    echo "DNS A 记录：${a_ips:-（无）}"
    echo "DNS AAAA 记录：${aaaa_ips:-（无）}"
    echo "本机 IPv4：${local_ipv4:-（未获取到）}"
    echo "本机 IPv6：${local_ipv6:-（未获取到）}"

    if [[ -n $a_ips ]]; then
        bad_v4=1
        while read -r ip; do
            if [[ -n $local_ipv4 && $ip == "$local_ipv4" ]]; then match_v4=1; bad_v4=0; fi
        done <<<"$a_ips"
    fi
    if [[ -n $aaaa_ips ]]; then
        bad_v6=1
        while read -r ip; do
            if [[ -n $local_ipv6 && $(normalize_ipv6 "$ip") == "$(normalize_ipv6 "$local_ipv6")" ]]; then
                match_v6=1; bad_v6=0
            fi
        done <<<"$aaaa_ips"
    fi

    if [[ ($match_v4 -eq 1 || $match_v6 -eq 1) && $bad_v4 -eq 0 && $bad_v6 -eq 0 ]]; then
        [[ $match_v4 -eq 1 ]] && echo -e "${OK} ${GreenBG} 域名 A 记录与本机 IPv4 匹配 ${Font}"
        [[ $match_v6 -eq 1 ]] && echo -e "${OK} ${GreenBG} 域名 AAAA 记录与本机 IPv6 匹配 ${Font}"
        sleep 1
        return 0
    fi

    if [[ $match_v4 -eq 1 || $match_v6 -eq 1 ]]; then
        reason="有一类记录匹配，但另一类记录（A 或 AAAA）指向的不是本机，证书验证可能走错的那一类而失败"
    elif [[ $a_status -ne 0 && $aaaa_status -ne 0 ]]; then
        reason="DNS 查询全部失败，无法验证解析是否正确（不代表解析一定有问题，可能是本机网络/DNS 不通）"
    elif [[ -z $a_ips && -z $aaaa_ips ]]; then
        reason="未查到该域名的 A / AAAA 记录，请先在 DNS 服务商处添加记录并等待生效"
    elif [[ -z $local_ipv4 && -z $local_ipv6 ]]; then
        reason="本机公网 IP 获取失败，无法与 DNS 记录比对"
    else
        reason="域名 DNS 记录与本机 IPv4 / IPv6 都不匹配。若用了 Cloudflare 等 CDN 代理（小黄云），请改为仅 DNS（灰云），证书 standalone 验证需要域名直达本机 80 端口"
    fi
    echo -e "${Error} ${RedBG} $reason ${Font}"
    read -rp "是否继续安装？[y/N]：" confirm
    case $confirm in
    [yY][eE][sS] | [yY])
        echo -e "${GreenBG} 继续安装 ${Font}"
        ;;
    *)
        echo -e "${RedBG} 安装终止 ${Font}"
        exit 2
        ;;
    esac
}

port_exist_check() {
    if [[ 0 -eq $(lsof -i:"$1" | grep -i -c "listen") ]]; then
        echo -e "${OK} ${GreenBG} $1 端口未被占用 ${Font}"
        sleep 1
    else
        echo -e "${Error} ${RedBG} 检测到 $1 端口被占用，以下为 $1 端口占用信息 ${Font}"
        lsof -i:"$1"
        echo -e "${OK} ${GreenBG} 5s 后将尝试自动 kill 占用进程 ${Font}"
        sleep 5
        lsof -i:"$1" | awk '{print $2}' | grep -v "PID" | xargs kill -9
        echo -e "${OK} ${GreenBG} kill 完成 ${Font}"
        sleep 1
    fi
}
acme() {
    "$HOME"/.acme.sh/acme.sh --set-default-ca --server letsencrypt

    if "$HOME"/.acme.sh/acme.sh --issue --insecure -d "${domain}" --standalone -k ec-256 --force; then
        echo -e "${OK} ${GreenBG} SSL 证书生成成功 ${Font}"
        sleep 2
        mkdir /data
        if "$HOME"/.acme.sh/acme.sh --installcert -d "${domain}" --fullchainpath /data/v2ray.crt --keypath /data/v2ray.key --ecc --force; then
            echo -e "${OK} ${GreenBG} 证书配置成功 ${Font}"
            sleep 2
            if [[ -n $(type -P wgcf) && -n $(type -P wg-quick) ]]; then
                wg-quick up wgcf >/dev/null 2>&1
                echo -e "${OK} ${GreenBG} 已启动 wgcf-warp ${Font}"
            fi
        fi
    else
        echo -e "${Error} ${RedBG} SSL 证书生成失败 ${Font}"
        rm -rf "$HOME/.acme.sh/${domain}_ecc"
        if [[ -n $(type -P wgcf) && -n $(type -P wg-quick) ]]; then
            wg-quick up wgcf >/dev/null 2>&1
            echo -e "${OK} ${GreenBG} 已启动 wgcf-warp ${Font}"
        fi
        exit 1
    fi
}


# [修复] 原版下载原仓库 config.json 再 sed 改；改为按多 inbound/outbound 数组直接生成
v2ray_conf_add_tls() {
    generate_v2ray_config
    judge "V2ray 多 inbound/outbound 配置生成"
}


v2ray_conf_add_h2() {
    generate_v2ray_config
    judge "V2ray 多 inbound/outbound 配置生成"
}

old_config_exist_check() {
    if [[ -f $v2ray_qr_config_file ]]; then
        echo -e "${OK} ${GreenBG} 检测到旧配置文件，是否读取旧文件配置 [Y/N]? ${Font}"
        read -r ssl_delete
        case $ssl_delete in
        [yY][eE][sS] | [yY])
            echo -e "${OK} ${GreenBG} 已保留旧配置  ${Font}"
            old_config_status="on"
            port=$(info_extraction '\"port\"')
            ;;
        *)
            rm -rf $v2ray_qr_config_file
            echo -e "${OK} ${GreenBG} 已删除旧配置  ${Font}"
            ;;
        esac
    fi
}


# [改] Nginx 配置按每个 inbound 同步生成 location
nginx_conf_add() {
    generate_nginx_config
    judge "Nginx 配置生成（已按每个 inbound 同步 location）"
}

# [改] 添加/修改后自动重启：先 nginx -t 检查并重启 Nginx，再重启 V2Ray
restart_nginx_then_v2ray() {
    # 添加/修改 inbound、outbound 后自动重启：先 Nginx，后 V2Ray
    judge_mode
    systemctl daemon-reload
    if [[ "$shell_mode" != "h2" ]]; then
        if [[ -x /etc/nginx/sbin/nginx ]]; then
            /etc/nginx/sbin/nginx -t -c "${nginx_dir}/conf/nginx.conf" || {
                echo -e "${Error} ${RedBG} Nginx 配置检查失败，未重启，请先修复 $nginx_conf ${Font}"
                return 1
            }
        fi
        systemctl restart nginx
        judge "Nginx 自动重启"
    fi
    ensure_v2ray_service || return 1
    systemctl restart v2ray
    judge "V2ray 自动重启"
}

start_process_systemd() {
    systemctl daemon-reload
    # [修复] 原版 chown root.root 有警告，改 root:root
    chown -R root:root /var/log/v2ray/
    if [[ "$shell_mode" != "h2" ]]; then
        systemctl restart nginx
        judge "Nginx 启动"
    fi
    ensure_v2ray_service || return 1
    systemctl restart v2ray
    judge "V2ray 启动"
}

enable_process_systemd() {
    systemctl enable v2ray
    judge "设置 v2ray 开机自启"
    if [[ "$shell_mode" != "h2" ]]; then
        systemctl enable nginx
        judge "设置 Nginx 开机自启"
    fi

}

stop_process_systemd() {
    if [[ "$shell_mode" != "h2" ]]; then
        systemctl stop nginx
    fi
    systemctl stop v2ray
}
nginx_process_disabled() {
    [ -f $nginx_systemd_file ] && systemctl stop nginx && systemctl disable nginx
}

#debian 系 9 10 适配
#rc_local_initialization(){
#    if [[ -f /etc/rc.local ]];then
#        chmod +x /etc/rc.local
#    else
#        touch /etc/rc.local && chmod +x /etc/rc.local
#        echo "#!/bin/bash" >> /etc/rc.local
#        systemctl start rc-local
#    fi
#
#    judge "rc.local 配置"
#}

acme_cron_update() {
    wget -N -P /usr/bin --no-check-certificate "https://raw.githubusercontent.com/${github_repo}/${github_branch}/ssl_update.sh"
    if [[ $(crontab -l | grep -c "ssl_update.sh") -lt 1 ]]; then
      if [[ "${ID}" == "centos" ]]; then
          #        sed -i "/acme.sh/c 0 3 * * 0 \"/root/.acme.sh\"/acme.sh --cron --home \"/root/.acme.sh\" \
          #        &> /dev/null" /var/spool/cron/root
          sed -i "/acme.sh/c 0 3 * * 0 bash ${ssl_update_file}" /var/spool/cron/root
      else
          #        sed -i "/acme.sh/c 0 3 * * 0 \"/root/.acme.sh\"/acme.sh --cron --home \"/root/.acme.sh\" \
          #        &> /dev/null" /var/spool/cron/crontabs/root
          sed -i "/acme.sh/c 0 3 * * 0 bash ${ssl_update_file}" /var/spool/cron/crontabs/root
      fi
    fi
    judge "cron 计划任务更新"
}


# [改] QR 配置取第一个 VMess inbound，ps 用它的名字，aid 用输入的 alterId
vmess_qr_config_tls_ws() {
    ensure_default_multi_config
    first_vmess_index
    if [[ $FIRST_VMESS -lt 0 ]]; then
        rm -f "$v2ray_qr_config_file"
        return 0
    fi
    cat >"$v2ray_qr_config_file" <<EOF
{
  "v": "2",
  "ps": "$(json_escape "${in_names[$FIRST_VMESS]}")",
  "add": "${domain}",
  "port": "${port}",
  "id": "${in_secrets[$FIRST_VMESS]}",
  "aid": "${in_alter_ids[$FIRST_VMESS]:-0}",
  "net": "ws",
  "type": "none",
  "host": "${domain}",
  "path": "${in_paths[$FIRST_VMESS]}",
  "tls": "tls"
}
EOF
}


vmess_qr_config_h2() {
    ensure_default_multi_config
    first_vmess_index
    if [[ $FIRST_VMESS -lt 0 ]]; then
        rm -f "$v2ray_qr_config_file"
        return 0
    fi
    cat >"$v2ray_qr_config_file" <<EOF
{
  "v": "2",
  "ps": "$(json_escape "${in_names[$FIRST_VMESS]}")",
  "add": "${domain}",
  "port": "${in_ports[$FIRST_VMESS]}",
  "id": "${in_secrets[$FIRST_VMESS]}",
  "aid": "${in_alter_ids[$FIRST_VMESS]:-0}",
  "net": "h2",
  "type": "none",
  "path": "${in_paths[$FIRST_VMESS]}",
  "tls": "tls"
}
EOF
}

# [修复] 每个 VMess inbound 都生成二维码和链接，不只显示第一个
vmess_qr_link_image() {
    local i ext_port vmess_json
    if [[ ${#in_names[@]} -eq 0 ]]; then
        vmess_link="vmess://$(base64 -w 0 $v2ray_qr_config_file)"
        {
            echo -e "$Red 二维码: $Font"
            echo -n "${vmess_link}" | qrencode -o - -t utf8
            echo -e "${Red} URL导入链接:${vmess_link} ${Font}"
        } >>"${v2ray_info_file}"
        return 0
    fi
    for ((i = 0; i < ${#in_names[@]}; i++)); do
        [[ ${in_protocols[$i]} != "vmess" ]] && continue
        if [[ "$shell_mode" == "h2" ]]; then ext_port=${in_ports[$i]}; else ext_port=$port; fi
        vmess_json="{\"v\":\"2\",\"ps\":\"$(json_escape "${in_names[$i]}")\",\"add\":\"${domain}\",\"port\":\"${ext_port}\",\"id\":\"${in_secrets[$i]}\",\"aid\":\"${in_alter_ids[$i]:-0}\",\"net\":\"$([[ "$shell_mode" == "h2" ]] && echo h2 || echo ws)\",\"type\":\"none\",\"host\":\"${domain}\",\"path\":\"${in_paths[$i]}\",\"tls\":\"tls\"}"
        vmess_link="vmess://$(printf '%s' "$vmess_json" | base64 -w 0)"
        {
            echo -e "$Red VMess「${in_names[$i]}」二维码: $Font"
            echo -n "${vmess_link}" | qrencode -o - -t utf8
            echo -e "${Red} VMess「${in_names[$i]}」URL导入链接:${vmess_link} ${Font}"
        } >>"${v2ray_info_file}"
    done
}

# [修复] quantumult（圈）也为每个 VMess inbound 生成，不只第一个
vmess_quan_link_image() {
    local i ext_port quan_line
    if [[ ${#in_names[@]} -eq 0 ]]; then
        echo "$(info_extraction '\"ps\"') = vmess, $(info_extraction '\"add\"'), \
        $(info_extraction '\"port\"'), chacha20-ietf-poly1305, "\"$(info_extraction '\"id\"')\"", over-tls=true, \
        certificate=1, obfs=ws, obfs-path="\"$(info_extraction '\"path\"')\"", " > /tmp/vmess_quan.tmp
        vmess_link="vmess://$(base64 -w 0 /tmp/vmess_quan.tmp)"
        {
            echo -e "$Red 二维码: $Font"
            echo -n "${vmess_link}" | qrencode -o - -t utf8
            echo -e "${Red} URL导入链接:${vmess_link} ${Font}"
        } >>"${v2ray_info_file}"
        return 0
    fi
    for ((i = 0; i < ${#in_names[@]}; i++)); do
        [[ ${in_protocols[$i]} != "vmess" ]] && continue
        if [[ "$shell_mode" == "h2" ]]; then ext_port=${in_ports[$i]}; else ext_port=$port; fi
        quan_line="${in_names[$i]} = vmess, ${domain}, ${ext_port}, chacha20-ietf-poly1305, \"${in_secrets[$i]}\", over-tls=true, certificate=1, obfs=$([[ "$shell_mode" == "h2" ]] && echo h2 || echo ws), obfs-path=\"${in_paths[$i]}\","
        vmess_link="vmess://$(printf '%s' "$quan_line" | base64 -w 0)"
        {
            echo -e "$Red VMess「${in_names[$i]}」quantumult（圈）: $Font"
            echo "$quan_line"
            echo -n "${vmess_link}" | qrencode -o - -t utf8
            echo -e "${Red} VMess「${in_names[$i]}」URL导入链接:${vmess_link} ${Font}"
        } >>"${v2ray_info_file}"
    done
}

vmess_link_image_choice() {
        echo "请选择生成的链接种类"
        echo "1: V2RayNG/V2RayN"
        echo "2: quantumult"
        ask_choice 1 1 2
        link_version=$REPLY_CHOICE
        if [[ $link_version == 1 ]]; then
            vmess_qr_link_image
        elif [[ $link_version == 2 ]]; then
            vmess_quan_link_image
        else
            vmess_qr_link_image
        fi
}

info_extraction() {
    grep "$1" $v2ray_qr_config_file | awk -F '"' '{print $4}'
}


# [改] 信息文件逐个列出每个 inbound/outbound、链接和路由目标
basic_information() {
    if [[ ${#in_names[@]} -eq 0 ]]; then
        show_existing_information
        return 0
    fi
    local i j ext_port vmess_json vmess_link ss_userinfo ss_plugin
    {
        echo -e "${OK} ${GreenBG} V2ray 安装成功（多 inbound / outbound）"
        echo -e "${Red} 域名：${Font} ${domain}"
        [[ "$shell_mode" != "h2" ]] && echo -e "${Red} Nginx 对外端口：${Font} ${port}"
        echo -e "${Red} --- inbounds --- ${Font}"
        for ((i = 0; i < ${#in_names[@]}; i++)); do
            if [[ "$shell_mode" == "h2" ]]; then ext_port=${in_ports[$i]}; else ext_port=$port; fi
            echo -e "${Red} 名字（name/tag）：${Font} ${in_names[$i]}"
            echo -e "${Red} 协议：${Font} ${in_protocols[$i]}  传输：$([[ "$shell_mode" == "h2" ]] && echo h2 || echo ws) + tls"
            echo -e "${Red} 地址：${Font} ${domain}  端口：${ext_port}  路径：${in_paths[$i]}"
            [[ "$shell_mode" != "h2" ]] && echo -e "${Red} 内部端口（Nginx 转发）：${Font} ${in_ports[$i]}"
            if [[ ${in_protocols[$i]} == "vmess" ]]; then
                echo -e "${Red} UUID：${Font} ${in_secrets[$i]}  alterId：${in_alter_ids[$i]:-0}"
                vmess_json="{\"v\":\"2\",\"ps\":\"$(json_escape "${in_names[$i]}")\",\"add\":\"${domain}\",\"port\":\"${ext_port}\",\"id\":\"${in_secrets[$i]}\",\"aid\":\"${in_alter_ids[$i]:-0}\",\"net\":\"$([[ "$shell_mode" == "h2" ]] && echo h2 || echo ws)\",\"type\":\"none\",\"host\":\"${domain}\",\"path\":\"${in_paths[$i]}\",\"tls\":\"tls\"}"
                vmess_link="vmess://$(printf '%s' "$vmess_json" | base64 -w 0)"
                echo -e "${Red} vmess 链接：${Font} ${vmess_link}"
            else
                echo -e "${Red} 加密方式：${Font} ${in_methods[$i]}  密码：${in_secrets[$i]}"
                if [[ "$shell_mode" != "h2" ]]; then
                    ss_userinfo=$(printf '%s' "${in_methods[$i]}:${in_secrets[$i]}" | base64 -w 0 | tr '+/' '-_' | tr -d '=')
                    ss_plugin=$(url_encode "v2ray-plugin;tls;host=${domain};path=${in_paths[$i]}")
                    echo -e "${Red} ss 链接（需 v2ray-plugin）：${Font} ss://${ss_userinfo}@${domain}:${ext_port}/?plugin=${ss_plugin}#${in_names[$i]}"
                else
                    echo -e "${Red} 说明：${Font} h2 模式的 Shadowsocks 需客户端支持 h2 传输，按上面参数手动添加"
                fi
            fi
            echo -e "${Red} 路由到 outbound：${Font} ${in_outbound_tags[$i]}"
            echo ""
        done
        echo -e "${Red} --- outbounds --- ${Font}"
        for ((j = 0; j < ${#out_names[@]}; j++)); do
            if [[ ${out_protocols[$j]} == "shadowsocks" ]]; then
                echo -e "${Red} 名字：${Font} ${out_names[$j]}  协议：shadowsocks  上游：${out_addresses[$j]}:${out_ports[$j]}  加密：${out_methods[$j]}"
            else
                echo -e "${Red} 名字：${Font} ${out_names[$j]}  协议：${out_protocols[$j]}"
            fi
        done
    } >"${v2ray_info_file}"
}

# [修复] 显示信息时从当前 config.json 列出全部 VMess，不只信息文件里的一条
show_information() {
    if [[ -f $v2ray_conf ]]; then
        show_existing_information 1
    else
        cat "${v2ray_info_file}"
    fi
}

ssl_judge_and_install() {
    if [[ -f "/data/v2ray.key" || -f "/data/v2ray.crt" ]]; then
        echo "/data 目录下证书文件已存在"
        echo -e "${OK} ${GreenBG} 是否删除 [Y/N]? ${Font}"
        read -r ssl_delete
        case $ssl_delete in
        [yY][eE][sS] | [yY])
            rm -rf /data/v2ray.crt /data/v2ray.key
            echo -e "${OK} ${GreenBG} 已删除 ${Font}"
            ;;
        *) ;;

        esac
    fi

    if [[ -f "/data/v2ray.key" || -f "/data/v2ray.crt" ]]; then
        echo "证书文件已存在"
    elif [[ -f "$HOME/.acme.sh/${domain}_ecc/${domain}.key" && -f "$HOME/.acme.sh/${domain}_ecc/${domain}.cer" ]]; then
        echo "证书文件已存在"
        "$HOME"/.acme.sh/acme.sh --installcert -d "${domain}" --fullchainpath /data/v2ray.crt --keypath /data/v2ray.key --ecc
        judge "证书应用"
    else
        ssl_install
        acme
    fi
}

nginx_systemd() {
    cat >$nginx_systemd_file <<EOF
[Unit]
Description=The NGINX HTTP and reverse proxy server
After=syslog.target network.target remote-fs.target nss-lookup.target

[Service]
Type=forking
PIDFile=/etc/nginx/logs/nginx.pid
ExecStartPre=/etc/nginx/sbin/nginx -t
ExecStart=/etc/nginx/sbin/nginx -c ${nginx_dir}/conf/nginx.conf
ExecReload=/etc/nginx/sbin/nginx -s reload
ExecStop=/bin/kill -s QUIT \$MAINPID
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF

    judge "Nginx systemd ServerFile 添加"
    systemctl daemon-reload
}

tls_type() {
    if [[ -f "/etc/nginx/sbin/nginx" ]] && [[ -f "$nginx_conf" ]] && [[ "$shell_mode" == "ws" ]]; then
        echo "请选择支持的 TLS 版本（default:3）:"
        echo "请注意,如果你使用 Quantaumlt X / 路由器 / 旧版 Shadowrocket / 低于 4.18.1 版本的 V2ray core 请选择 兼容模式"
        echo "1: TLS1.1 TLS1.2 and TLS1.3（兼容模式）"
        echo "2: TLS1.2 and TLS1.3 (兼容模式)"
        echo "3: TLS1.3 only"
        ask_choice 3 1 3
        tls_version=$REPLY_CHOICE
        if [[ $tls_version == 3 ]]; then
            sed -i 's/ssl_protocols.*/ssl_protocols         TLSv1.3;/' $nginx_conf
            echo -e "${OK} ${GreenBG} 已切换至 TLS1.3 only ${Font}"
        elif [[ $tls_version == 1 ]]; then
            sed -i 's/ssl_protocols.*/ssl_protocols         TLSv1.1 TLSv1.2 TLSv1.3;/' $nginx_conf
            echo -e "${OK} ${GreenBG} 已切换至 TLS1.1 TLS1.2 and TLS1.3 ${Font}"
        else
            sed -i 's/ssl_protocols.*/ssl_protocols         TLSv1.2 TLSv1.3;/' $nginx_conf
            echo -e "${OK} ${GreenBG} 已切换至 TLS1.2 and TLS1.3 ${Font}"
        fi
        systemctl restart nginx
        judge "Nginx 重启"
    else
        echo -e "${Error} ${RedBG} Nginx 或 配置文件不存在 或当前安装版本为 h2 ，请正确安装脚本后执行${Font}"
    fi
}

show_access_log() {
    [ -f ${v2ray_access_log} ] && tail -f ${v2ray_access_log} || echo -e "${RedBG}log文件不存在${Font}"
}

show_error_log() {
    [ -f ${v2ray_error_log} ] && tail -f ${v2ray_error_log} || echo -e "${RedBG}log文件不存在${Font}"
}

ssl_update_manuel() {
    [ -f ${amce_sh_file} ] && "/root/.acme.sh"/acme.sh --cron --home "/root/.acme.sh" || echo -e "${RedBG}证书签发工具不存在，请确认你是否使用了自己的证书${Font}"
    domain="$(info_extraction '\"add\"')"
    "$HOME"/.acme.sh/acme.sh --installcert -d "${domain}" --fullchainpath /data/v2ray.crt --keypath /data/v2ray.key --ecc
}

bbr_boost_sh() {
    [ -f "tcp.sh" ] && rm -rf ./tcp.sh
    wget -N --no-check-certificate "https://raw.githubusercontent.com/ylx2016/Linux-NetSpeed/master/tcp.sh" && chmod +x tcp.sh && ./tcp.sh
}

mtproxy_sh() {
    echo -e "${Error} ${RedBG} 功能维护，暂不可用 ${Font}"
}

uninstall_all() {
    stop_process_systemd
    [[ -f $v2ray_systemd_file ]] && rm -f $v2ray_systemd_file
    [[ -f $v2ray_bin_dir ]] && rm -f $v2ray_bin_dir
    [[ -f $v2ctl_bin_dir ]] && rm -f $v2ctl_bin_dir
    [[ -d $v2ray_bin_dir_old ]] && rm -rf $v2ray_bin_dir_old
    if [[ -d $nginx_dir ]]; then
        echo -e "${OK} ${Green} 是否卸载 Nginx [Y/N]? ${Font}"
        read -r uninstall_nginx
        case $uninstall_nginx in
        [yY][eE][sS] | [yY])
            rm -rf $nginx_dir
            rm -rf $nginx_systemd_file
            echo -e "${OK} ${Green} 已卸载 Nginx ${Font}"
            ;;
        *) ;;

        esac
    fi
    [[ -d $v2ray_conf_dir ]] && rm -rf $v2ray_conf_dir
    [[ -d $web_dir ]] && rm -rf $web_dir
    echo -e "${OK} ${Green} 是否卸载acme.sh及证书 [Y/N]? ${Font}"
    read -r uninstall_acme
    case $uninstall_acme in
    [yY][eE][sS] | [yY])
      /root/.acme.sh/acme.sh --uninstall
      rm -rf /root/.acme.sh
      rm -rf /data/v2ray.crt /data/v2ray.key
      ;;
    *) ;;
    esac
    systemctl daemon-reload
    echo -e "${OK} ${GreenBG} 已卸载 ${Font}"
}
delete_tls_key_and_crt() {
    [[ -f $HOME/.acme.sh/acme.sh ]] && /root/.acme.sh/acme.sh uninstall >/dev/null 2>&1
    [[ -d $HOME/.acme.sh ]] && rm -rf "$HOME/.acme.sh"
    echo -e "${OK} ${GreenBG} 已清空证书遗留文件 ${Font}"
}

# [修复] 原版靠 QR 文件猜 ws/h2，无 VMess inbound 时会猜错；改为安装时记录 mode 文件
judge_mode() {
    if [[ -f $mode_file ]]; then
        shell_mode=$(cat "$mode_file")
        return 0
    fi
    if [[ -f $v2ray_qr_config_file ]]; then
        if grep -q '"net": "ws"\|"net":"ws"' "$v2ray_qr_config_file"; then
            shell_mode="ws"
        elif grep -q '"net": "h2"\|"net":"h2"' "$v2ray_qr_config_file"; then
            shell_mode="h2"
        fi
    fi
}
# [改] MD5 兼容旧版客户端：安装时自动进行，不用再手动选菜单 17
md5_compat_auto() {
    echo -e "${OK} ${GreenBG} 自动进行 MD5 兼容旧版客户端 ${Font}"
    if wget -q -O VMess-fAEAD-disable.sh https://raw.githubusercontent.com/akira-chan/VMess-fAEAD-disable/main/main.sh && [[ -s VMess-fAEAD-disable.sh ]]; then
        if bash VMess-fAEAD-disable.sh; then
            echo -e "${OK} ${GreenBG} MD5 兼容旧版客户端完成 ${Font}"
        else
            echo -e "${Error} ${RedBG} MD5 兼容旧版客户端执行失败，可稍后选菜单 17 重试 ${Font}"
        fi
    else
        echo -e "${Error} ${RedBG} MD5 兼容脚本下载失败，可稍后选菜单 17 重试 ${Font}"
    fi
}
install_v2ray_ws_tls() {
    is_root
    check_system
    chrony_install
    dependency_install
    basic_optimization
    domain_check
    old_config_exist_check
    port_alterid_set
    if [[ "on" != "$old_config_status" ]]; then
        multi_config_input
    else
        ensure_default_multi_config
    fi
    v2ray_install
    port_exist_check 80
    port_exist_check "${port}"
    nginx_exist_check
    v2ray_conf_add_tls
    nginx_conf_add
    # [改] 不再克隆伪装站点：Nginx 不设 root，只按路径转发各 inbound
    ssl_judge_and_install
    nginx_systemd
    vmess_qr_config_tls_ws
    basic_information
    first_vmess_index
    [[ $FIRST_VMESS -ge 0 ]] && vmess_link_image_choice
    tls_type
    md5_compat_auto
    show_information
    start_process_systemd
    enable_process_systemd
    acme_cron_update
}
install_v2_h2() {
    is_root
    check_system
    chrony_install
    dependency_install
    basic_optimization
    domain_check
    old_config_exist_check
    port_alterid_set
    if [[ "on" != "$old_config_status" ]]; then
        multi_config_input
    else
        ensure_default_multi_config
    fi
    v2ray_install
    port_exist_check 80
    port_exist_check "${port}"
    v2ray_conf_add_h2
    ssl_judge_and_install
    vmess_qr_config_h2
    basic_information
    first_vmess_index
    [[ $FIRST_VMESS -ge 0 ]] && vmess_qr_link_image
    md5_compat_auto
    show_information
    start_process_systemd
    enable_process_systemd

}
update_sh() {
    ol_version=$(curl -L -s https://raw.githubusercontent.com/${github_repo}/${github_branch}/install.sh | grep "shell_version=" | head -1 | awk -F '=|"' '{print $3}')
    echo "$ol_version" >$version_cmp
    echo "$shell_version" >>$version_cmp
    if [[ "$shell_version" < "$(sort -rV $version_cmp | head -1)" ]]; then
        echo -e "${OK} ${GreenBG} 存在新版本，是否更新 [Y/N]? ${Font}"
        read -r update_confirm
        case $update_confirm in
        [yY][eE][sS] | [yY])
            wget -N --no-check-certificate https://raw.githubusercontent.com/${github_repo}/${github_branch}/install.sh
            echo -e "${OK} ${GreenBG} 更新完成 ${Font}"
            exit 0
            ;;
        *) ;;

        esac
    else
        echo -e "${OK} ${GreenBG} 当前版本为最新版本 ${Font}"
    fi

}
maintain() {
    echo -e "${RedBG}该选项暂时无法使用${Font}"
    echo -e "${RedBG}$1${Font}"
    exit 0
}
list() {
    case $1 in
    tls_modify)
        tls_type
        ;;
    uninstall)
        uninstall_all
        ;;
    crontab_modify)
        acme_cron_update
        ;;
    boost)
        bbr_boost_sh
        ;;
    *)
        menu
        ;;
    esac
}

# [修复] 按名字选 inbound 改路径并同步 Nginx，原版全量 sed 会改掉所有 inbound
modify_camouflage_path() {
    # 按名字选择 inbound 改路径，并同步 Nginx location
    run_multi_editor path
}

# [改] 菜单 22-27 服务控制：启动/停止/重启 V2Ray 与 Nginx
service_control() {
    local action=$1 service=$2
    # [修复] 操作 v2ray 前先确保 unit 存在，缺失时自动补写
    [[ $service == "v2ray" ]] && { ensure_v2ray_service || return 1; }
    if [[ $service == "nginx" && $action != "stop" ]]; then
        if [[ -x /etc/nginx/sbin/nginx ]] && ! /etc/nginx/sbin/nginx -t -c "${nginx_dir}/conf/nginx.conf"; then
            echo -e "${Error} ${RedBG} Nginx 配置检查失败，未执行 $action nginx ${Font}"
            return 1
        fi
    fi
    if systemctl "$action" "$service"; then
        echo -e "${OK} ${GreenBG} 已执行 systemctl $action $service ${Font}"
        systemctl is-active "$service" || true
    else
        echo -e "${Error} ${RedBG} systemctl $action $service 失败 ${Font}"
        return 1
    fi
}

# [改] 一键诊断修复 502：按当前 config.json 重建 Nginx location，重启后逐个测 ws 握手
diagnose_repair() {
    echo "=== 服务状态 ==="
    systemctl is-active v2ray nginx || true
    echo "=== 按 config.json 重建 Nginx 配置 ==="
    V2RAY_CONF="$v2ray_conf" NGINX_CONF="$nginx_conf" python3 - <<'PYEOF'
import json, os, re, shutil
cfg = json.load(open(os.environ["V2RAY_CONF"], encoding="utf-8"))
inbounds = cfg.get("inbounds") or []
nginx_path = os.environ["NGINX_CONF"]
old = open(nginx_path, encoding="utf-8").read() if os.path.exists(nginx_path) else ""
m = re.search(r"listen\s+(\d+)\s+ssl", old); port = m.group(1) if m else "443"
m = re.search(r"server_name\s+([^;]+);", old); domain = m.group(1).strip() if m else ""
m = re.search(r"ssl_protocols\s+([^;]+);", old); protos = m.group(1).strip() if m else "TLSv1.3"
lines = ["server {", f"    listen {port} ssl http2;", f"    listen [::]:{port} ssl http2;",
         "    ssl_certificate       /data/v2ray.crt;", "    ssl_certificate_key   /data/v2ray.key;",
         f"    ssl_protocols         {protos};",
         "    ssl_ciphers           TLS13-AES-256-GCM-SHA384:TLS13-CHACHA20-POLY1305-SHA256:TLS13-AES-128-GCM-SHA256:TLS13-AES-128-CCM-8-SHA256:TLS13-AES-128-CCM-SHA256:EECDH+CHACHA20:EECDH+CHACHA20-draft:EECDH+ECDSA+AES128:EECDH+aRSA+AES128:RSA+AES128:EECDH+ECDSA+AES256:EECDH+aRSA+AES256:RSA+AES256:EECDH+ECDSA+3DES:EECDH+aRSA+3DES:RSA+3DES:!MD5;",
         f"    server_name           {domain};", "    index index.html index.htm;",
         "    error_page 400 = /400.html;",
         "    ssl_early_data on;", "    ssl_stapling on;", "    ssl_stapling_verify on;",
         '    add_header Strict-Transport-Security "max-age=31536000";']
for ib in inbounds:
    ss = ib.get("streamSettings", {})
    if ss.get("network", "ws") != "ws":
        continue
    path = (ss.get("wsSettings") or {}).get("path", "/")
    lines += ["", f"    # inbound {ib.get('tag','')} -> 127.0.0.1:{ib.get('port')}",
              f"    location {path} {{", "        proxy_redirect off;",
              "        proxy_read_timeout 1200s;",
              f"        proxy_pass http://127.0.0.1:{ib.get('port')};",
              "        proxy_http_version 1.1;",
              "        proxy_set_header X-Real-IP $remote_addr;",
              "        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;",
              "        proxy_set_header Upgrade $http_upgrade;",
              '        proxy_set_header Connection "upgrade";',
              "        proxy_set_header Host $http_host;",
              "        proxy_set_header Early-Data $ssl_early_data;", "    }"]
    print(f"inbound {ib.get('tag','')} 路径 {path} -> 127.0.0.1:{ib.get('port')}")
lines += ["}", "", "server {", "    listen 80;", "    listen [::]:80;",
          f"    server_name {domain};", f"    return 301 https://{domain}$request_uri;", "}"]
if os.path.exists(nginx_path):
    shutil.copy(nginx_path, nginx_path + ".bak")
with open(nginx_path, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
print("Nginx 配置已按 config.json 重建（旧配置备份为 v2ray.conf.bak）")
PYEOF
    if [[ $? -ne 0 ]]; then
        echo -e "${Error} ${RedBG} 重建 Nginx 配置失败 ${Font}"
        return 1
    fi
    echo "=== 检查并重启 Nginx / V2Ray ==="
    if ! /etc/nginx/sbin/nginx -t 2>/dev/null && ! nginx -t; then
        echo -e "${Error} ${RedBG} Nginx 配置检查失败，上面是具体报错 ${Font}"
        return 1
    fi
    systemctl restart nginx && judge "Nginx 重启"
    ensure_v2ray_service && systemctl restart v2ray && judge "V2ray 重启"
    sleep 1
    echo "=== 内部端口监听 ==="
    ss -tlnp 2>/dev/null | grep -E 'v2ray|nginx' || netstat -tlnp 2>/dev/null | grep -E 'v2ray|nginx' || true
    echo "=== 逐个测试 ws 握手（101=正常，502/000=不通）==="
    V2RAY_CONF="$v2ray_conf" NGINX_CONF="$nginx_conf" python3 - <<'PYEOF'
import json, os, re, subprocess
cfg = json.load(open(os.environ["V2RAY_CONF"], encoding="utf-8"))
old = open(os.environ["NGINX_CONF"], encoding="utf-8").read()
port = (re.search(r"listen\s+(\d+)\s+ssl", old) or [None, "443"])[1]
domain = (re.search(r"server_name\s+([^;]+);", old) or [None, ""])[1].strip()
for ib in cfg.get("inbounds") or []:
    ss = ib.get("streamSettings", {})
    if ss.get("network", "ws") != "ws":
        continue
    path = (ss.get("wsSettings") or {}).get("path", "/")
    for label, url in [("直连内部端口", f"http://127.0.0.1:{ib.get('port')}{path}"),
                       ("经 Nginx", f"https://{domain}:{port}{path}")]:
        r = subprocess.run(["curl", "-sk", "-o", "/dev/null", "-w", "%{http_code}",
                            "--max-time", "5", "-H", "Connection: Upgrade",
                            "-H", "Upgrade: websocket",
                            "-H", "Sec-WebSocket-Version: 13",
                            "-H", "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==", url],
                           capture_output=True, text=True)
        print(f"{ib.get('tag','')} {label} {url} -> HTTP {r.stdout.strip() or '000'}")
PYEOF
    echo "=== Nginx 错误日志最后 10 行 ==="
    tail -10 /etc/nginx/logs/error.log 2>/dev/null || true
}

menu() {
    update_sh
    echo -e "\t V2ray 安装管理脚本 ${Red}[${shell_version}]${Font}"
    echo -e "\t---authored by wulabing---"
    echo -e "\thttps://github.com/wulabing\n"
    echo -e "当前已安装版本:${shell_mode}\n"

    echo -e "—————————————— 安装向导 ——————————————"""
    echo -e "${Green}0.${Font}  升级 脚本"
    echo -e "${Green}1.${Font}  安装 V2Ray (Nginx+ws+tls)"
    echo -e "${Green}2.${Font}  安装 V2Ray (http/2)"
    echo -e "${Green}3.${Font}  升级 V2Ray core"
    echo -e "—————————————— 配置变更 ——————————————"
    echo -e "${Green}4.${Font}  变更 UUID / Shadowsocks 密码（按 inbound 名字选择）"
    echo -e "${Green}6.${Font}  变更 port"
    echo -e "${Green}7.${Font}  变更 TLS 版本(仅ws+tls有效)"
    echo -e "${Green}19.${Font}  变更伪装路径（按 inbound 名字选择，同步 Nginx）"
    # [改] 菜单 20/21：安装后随时添加 inbound/outbound（19 为改路径，18 为退出）
    echo -e "${Green}20.${Font}  随时添加 inbound（UUID 随机、生成新链接、同步 Nginx 后自动重启）"
    echo -e "${Green}21.${Font}  修改 outbound 配置（改完自动重启 Nginx 和 V2Ray 生效）"
    echo -e "—————————————— 查看信息 ——————————————"
    echo -e "${Green}8.${Font}  查看 实时访问日志"
    echo -e "${Green}9.${Font}  查看 实时错误日志"
    echo -e "${Green}10.${Font} 查看 V2Ray 配置信息"
    echo -e "—————————————— 其他选项 ——————————————"
    echo -e "${Green}11.${Font} 安装 4合1 bbr 锐速安装脚本"
    echo -e "${Green}12.${Font} 安装 MTproxy(支持TLS混淆)"
    echo -e "${Green}13.${Font} 证书 有效期更新"
    echo -e "${Green}14.${Font} 卸载 V2Ray"
    echo -e "${Green}15.${Font} 更新 证书crontab计划任务"
    echo -e "${Green}16.${Font} 清空 证书遗留文件"
    echo -e "${Green}17.${Font} MD5兼容旧版客户端"
    echo -e "—————————————— 服务控制 ——————————————"
    echo -e "${Green}22.${Font} 启动 V2Ray（systemctl start v2ray）"
    echo -e "${Green}23.${Font} 停止 V2Ray（systemctl stop v2ray）"
    echo -e "${Green}24.${Font} 重启 V2Ray（systemctl restart v2ray）"
    echo -e "${Green}25.${Font} 启动 Nginx（systemctl start nginx）"
    echo -e "${Green}26.${Font} 停止 Nginx（systemctl stop nginx）"
    echo -e "${Green}27.${Font} 重启 Nginx（systemctl restart nginx）"
    echo -e "${Green}28.${Font} 一键诊断修复 502（按 config 重建 Nginx 并测试）"
    echo -e "${Green}18.${Font} 退出 \n"
    

    read -rp "请输入数字：" menu_num
    case $menu_num in
    0)
        update_sh
        ;;
    1)
        shell_mode="ws"
        install_v2ray_ws_tls
        ;;
    2)
        shell_mode="h2"
        install_v2_h2
        ;;
    3)
        bash <(curl -L -s https://raw.githubusercontent.com/${github_repo}/${github_branch}/v2ray.sh)
        ;;
    4)
        modify_UUID && start_process_systemd
        ;;
    6)
        judge_mode
        if [[ "$shell_mode" == "h2" ]]; then
            modify_inbound_port && start_process_systemd
        else
            read -rp "请输入 Nginx 对外连接端口:" port
            if is_port "$port" && [[ $port != "80" ]]; then
                modify_nginx_port
                start_process_systemd
            else
                echo -e "${RedBG} 端口不合法 ${Font}"
            fi
        fi
        ;;
    7)
        tls_type
        ;;
    8)
        show_access_log
        ;;
    9)
        show_error_log
        ;;
    10)
        basic_information
        ;;
    11)
        bbr_boost_sh
        ;;
    12)
        mtproxy_sh
        ;;
    13)
        stop_process_systemd
        ssl_update_manuel
        start_process_systemd
        ;;
    14)
        source '/etc/os-release'
        uninstall_all
        ;;
    15)
        acme_cron_update
        ;;
    16)
        delete_tls_key_and_crt
        ;;
    17)
        md5_compat_auto
        ensure_v2ray_service && systemctl restart v2ray && judge "V2ray 重启"
        ;;
    18)
        exit 0
        ;;
    19)
        modify_camouflage_path && start_process_systemd
        ;;
    20)
        judge_mode
        run_multi_editor add_inbound && restart_nginx_then_v2ray
        ;;
    21)
        judge_mode
        run_multi_editor modify_outbound && restart_nginx_then_v2ray
        ;;
    22)
        service_control start v2ray
        ;;
    23)
        service_control stop v2ray
        ;;
    24)
        service_control restart v2ray
        ;;
    25)
        service_control start nginx
        ;;
    26)
        service_control stop nginx
        ;;
    27)
        service_control restart nginx
        ;;
    28)
        diagnose_repair
        ;;
    *)
        echo -e "${RedBG} 输入错误：「$menu_num」不是菜单编号，请重新输入 ${Font}"
        menu
        ;;
    esac
}

# [改] 直接执行才进菜单；被 source 时只加载函数，便于测试
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    judge_mode
    list "$1"
fi
