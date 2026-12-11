#!/bin/sh
#
# installer_EasyTier.sh
# Максимально автоматизированная установка easytier-mini на Netcraze / Keenetic (Entware)
# Поддержка разных архитектур (mipsel, mips, aarch64, armv7* и др.)
#
# Использование:
#   sh installer_EasyTier.sh                  # интерактивно / с авто-определением
#   ET_NETWORK_NAME=mynet ET_NETWORK_SECRET=secret sh installer_EasyTier.sh
#   ET_VIRTUAL_IP=10.144.144.1 ET_PROXY_CIDR=192.168.1.0/24 ET_EXIT_NODE=1 sh installer_EasyTier.sh
#
# Переменные окружения (все опциональны):
#   ET_VERSION          - версия (по умолчанию v2.7.0)
#   ET_ARCH             - принудительная архитектура (mipsel, mips, aarch64, armv7hf ...)
#   ET_NETWORK_NAME     - имя сети
#   ET_NETWORK_SECRET   - секрет сети
#   ET_VIRTUAL_IP       - виртуальный IP роутера (по умолчанию 10.144.144.1)
#   ET_PROXY_CIDR       - локальная подсеть для проксирования (авто-определение)
#   ET_HOSTNAME         - hostname в mesh
#   ET_EXIT_NODE        - 1 = включить режим exit-node
#   ET_PEERS            - список peers через запятую (по умолчанию публичные TCP+WSS)
#   ET_NO_START         - 1 = не запускать сервис после установки
#   ET_GH_PROXY         - префикс прокси GitHub (например https://ghproxy.net/)
#   ET_FORCE            - 1 = переустановить даже если уже стоит

set -e

# ---------- Константы ----------
DEFAULT_VERSION="v2.7.0"
INSTALL_BIN="/opt/bin/easytier-mini"
CONFIG_DIR="/opt/etc/easytier"
CONFIG_FILE="${CONFIG_DIR}/config.toml"
INIT_SCRIPT="/opt/etc/init.d/S90easytier"
NETFILTER_HOOK="/opt/etc/ndm/netfilter.d/010-easytier.sh"
TMP_DIR="/tmp/easytier-install-$$"
VIRTUAL_NET="10.144.144.0/24"

# ---------- Цвета (если терминал поддерживает) ----------
if [ -t 1 ]; then
    RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
    BLUE='\033[0;34m'; NC='\033[0m'
else
    RED=''; GREEN=''; YELLOW=''; BLUE=''; NC=''
fi

info()  { printf "${GREEN}[INFO]${NC} %s\n" "$*"; }
warn()  { printf "${YELLOW}[WARN]${NC} %s\n" "$*"; }
error() { printf "${RED}[ERROR]${NC} %s\n" "$*" >&2; }
die()   { error "$*"; exit 1; }

# ---------- Проверки окружения ----------
check_root() {
    if [ "$(id -u)" -ne 0 ]; then
        die "Скрипт нужно запускать от root (через SSH Entware)"
    fi
}

check_entware() {
    if [ ! -x /opt/bin/opkg ]; then
        die "Entware не найден (/opt/bin/opkg). Сначала установите «Поддержка открытых пакетов» и разверните Entware."
    fi
    # PATH для Entware
    export PATH="/opt/sbin:/opt/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
}

install_deps() {
    info "Проверка зависимостей (curl, unzip, iptables)..."
    NEED_UPDATE=""
    command -v curl  >/dev/null 2>&1 || NEED_UPDATE="$NEED_UPDATE curl"
    command -v unzip >/dev/null 2>&1 || NEED_UPDATE="$NEED_UPDATE unzip"
    # iptables обычно уже есть, но на всякий случай
    if ! command -v iptables >/dev/null 2>&1; then
        NEED_UPDATE="$NEED_UPDATE iptables"
    fi

    if [ -n "$NEED_UPDATE" ]; then
        info "Устанавливаю:$NEED_UPDATE"
        opkg update || warn "opkg update не удался, продолжаю..."
        # shellcheck disable=SC2086
        opkg install $NEED_UPDATE || die "Не удалось установить зависимости"
    else
        info "Все зависимости уже установлены"
    fi
}

