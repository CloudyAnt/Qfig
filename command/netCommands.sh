#? Commands to operate network.

function ps2port() { #? [lsof] get port which listening by process id
	[ -z "$1" ] && logError "Which pid ?" && return 1
	lsof -aPi -p $1
}

function port2ps() { #? [lsof] get process which listening to port
	[ -z "$1" ] && logError "Which port ?" && return 1
	lsof -nP -iTCP -sTCP:LISTEN | grep $1
}

#? If unable to visit website by domain, flush the dns cache, if useless, switch to google or other public dns
function flushdnscache() { #? [dscacheutil, killall] flush dns cache
    if type dscacheutil >/dev/null 2>&1 && type killall >/dev/null 2>&1; then
        if sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder; then
            logSuccess "DNS cache just been flushed (using command \e[1mdscacheutil\e[0m and \e[1mkillall\e[0m)"
        fi
    else
        logError "This device is temporarily not support"
    fi
}

_SAVED_PROXIES_FILE=$_QFIG_LOCAL/savedProxies
_SAVED_NO_PROXY_FILE=$_QFIG_LOCAL/savedNoProxy

function _loadShellProxySettings() { #x load saved proxy settings as data
    local line=''
    if [ -f "$_SAVED_PROXIES_FILE" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            line=${line%$'\r'}
            case "$line" in
                ALL_PROXY=*|http_proxy=*|https_proxy=*|ftp_proxy=*) export "$line" ;;
            esac
        done < "$_SAVED_PROXIES_FILE"
    fi
    if [ -f "$_SAVED_NO_PROXY_FILE" ]; then
        if IFS= read -r line < "$_SAVED_NO_PROXY_FILE" || [ -n "$line" ]; then
            line=${line%$'\r'}
            export no_proxy="$line" NO_PROXY="$line"
        fi
    fi
}
_loadShellProxySettings

function _saveShellProxySettings() { #x write and replace a saved settings file
    local file=$1 temp
    shift
    if [ ! -d "$file" ] && temp=$(mktemp "$file.XXXXXX"); then
        if printf '%s\n' "$@" > "$temp" && mv -f -- "$temp" "$file"; then
            return 0
        fi
        rm -f -- "$temp"
    fi
    logError "Could not save proxy settings to $file"
    return 1
}

