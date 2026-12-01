#!/bin/sh
# installer_tgws_go.sh — TG WS Proxy Go (spatiumstas/tg-ws-proxy-go) для Entware
# Пакет: tg-ws-proxy из feedly (https://spatiumstas.github.io/feedly/)
# Репозиторий: https://github.com/spatiumstas/tg-ws-proxy-go (fork Flowseal, ветка main-go)
#
# Запуск:
#   sh installer_tgws_go.sh
#   curl -fsSL https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/installer_tgws_go.sh | sh
#
# Вызов из nfqws-menu (п.16 → Go):
#   run_menu_remote_sh "16" "TG WS Proxy Go" "$TGWS_GO_INSTALL_URL" 2000

INSTALLER_VERSION="1.0.2"
INSTALLER_FEATURES="feedly-opkg,feedly-dedupe,feedly-cleanup-on-remove,quiet-postinst,stop-rs-on-conflict,domain-refresh"

# ANSI
if [ -t 1 ]; then
  ESC=$(printf '\033')
  RED="${ESC}[0;31m"
  GREEN="${ESC}[0;32m"
  YELLOW="${ESC}[1;33m"
  CYAN="${ESC}[0;36m"
  BOLD="${ESC}[1m"
  NC="${ESC}[0m"
else
  RED= GREEN= YELLOW= CYAN= BOLD= NC=
fi

info()  { printf '%s\n' "${GREEN}[+]${NC} $*"; }
warn()  { printf '%s\n' "${YELLOW}[!]${NC} $*"; }
error() { printf '%s\n' "${RED}[x]${NC} $*"; }
ask()   { printf '%s' "${CYAN}[?]${NC} $*"; }

read_menu() { read -r "$1" < /dev/tty 2>/dev/null || read -r "$1"; }

confirm_yes() {
  ask "${1:-Continue?} [Y/n]: "
  ans=''
  read_menu ans || return 1
  case "$ans" in n|N|н|Н) return 1 ;; esac
  return 0
}

confirm_no() {
  ask "${1:-Continue?} [y/N]: "
  ans=''
  read_menu ans || return 1
  case "$ans" in y|Y|д|Д) return 0 ;; esac
  return 1
}

TG_WS_PROXY_BIN="/opt/bin/tg-ws-proxy"
TG_WS_PROXY_INIT="/opt/etc/init.d/S99tg-ws-proxy"
TG_WS_PROXY_CONF_DIR="/opt/etc/tg-ws-proxy"
TG_WS_PROXY_RS_BIN="/opt/bin/tg-ws-proxy-rs"
TG_WS_PROXY_RS_INIT="/opt/etc/init.d/S99tg-ws-proxy-rs"

is_go_installed() { [ -x "$TG_WS_PROXY_BIN" ] || opkg list-installed 2>/dev/null | grep -q '^tg-ws-proxy '; }

go_version() {
  if opkg list-installed 2>/dev/null | grep -q '^tg-ws-proxy '; then
    opkg list-installed 2>/dev/null | sed -n 's/^tg-ws-proxy - //p' | head -1
    return 0
  fi
  [ -x "$TG_WS_PROXY_BIN" ] || return 1
  "$TG_WS_PROXY_BIN" version 2>/dev/null | head -1
}

# Архитектура feedly: aarch64-3.10 | armv7-3.2 | mips-3.4 | mipsel-3.4
feedly_arch() {
  local name
  while read -r _ name _; do
    case "$name" in
      aarch64-3.10|armv7-3.2|mips-3.4|mipsel-3.4) printf '%s\n' "$name"; return 0 ;;
    esac
  done <<EOF
$(opkg print-architecture 2>/dev/null)
EOF
  case "$(uname -m 2>/dev/null)" in
    aarch64|arm64) printf 'aarch64-3.10\n'; return 0 ;;
    armv7*|arm)    printf 'armv7-3.2\n'; return 0 ;;
    mipsel)        printf 'mipsel-3.4\n'; return 0 ;;
    mips)          printf 'mips-3.4\n'; return 0 ;;
  esac
  return 1
}