# ---------- Определение архитектуры ----------
detect_arch() {
    if [ -n "$ET_ARCH" ]; then
        ARCH="$ET_ARCH"
        info "Архитектура задана вручную: $ARCH"
        return
    fi

    MACHINE=$(uname -m 2>/dev/null || echo unknown)
    case "$MACHINE" in
        mipsel|mips*)
            # Различаем endianness
            if echo "$MACHINE" | grep -q "mipsel"; then
                ARCH="mipsel"
            else
                # Пробуем определить через /proc или compiler
                if [ -f /proc/cpuinfo ] && grep -qi "Little Endian\|mipsel" /proc/cpuinfo 2>/dev/null; then
                    ARCH="mipsel"
                else
                    # Большинство Keenetic mipsel
                    ARCH="mipsel"
                    warn "Не удалось точно определить endianness, использую mipsel (типично для Keenetic)"
                fi
            fi
            ;;
        aarch64|arm64)
            ARCH="aarch64"
            ;;
        armv7l|armv7*)
            # Предпочитаем hard-float если доступен
            if [ -f /lib/ld-linux-armhf.so.3 ] || [ -f /opt/lib/ld-linux-armhf.so.3 ]; then
                ARCH="armv7hf"
            else
                ARCH="armv7"
            fi
            ;;
        armv6l|arm*)
            if [ -f /lib/ld-linux-armhf.so.3 ] || [ -f /opt/lib/ld-linux-armhf.so.3 ]; then
                ARCH="armhf"
            else
                ARCH="arm"
            fi
            ;;
        x86_64|amd64)
            ARCH="x86_64"
            ;;
        riscv64)
            ARCH="riscv64"
            ;;
        loongarch64)
            ARCH="loongarch64"
            ;;
        *)
            die "Неподдерживаемая архитектура: $MACHINE. Задайте ET_ARCH вручную (mipsel, aarch64, armv7hf ...)"
            ;;
    esac
    info "Обнаружена архитектура: $ARCH (uname -m = $MACHINE)"
}

# ---------- Определение локальной подсети ----------
detect_lan_cidr() {
    if [ -n "$ET_PROXY_CIDR" ]; then
        PROXY_CIDR="$ET_PROXY_CIDR"
        info "Подсеть задана вручную: $PROXY_CIDR"
        return
    fi

    # Пробуем br0 (типично для Keenetic)
    IFACE=""
    for cand in br0 br-lan lan0 eth0; do
        if ip link show "$cand" >/dev/null 2>&1; then
            IFACE="$cand"
            break
        fi
    done

    if [ -n "$IFACE" ]; then
        # Получаем IP/маску
        CIDR=$(ip -4 addr show dev "$IFACE" 2>/dev/null | awk '/inet / {print $2}' | head -1)
        if [ -n "$CIDR" ]; then
            # Превращаем 192.168.1.1/24 в 192.168.1.0/24
            IP=$(echo "$CIDR" | cut -d/ -f1)
            MASK=$(echo "$CIDR" | cut -d/ -f2)
            # Простой расчёт network address для /24 и /16 (самые частые)
            case "$MASK" in
                24)
                    NET=$(echo "$IP" | cut -d. -f1-3).0
                    PROXY_CIDR="${NET}/24"
                    ;;
                16)
                    NET=$(echo "$IP" | cut -d. -f1-2).0.0
                    PROXY_CIDR="${NET}/16"
                    ;;
                23|22|21|20|19|18|17)
                    # Оставляем как есть (не идеально, но лучше чем ничего)
                    PROXY_CIDR="$CIDR"
                    ;;
                *)
                    PROXY_CIDR="${IP%.*}.0/24"
                    ;;
            esac
            info "Локальная подсеть с $IFACE: $PROXY_CIDR"
            return
        fi
    fi

    PROXY_CIDR="192.168.1.0/24"
    warn "Не удалось определить локальную подсеть, использую $PROXY_CIDR (можно переопределить ET_PROXY_CIDR)"
}

detect_hostname() {
    if [ -n "$ET_HOSTNAME" ]; then
        HOSTNAME="$ET_HOSTNAME"
        return
    fi
    HOSTNAME=$(hostname 2>/dev/null || cat /proc/sys/kernel/hostname 2>/dev/null || echo "keenetic")
    # Делаем более читаемым
    HOSTNAME=$(echo "$HOSTNAME" | tr ' ' '-' | tr -cd 'A-Za-z0-9._-')
    [ -z "$HOSTNAME" ] && HOSTNAME="keenetic-router"
    info "Hostname: $HOSTNAME"
}

generate_secrets() {
    if [ -z "$ET_NETWORK_NAME" ]; then
        # Генерируем уникальное имя
        RAND=$(head -c 8 /dev/urandom 2>/dev/null | od -An -tx1 | tr -d ' \n' | head -c 12)
        ET_NETWORK_NAME="keenetic-${RAND}"
        info "Сгенерирован network_name: $ET_NETWORK_NAME"
    else
        info "network_name: $ET_NETWORK_NAME"
    fi

    if [ -z "$ET_NETWORK_SECRET" ]; then
        ET_NETWORK_SECRET=$(head -c 24 /dev/urandom 2>/dev/null | od -An -tx1 | tr -d ' \n')
        [ -z "$ET_NETWORK_SECRET" ] && ET_NETWORK_SECRET=$(date +%s%N | sha256sum 2>/dev/null | head -c 32)
        [ -z "$ET_NETWORK_SECRET" ] && ET_NETWORK_SECRET="ChangeMe-$(date +%s)"
        info "Сгенерирован network_secret (сохраните его!)"
    else
        info "network_secret задан вручную"
    fi
}