function shellproxy() { #? show or set proxies and no_proxy. Run shellproxy -h for usage
    local OPTIND=1 OPTARG option action='' endpoint port='' httpProxy socksProxy
    local portPattern='^[0-9]{1,5}$'
    local hostPattern='^([A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*\.?|\[[0-9A-Fa-f:.]*:[0-9A-Fa-f:.]*\])(:[0-9]{1,5})?$'
    local bypassPattern='^[^,[:space:][:cntrl:]]+(,[^,[:space:][:cntrl:]]+)*$'

    # Treat -n as a switch so it can take a list operand or combine with -c.
    while getopts ':chnp:' option; do
        case "$option" in
            c|h|n) action+=$option ;;
            p) action+=p; port=$OPTARG ;;
            *) logError "Invalid arguments. Run shellproxy -h for usage"; return 1 ;;
        esac
    done
    shift "$((OPTIND - 1))"

    case "$action:$#" in
        :0)
            logInfo "ALL_PROXY=${ALL_PROXY-}"
            logInfo "http_proxy=${http_proxy-}"
            logInfo "https_proxy=${https_proxy-}"
            logInfo "ftp_proxy=${ftp_proxy-}"
            logInfo "no_proxy=${no_proxy-}"
            return
            ;;
        h:0)
            logInfo 'Usage: shellproxy [<host>[:<port>] | -p <port> | -n <list> | -c [-n] | -nc | -h]
  No arguments       Show proxies and no_proxy
  <host>[:<port>]    Set a proxy endpoint that supports HTTP and SOCKS5
  -p <port>          Set a local proxy endpoint that supports HTTP and SOCKS5
  -n <list>          Set no_proxy, e.g. localhost,127.0.0.1,.example.com
  -c                 Clear proxies
  -c -n, -nc         Clear no_proxy
  -h                 Show this help'
            return
            ;;
        c:0)
            if ! rm -f -- "$_SAVED_PROXIES_FILE"; then
                logError "Could not clear saved proxies"
                return 1
            fi
            unset ALL_PROXY http_proxy https_proxy ftp_proxy
            logInfo "Unset proxies"
            return
            ;;
        cn:0|nc:0)
            if ! rm -f -- "$_SAVED_NO_PROXY_FILE"; then
                logError "Could not clear saved no_proxy"
                return 1
            fi
            unset no_proxy NO_PROXY
            logInfo "Unset no_proxy"
            return
            ;;
        n:1)
            if [[ "$1" == -* || ! "$1" =~ $bypassPattern ]]; then
                logError "Specify a comma-separated no_proxy list without spaces or empty entries"
                return 1
            fi
            _saveShellProxySettings "$_SAVED_NO_PROXY_FILE" "$1" || return 1
            export no_proxy="$1" NO_PROXY="$1"
            logSuccess "Set no_proxy=$no_proxy"
            return
            ;;
        p:0)
            endpoint="127.0.0.1:$port"
            ;;
        :1)
            endpoint=$1
            if [[ ! "$endpoint" =~ $hostPattern ]]; then
                logError "Specify a host or host:port. Enclose IPv6 addresses in brackets"
                return 1
            fi
            if [[ "$endpoint" == *:* && "$endpoint" != *']' ]]; then
                port=${endpoint##*:}
            fi
            ;;
        *)
            logError "Invalid arguments. Run shellproxy -h for usage"
            return 1
            ;;
    esac

    if [[ "$action" == p || -n "$port" ]]; then
        if [[ ! "$port" =~ $portPattern ]] || (( 10#$port < 1 || 10#$port > 65535 )); then
            logError "Specify a decimal port from 1 to 65535"
            return 1
        fi
        endpoint="${endpoint%:*}:$((10#$port))"
    fi

    socksProxy="socks5://$endpoint"
    httpProxy="http://$endpoint"
    _saveShellProxySettings "$_SAVED_PROXIES_FILE" \
        "ALL_PROXY=$socksProxy" "http_proxy=$httpProxy" "https_proxy=$httpProxy" "ftp_proxy=$httpProxy" || return 1
    export ALL_PROXY="$socksProxy" http_proxy="$httpProxy" https_proxy="$httpProxy" ftp_proxy="$httpProxy"
    logSuccess "Set proxies to $endpoint"
}

#? curl directly without preoxy
alias direct="curl --noproxy '*'"

function ipt() { #? [iptables] simplified iptables ops
    local command=$1
    local port=$2
    if [[ -n "$command" && ! "$port" =~ ^[0-9]+$ ]]; then
        logError "Port should be decimal!" && return 1
    fi
    if [ -z "$command" ]; then
        iptables -L -n --line-numbers
    elif [ "a" = "$command" ]; then
        iptables -A INPUT -p tcp --dport $port -j ACCEPT
        logInfo "Added port $port to INPUT chain."
    elif [ "d" = "$command" ]; then
        iptables -D INPUT -p tcp --dport $port -j ACCEPT
        logInfo "Deleted port $port from INPUT chain."
    fi
}

function myip() { #? get current public ip address
    local type=${1:-""}
    if [ "$type" = "-4" ] || [ "$type" = "ipv4" ]; then
        if command -v curl >/dev/null 2>&1; then
            curl -s -4 ifconfig.me
        elif command -v wget >/dev/null 2>&1; then
            wget -q -O- -4 ifconfig.me
        else
            logError "Neither curl nor wget is available"
            return 1
        fi
    elif [ "$type" = "-6" ] || [ "$type" = "ipv6" ]; then
        if command -v curl >/dev/null 2>&1; then
            curl -s -6 ifconfig.me
        elif command -v wget >/dev/null 2>&1; then
            wget -q -O- -6 ifconfig.me
        else
            logError "Neither curl nor wget is available"
            return 1
        fi
    else
        if command -v curl >/dev/null 2>&1; then
            logInfo "IPv4: $(curl -s -4 ifconfig.me)"
            logInfo "IPv6: $(curl -s -6 ifconfig.me 2>/dev/null || echo 'N/A')"
        elif command -v wget >/dev/null 2>&1; then
            logInfo "IPv4: $(wget -q -O- -4 ifconfig.me)"
            logInfo "IPv6: $(wget -q -O- -6 ifconfig.me 2>/dev/null || echo 'N/A')"
        else
            logError "Neither curl nor wget is available"
            return 1
        fi
    fi
}

function _localipOf() { #x print the first usable ip of family 4 or 6, preferring the default route interface
    local family=$1 dev candidates pattern exclude
    if [ "$family" = 4 ]; then
        pattern='inet [0-9.]+'; exclude='^(127\.|169\.254\.)'
    else
        pattern='inet6 [0-9a-fA-F:]+'; exclude='^(::|fe80:)'
    fi
    if command -v ip >/dev/null 2>&1; then
        dev=$(ip -$family route show default 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit }}')
        [ -n "$dev" ] && candidates=$(ip -$family addr show dev "$dev" 2>/dev/null)
        candidates="$candidates"$'\n'"$(ip -$family addr show)"
    else
        if [ "$family" = 4 ]; then
            dev=$(route -n get default 2>/dev/null | awk '/interface:/ {print $2}')
        else
            dev=$(route -n get -inet6 default 2>/dev/null | awk '/interface:/ {print $2}')
        fi
        [ -n "$dev" ] && candidates=$(ifconfig "$dev" 2>/dev/null)
        candidates=$(echo "$candidates"$'\n'"$(ifconfig)" | /usr/bin/sed 's/[[:cntrl:]]\[[0-9;]*m//g')
    fi
    echo "$candidates" | grep -oE "$pattern" | awk '{print $2}' | grep -viE "$exclude" | head -1
}

function localip() { #? get local network ip address, -4 for ipv4 only, -6 for ipv6 only
    local type=${1:-""}
    if ! command -v ip >/dev/null 2>&1 && ! command -v ifconfig >/dev/null 2>&1; then
        logError "Neither ip nor ifconfig is available"
        return 1
    fi
    if [ "$type" = "-4" ] || [ "$type" = "ipv4" ]; then
        _localipOf 4
    elif [ "$type" = "-6" ] || [ "$type" = "ipv6" ]; then
        _localipOf 6
    else
        logInfo "IPv4: $(_localipOf 4)"
        logInfo "IPv6: $(_localipOf 6)"
    fi
}