ensure_feedly_repo() {
  local arch conf="/opt/etc/opkg/feedly.conf" url name f
  arch=$(feedly_arch) || {
    error "Архитектура не поддерживается feedly (нужны aarch64-3.10 / armv7-3.2 / mips-3.4 / mipsel-3.4)."
    return 1
  }
  name="feedly_${arch}"
  url="https://spatiumstas.github.io/feedly/${arch}"
  mkdir -p /opt/etc/opkg
  # Единый conf: feedly.conf. Старые feedly_<arch>.conf / дубли src/gz — убрать.
  for f in /opt/etc/opkg/feedly*.conf /opt/etc/opkg/feedly*.conf.disabled; do
    [ -f "$f" ] || continue
    case "$f" in
      */feedly.conf) continue ;;
    esac
    info "Удаляю дубль feedly: $f"
    rm -f "$f"
  done
  if [ -f /opt/etc/opkg.conf ]; then
    if grep -qE "^[[:space:]]*src/gz[[:space:]]+${name}[[:space:]]" /opt/etc/opkg.conf 2>/dev/null; then
      sed -i -e "/^[[:space:]]*src\\/gz[[:space:]]*${name}[[:space:]]/d" /opt/etc/opkg.conf 2>/dev/null || true
      info "Убран дубль ${name} из /opt/etc/opkg.conf"
    fi
  fi
  printf 'src/gz %s %s\n' "$name" "$url" > "$conf"
  info "Репозиторий feedly: $url  →  $conf"
  return 0
}

# Снять feedly-репо, если больше не нужен (только tg-ws-proxy из feedly).
remove_feedly_repo() {
  local f
  for f in /opt/etc/opkg/feedly.conf /opt/etc/opkg/feedly_*.conf; do
    [ -f "$f" ] || continue
    info "Удаляю репозиторий: $f"
    rm -f "$f"
  done
  if [ -f /opt/etc/opkg.conf ]; then
    if grep -qE '^[[:space:]]*src/gz[[:space:]]+feedly_' /opt/etc/opkg.conf 2>/dev/null; then
      sed -i -e '/^[[:space:]]*src\/gz[[:space:]]*feedly_/d' /opt/etc/opkg.conf 2>/dev/null || true
      info "Убраны src/gz feedly_* из /opt/etc/opkg.conf"
    fi
  fi
  rm -f /opt/var/opkg-lists/feedly_* 2>/dev/null || true
}

stop_rs_if_running() {
  if [ -x "$TG_WS_PROXY_RS_INIT" ] || [ -x "$TG_WS_PROXY_RS_BIN" ]; then
    warn "Найден tg-ws-proxy-rs — останавливаем (общий порт 1443)."
    [ -x "$TG_WS_PROXY_RS_INIT" ] && "$TG_WS_PROXY_RS_INIT" stop 2>/dev/null
    [ -x "$TG_WS_PROXY_RS_INIT" ] && chmod -x "$TG_WS_PROXY_RS_INIT" 2>/dev/null
  fi
}

# Один статус + одна ссылка, без повторов Shutting/Starting.
_show_once() {
  local out
  if [ -x "$TG_WS_PROXY_INIT" ]; then
    out=$("$TG_WS_PROXY_INIT" status 2>/dev/null) || out=""
    if [ -n "$out" ]; then
      printf '%s\n' "$out" | awk '
        /Connect link:/ { if (!seen++) print; next }
        /alive|dead|running|stopped/ { print; next }
        /^[[:space:]]*$/ { next }
        { if (++n <= 3) print }
      '
    fi
  fi
}