# ---------- Скачивание ----------
download_binary() {
    VERSION="${ET_VERSION:-$DEFAULT_VERSION}"
    # Нормализуем версию (добавляем v если нет)
    case "$VERSION" in
        v*) ;;
        *) VERSION="v$VERSION" ;;
    esac

    FILENAME="easytier-mini-linux-${ARCH}-${VERSION}.zip"
    BASE_URL="https://github.com/EasyTier/easytier-mini/releases/download/${VERSION}/${FILENAME}"

    if [ -n "$ET_GH_PROXY" ]; then
        DOWNLOAD_URL="${ET_GH_PROXY}${BASE_URL}"
    else
        DOWNLOAD_URL="$BASE_URL"
    fi

    info "Скачиваю $FILENAME ..."
    mkdir -p "$TMP_DIR"
    cd "$TMP_DIR"

    if ! curl -fL --connect-timeout 15 --max-time 120 -o "$FILENAME" "$DOWNLOAD_URL"; then
        # Пробуем без версии в имени (на всякий случай) и с proxy
        warn "Прямая загрузка не удалась, пробую зеркало ghproxy..."
        DOWNLOAD_URL="https://ghproxy.net/${BASE_URL}"
        curl -fL --connect-timeout 15 --max-time 120 -o "$FILENAME" "$DOWNLOAD_URL" \
            || die "Не удалось скачать $FILENAME. Проверьте доступ к GitHub или задайте ET_GH_PROXY / скачайте вручную."
    fi

    info "Распаковываю..."
    unzip -o -q "$FILENAME" || die "Ошибка распаковки"
    # Бинарник может лежать в корне или в подпапке
    BIN_SRC=$(find . -type f -name "easytier-mini" | head -1)
    if [ -z "$BIN_SRC" ]; then
        # Иногда просто исполняемый файл без расширения
        BIN_SRC=$(find . -type f -executable | head -1)
    fi
    [ -n "$BIN_SRC" ] || die "В архиве не найден бинарник easytier-mini"

    mkdir -p /opt/bin
    cp -f "$BIN_SRC" "$INSTALL_BIN"
    chmod 755 "$INSTALL_BIN"
    info "Установлен: $INSTALL_BIN"
    "$INSTALL_BIN" --version 2>/dev/null || true
}

# ---------- Конфиг ----------
create_config() {
    VIRTUAL_IP="${ET_VIRTUAL_IP:-10.144.144.1}"
    EXIT_NODE_FLAG="false"
    [ "${ET_EXIT_NODE:-0}" = "1" ] && EXIT_NODE_FLAG="true"

    # Peers по умолчанию — TCP + WSS (лучше проходят DPI)
    if [ -n "$ET_PEERS" ]; then
        PEERS_TOML=""
        OLD_IFS="$IFS"
        IFS=','
        for p in $ET_PEERS; do
            p=$(echo "$p" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            [ -n "$p" ] && PEERS_TOML="${PEERS_TOML}
[[peer]]
uri = \"${p}\""
        done
        IFS="$OLD_IFS"
    else
        PEERS_TOML='
[[peer]]
uri = "tcp://public.easytier.top:11010"

[[peer]]
uri = "wss://public.easytier.top:11012"'
    fi

    mkdir -p "$CONFIG_DIR"

    cat > "$CONFIG_FILE" << EOF
# Автоматически сгенерировано installer_EasyTier.sh
# $(date)

hostname = "${HOSTNAME}"
ipv4 = "${VIRTUAL_IP}"
dhcp = false
listeners = []

[network_identity]
network_name = "${ET_NETWORK_NAME}"
network_secret = "${ET_NETWORK_SECRET}"
${PEERS_TOML}

[[proxy_network]]
cidr = "${PROXY_CIDR}"

[flags]
default_protocol = "tcp"
enable_encryption = true
enable_ipv6 = false
enable_exit_node = ${EXIT_NODE_FLAG}
mtu = 1360
EOF

    info "Конфиг записан: $CONFIG_FILE"
    echo "---------- config.toml ----------"
    cat "$CONFIG_FILE"
    echo "---------------------------------"
}

# ---------- Init-скрипт (Entware style) ----------
create_init() {
    cat > "$INIT_SCRIPT" << 'EOF'
#!/bin/sh

ENABLED=yes
PROCS=easytier-mini
ARGS="-c /opt/etc/easytier/config.toml"
PREARGS=""
DESC=$PROCS
PATH=/opt/sbin:/opt/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

. /opt/etc/init.d/rc.func
EOF
    chmod 755 "$INIT_SCRIPT"
    info "Init-скрипт: $INIT_SCRIPT"
}

# ---------- Netfilter hook для KeeneticOS ----------
create_netfilter_hook() {
    mkdir -p /opt/etc/ndm/netfilter.d

    cat > "$NETFILTER_HOOK" << 'EOF'
#!/bin/sh
# Разрешаем трафик EasyTier (tun0) и MASQUERADE для виртуальной сети

if [ "$table" = "filter" ]; then
    iptables -C INPUT   -i tun0 -j ACCEPT 2>/dev/null || iptables -I INPUT   -i tun0 -j ACCEPT
    iptables -C FORWARD -i tun0 -j ACCEPT 2>/dev/null || iptables -I FORWARD -i tun0 -j ACCEPT
    iptables -C FORWARD -o tun0 -j ACCEPT 2>/dev/null || iptables -I FORWARD -o tun0 -j ACCEPT
fi

if [ "$table" = "nat" ]; then
    # MASQUERADE исходящего трафика из mesh в локальную сеть
    iptables -t nat -C POSTROUTING -s 10.144.144.0/24 -o br0 -j MASQUERADE 2>/dev/null \
        || iptables -t nat -I POSTROUTING -s 10.144.144.0/24 -o br0 -j MASQUERADE
fi
EOF
    chmod 755 "$NETFILTER_HOOK"
    info "Netfilter hook: $NETFILTER_HOOK"
}

# ---------- Запуск ----------
start_service() {
    if [ "${ET_NO_START:-0}" = "1" ]; then
        info "ET_NO_START=1 — сервис не запускаю"
        return
    fi

    # Останавливаем если уже запущен
    if [ -x "$INIT_SCRIPT" ]; then
        "$INIT_SCRIPT" stop 2>/dev/null || true
        sleep 1
    fi

    info "Запускаю EasyTier..."
    "$INIT_SCRIPT" start || warn "Не удалось запустить через init-скрипт, пробую вручную..."

    # На всякий случай прямой запуск в фоне (если init не сработал)
    if ! pgrep -f "easytier-mini" >/dev/null 2>&1; then
        nohup "$INSTALL_BIN" -c "$CONFIG_FILE" >/opt/var/log/easytier.log 2>&1 &
        sleep 2
    fi

    if pgrep -f "easytier-mini" >/dev/null 2>&1; then
        info "EasyTier успешно запущен"
    else
        warn "Процесс не найден. Проверьте логи: logread | grep -i easytier  или  cat /opt/var/log/easytier.log"
    fi
}

# ---------- Финальный вывод ----------
print_summary() {
    echo ""
    echo "${GREEN}========================================${NC}"
    echo "${GREEN}  EasyTier успешно установлен!${NC}"
    echo "${GREEN}========================================${NC}"
    echo ""
    echo "  Бинарник:     $INSTALL_BIN"
    echo "  Конфиг:       $CONFIG_FILE"
    echo "  Init:         $INIT_SCRIPT"
    echo "  Virtual IP:   ${ET_VIRTUAL_IP:-10.144.144.1}"
    echo "  Proxy CIDR:   $PROXY_CIDR"
    echo "  Hostname:     $HOSTNAME"
    echo ""
    echo "  ${BLUE}network_name:${NC}   $ET_NETWORK_NAME"
    echo "  ${BLUE}network_secret:${NC} $ET_NETWORK_SECRET"
    echo ""
    echo "  Сохраните network_name и network_secret — они нужны для подключения других устройств!"
    echo ""
    echo "  Управление:"
    echo "    $INIT_SCRIPT start|stop|restart"
    echo "    logread | grep -i easytier"
    echo ""
    echo "  На клиентах (телефон/ПК) укажите те же network_name / network_secret"
    echo "  и peer: tcp://public.easytier.top:11010"
    echo ""
    if [ "${ET_EXIT_NODE:-0}" = "1" ]; then
        echo "  Режим Exit Node включён — клиенты смогут выходить в интернет через этот роутер."
    fi
    echo ""
}

# ---------- Cleanup ----------
cleanup() {
    rm -rf "$TMP_DIR" 2>/dev/null || true
}
trap cleanup EXIT

# ==================== MAIN ====================
main() {
    echo ""
    info "=== installer_EasyTier.sh (макс. автоматизация для Keenetic/Netcraze) ==="
    echo ""

    check_root
    check_entware
    install_deps
    detect_arch
    detect_lan_cidr
    detect_hostname
    generate_secrets

    if [ -x "$INSTALL_BIN" ] && [ "${ET_FORCE:-0}" != "1" ]; then
        warn "easytier-mini уже установлен. Для переустановки задайте ET_FORCE=1"
        # Всё равно обновляем конфиг и хуки
    else
        download_binary
    fi

    create_config
    create_init
    create_netfilter_hook
    start_service
    print_summary
}

main "$@"