install_go() {
  info "installer_tgws_go.sh  v${INSTALLER_VERSION}"
  info "фичи: ${INSTALLER_FEATURES}"
  info "Источник: spatiumstas/tg-ws-proxy-go → пакет tg-ws-proxy (feedly)"

  ensure_feedly_repo || return 1
  stop_rs_if_running

  export PATH="/opt/bin:/opt/sbin:/opt/usr/bin:/bin:/sbin:/usr/bin:/usr/sbin:$PATH"
  pgrep -x opkg >/dev/null 2>&1 && kill -9 $(pgrep -x opkg) 2>/dev/null
  rm -f /opt/tmp/opkg.lock /var/lock/opkg.lock 2>/dev/null

  info "opkg update (feedly)…"
  if ! opkg update 2>/dev/null; then
    warn "opkg update с ошибками — пробуем install всё равно."
  fi

  if is_go_installed; then
    info "Уже установлено: $(go_version 2>/dev/null || echo tg-ws-proxy)"
    if confirm_yes "Переустановить/обновить tg-ws-proxy?"; then
      # postinst сам стартует сервис и печатает link — глушим лишний шум
      opkg install --force-reinstall tg-ws-proxy >/tmp/tgws-go-opkg.log 2>&1 || {
        error "opkg install tg-ws-proxy не удался."
        tail -20 /tmp/tgws-go-opkg.log 2>/dev/null
        return 1
      }
      grep -E 'Configuring|Installing|Collected errors|Generated SECRET' /tmp/tgws-go-opkg.log 2>/dev/null || true
    else
      return 0
    fi
  else
    confirm_yes "Установить tg-ws-proxy (Go) из feedly?" || return 0
    opkg install tg-ws-proxy >/tmp/tgws-go-opkg.log 2>&1 || {
      error "opkg install tg-ws-proxy не удался."
      warn "Проверьте: opkg update && opkg list | grep tg-ws-proxy"
      tail -20 /tmp/tgws-go-opkg.log 2>/dev/null
      return 1
    }
    grep -E 'Configuring|Installing|Collected errors|Generated SECRET' /tmp/tgws-go-opkg.log 2>/dev/null || true
  fi
  rm -f /tmp/tgws-go-opkg.log

  # postinst уже сделал start. Доп. start только если процесс не жив (без restart → без дублей).
  if [ -x "$TG_WS_PROXY_INIT" ]; then
    if ! "$TG_WS_PROXY_INIT" status 2>/dev/null | grep -qiE 'alive|running'; then
      "$TG_WS_PROXY_INIT" start >/dev/null 2>&1 || true
    fi
  fi

  echo
  info "Установлено: $(go_version 2>/dev/null || echo ok)"
  _show_once
  printf '%s\n' "  binary: $TG_WS_PROXY_BIN"
  printf '%s\n' "  init:   $TG_WS_PROXY_INIT"
  printf '%s\n' "  config: $TG_WS_PROXY_CONF_DIR/"
  info "Go-версия сама обновляет CF-домены с GitHub (Flowseal) раз в час."
  return 0
}

remove_go() {
  is_go_installed || { warn "tg-ws-proxy не установлен."; return 0; }
  confirm_no "Удалить tg-ws-proxy (Go)?" || return 0
  [ -x "$TG_WS_PROXY_INIT" ] && "$TG_WS_PROXY_INIT" stop 2>/dev/null
  if opkg list-installed 2>/dev/null | grep -q '^tg-ws-proxy '; then
    opkg remove tg-ws-proxy 2>/dev/null || true
  fi
  rm -f "$TG_WS_PROXY_BIN" "$TG_WS_PROXY_INIT" 2>/dev/null
  info "tg-ws-proxy удалён."
  if [ -d "$TG_WS_PROXY_CONF_DIR" ]; then
    if confirm_no "Удалить конфиг и секрет ($TG_WS_PROXY_CONF_DIR)?"; then
      rm -rf "$TG_WS_PROXY_CONF_DIR"
      info "Каталог $TG_WS_PROXY_CONF_DIR удалён."
    else
      info "Конфиг оставлен в $TG_WS_PROXY_CONF_DIR."
    fi
  fi
  if confirm_yes "Удалить репозиторий feedly (/opt/etc/opkg/feedly*.conf)?"; then
    remove_feedly_repo
  else
    info "Репозиторий feedly оставлен."
  fi
  return 0
}

# ---------------------------------------------------------------------------
if ! command -v opkg >/dev/null 2>&1; then
  error "opkg не найден. Скрипт для Entware (Keenetic)."
  exit 1
fi

case "${1:-}" in
  remove|uninstall) remove_go; exit $? ;;
  install|"")       install_go; exit $? ;;
  *)
    error "Использование: $0 [install|remove]"
    exit 1
    ;;
esac
