#!/bin/sh
# nfqws-menu.sh — интерактивное меню установки/управления
# nfqws-keenetic / nfqws2-keenetic / nfqws-keenetic-web для Entware (Keenetic / Netcraze)
# Репозиторий стратегий: https://github.com/rndnaame/nfqws-menu
#
# Версионирование (MAJOR.MINOR.PATCH):
#   PATCH (+0.0.1) — небольшие правки
#   MINOR (+0.1.0) — средние изменения
#   MAJOR (+1.0.0) — критические изменения

set -e

SCRIPT_VERSION="0.11.45"

RAW_BASE="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main"
STRATEGIES_API="https://api.github.com/repos/rndnaame/nfqws-menu/contents/strategies"

# Туннели для fallback-скачивания, если основной канал недоступен (DPI и т.п.)
# Порядок = приоритет. opkgtun0 — usque; opgktun0 — на случай другого имени.
FALLBACK_IFACES="awg0 t2s0 nwg0 opkgtun0 opgktun0"

# Таймауты скачивания (сек). Чуть выше для сильного DPI, но не слишком —
# чтобы быстрее уходить на fallback/зеркало.
CURL_CONNECT_TIMEOUT=5
CURL_MAX_TIME=25
CURL_MAX_TIME_LARGE=180   # rkn.list ~2 МБ и подобные
WGET_TIMEOUT=20

# Рабочий HTTPS-клиент: curl | wget | "" (после http_client_probe).
# Важно: command -v curl успешен и при битых .so / symbol lookup —
# поэтому проверяем реальный запуск curl --version.
HTTP_CLIENT=""
HTTP_CLIENT_WARNED=0

# LD_LIBRARY_PATH не экспортируем глобально: /opt ломает ndmc (OpenSSL),
# system-only ломает Entware wget/curl. Для ndmc — отдельная обёртка.
# Нужно при запуске через CLI Keenetic (exec sh / telnet) и OPKG hooks,
# где LD_LIBRARY_PATH=/opt/lib:/opt/usr/lib:/lib:/usr/lib.
ndmc_cli() {
  # системные libs первыми; иначе ndmc тянет OpenSSL из Entware → system failed
  LD_LIBRARY_PATH=/lib:/usr/lib command ndmc -c "$@"
}

# ---------------------------------------------------------------------------
# Цвета
# ---------------------------------------------------------------------------
if [ -t 1 ]; then
  ESC=$(printf '\033')
  RED="${ESC}[0;31m"
  GREEN="${ESC}[0;32m"
  YELLOW="${ESC}[1;33m"
  BLUE="${ESC}[0;34m"
  CYAN="${ESC}[0;36m"
  MAGENTA="${ESC}[0;35m"
  DIM="${ESC}[2m"
  NC="${ESC}[0m"
  BOLD="${ESC}[1m"
else
  RED= GREEN= YELLOW= BLUE= CYAN= MAGENTA= DIM= NC= BOLD=
fi

# ---------------------------------------------------------------------------
# Язык UI  (/opt/etc/nfqws-menu/nfqws-menu.lang, env NFQWS_MENU_LANG / NFQWS_MENU_UTF8)
# Миграция со старого пути /opt/etc/nfqws-menu.lang
# Авто: SSH → ru, иначе en
# ---------------------------------------------------------------------------
UI_LANG_FILE="/opt/etc/nfqws-menu/nfqws-menu.lang"
if [ ! -f "$UI_LANG_FILE" ] && [ -f /opt/etc/nfqws-menu.lang ]; then
  mkdir -p /opt/etc/nfqws-menu 2>/dev/null || true
  mv /opt/etc/nfqws-menu.lang "$UI_LANG_FILE" 2>/dev/null || \
    cp /opt/etc/nfqws-menu.lang "$UI_LANG_FILE" 2>/dev/null || true
fi

ui_detect_default_lang() {
  case "${NFQWS_MENU_LANG:-}" in
    ru|RU|utf8|UTF8) echo "ru"; return ;;
    en|EN|ascii|ASCII) echo "en"; return ;;
  esac
  case "${NFQWS_MENU_UTF8:-}" in
    1|yes|true|on|ON)  echo "ru"; return ;;
    0|no|false|off|OFF) echo "en"; return ;;
  esac
  if [ -f "$UI_LANG_FILE" ]; then
    case "$(cat "$UI_LANG_FILE" 2>/dev/null | tr -d ' \r\n')" in
      ru|RU) echo "ru"; return ;;
      en|EN) echo "en"; return ;;
    esac
  fi
  if [ -n "${SSH_CONNECTION:-}" ] || [ -n "${SSH_CLIENT:-}" ] || [ -n "${SSH_TTY:-}" ]; then
    echo "ru"; return
  fi
  case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
    *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) echo "ru"; return ;;
  esac
  echo "en"
}

ui_apply_lang() {
  UI_LANG="$1"
  case "$UI_LANG" in
    ru)
      UI_UTF8=1
      RUN_MARK=" ⚡"
      UPD_MARK=" ⭡"
      LBL_UPD_LEGEND="⭡ — доступна новая версия"
      LBL_INSTALLED="Установленные компоненты:"
      LBL_NONE="— ничего не установлено —"
      LBL_COMPONENTS="КОМПОНЕНТЫ"
      LBL_STRATEGIES="СТРАТЕГИИ / СПИСКИ"
      LBL_UTILS="УТИЛИТЫ"
      LBL_REMOVE="СЕРВИС"
      LBL_S1="Сжать bin/sbin (UPX)"
      LBL_S2="Dropbear fix"
      LBL_S3="Починить OPKG"
      LBL_U="Обновить все пакеты"
      LBL_1="Установка NFQWS / NFQWS2"
      LBL_3="Выбор стратегии"
      LBL_4="Обновить IPSet List"
      LBL_5="Загрузить rkn.list (125k+ доменов)"
      LBL_6="Обход блокировки DoT/DoH"
      LBL_7="Смена активных fake:blob"
      LBL_8="Обновление hosts"
      LBL_9="Управление DoT/DoH"
      LBL_DISCORD="Discord: все пакеты в nfqws2"
      LBL_88="Удаление пакетов"
      LBL_99="Обновить скрипт"
      LBL_00="Выход"
      LBL_PROMPT="Выберите пункт [Enter = выход]: "
      LBL_BACK="Нажмите Enter для возврата в меню..."
      LBL_MODEL="Модель:"
      LBL_LANG="Language: RU"
      LBL_INVALID="Неверный пункт меню"
      LBL_BACK_ITEM="Назад"
      LBL_CANCEL="Отмена"
      LBL_YOUR_CHOICE="Ваш выбор"
      LBL_CHOICE="Выбор"
      LBL_INSTALL_TITLE="Установка NFQWS / NFQWS2"
      LBL_IPK_TITLE="Установка / обновление .ipk (обход DPI)"
      LBL_IPK_MENU="Установка / обновление .ipk (обход DPI)"
      LBL_IPSET_WARN1="⚠ ОСТОРОЖНО"
      LBL_IPSET_WARN2="Вы собираетесь изменить ipset.list."
      LBL_IPSET_WARN3="Большой список CIDR от Flowseal (33K+) может нагрузить роутер"
      LBL_IPSET_WARN4="и поломать работу отдельных сервисов / сайтов."
      LBL_IPSET_OPT1="Загрузить IPSet от FlowSeal (33K+ CIDR)"
      LBL_IPSET_OPT2="Загрузить стандартный IPSet от nfqws-keenetic"
      ;;
    *)
      UI_LANG="en"
      UI_UTF8=0
      RUN_MARK=" *"
      UPD_MARK=" ⭡"
      LBL_UPD_LEGEND="⭡ — newer version available"
      LBL_INSTALLED="Installed components:"
      LBL_NONE="(none)"
      LBL_COMPONENTS="COMPONENTS"
      LBL_STRATEGIES="STRATEGIES / LISTS"
      LBL_UTILS="UTILITIES"
      LBL_REMOVE="SERVICE"
      LBL_S1="Compress bin/sbin (UPX)"
      LBL_S2="Dropbear fix"
      LBL_S3="Fix OPKG"
      LBL_U="Upgrade all packages"
      LBL_1="Install NFQWS / NFQWS2"
      LBL_3="Select strategy"
      LBL_4="Update IPSet list"
      LBL_5="Download rkn.list (125k+ domains)"
      LBL_6="Bypass DoT/DoH blocking"
      LBL_7="Switch active fake:blob"
      LBL_8="Update hosts file"
      LBL_9="Manage DoT/DoH DNS"
      LBL_DISCORD="Discord: route all packets into nfqws2"
      LBL_88="Remove packages"
      LBL_99="Update this script"
      LBL_00="Exit"
      LBL_PROMPT="Select an option [Enter = exit]: "
      LBL_BACK="Press Enter to return to the menu..."
      LBL_MODEL="Model:"
      LBL_LANG="Language: EN"
      LBL_INVALID="Invalid menu option"
      LBL_BACK_ITEM="Back"
      LBL_CANCEL="Cancel"
      LBL_YOUR_CHOICE="Your choice"
      LBL_CHOICE="Choice"
      LBL_INSTALL_TITLE="Install NFQWS / NFQWS2"
      LBL_IPK_TITLE="Install / update .ipk (bypass DPI)"
      LBL_IPK_MENU="Install / update .ipk (bypass DPI)"
      LBL_IPSET_WARN1="⚠ CAUTION"
      LBL_IPSET_WARN2="You are about to change ipset.list."
      LBL_IPSET_WARN3="A large Flowseal CIDR list (33K+) may load the router"
      LBL_IPSET_WARN4="and break some services / websites."
      LBL_IPSET_OPT1="Download IPSet from FlowSeal (33K+ CIDR)"
      LBL_IPSET_OPT2="Download standard IPSet from nfqws-keenetic"
      ;;
  esac
}

ui_apply_lang "$(ui_detect_default_lang)"

# --- Проверка новых версий: значения по умолчанию --------------------------
# Метки и подпись задаёт ui_apply_lang; здесь — только то, что нужно, если
# отрисовка случится до выбора языка.
: "${UPD_MARK:= ⭡}"
: "${LBL_UPD_LEGEND:=$UPD_MARK - a newer version is available}"
UPD_TTL="${NFQWS_MENU_UPDATE_TTL:-600}"   # 10 мин
UPD_REDRAW=0
UPD_JOB=""
MENU_PID=""

menu_change_language() {
  if [ "$UI_LANG" = "ru" ]; then
    ui_apply_lang "en"
  else
    ui_apply_lang "ru"
  fi
  mkdir -p /opt/etc/nfqws-menu 2>/dev/null || true
  echo "$UI_LANG" > "$UI_LANG_FILE" 2>/dev/null || true
}

info()  { printf '%s\n' "${GREEN}[+]${NC} $*"; }
warn()  { printf '%s\n' "${YELLOW}[!]${NC} $*"; }
error() { printf '%s\n' "${RED}[x]${NC} $*"; }
ask()   { printf '%s' "${CYAN}[?]${NC} $*"; }

# ---------------------------------------------------------------------------
# Общие хелперы
# ---------------------------------------------------------------------------

# Обычный read (без stty и без /dev/tty — иначе ломается Backspace у SSH-клиентов).
# Использование: read_menu varname
read_menu() {
  read -r "$1"
}

# Сбросить буфер stdin, чтобы «Enter» от установщика не проглатывал следующий read.
drain_stdin() {
  local _ds
  while read -r -t 0 _ds 2>/dev/null; do
    read -r _ds 2>/dev/null || break
  done
}

# confirm_yes: Y/n — да по умолчанию. confirm_no: y/N — нет по умолчанию.
confirm_yes() {
  ask "${1:-Continue?} [Y/n]: "
  # Ответ обнуляем перед чтением: если read не получит строки (конец ввода),
  # прежнее значение не должно означать «да» — иначе долгий подбор запускается
  # сам, а на экране при этом «[Y/n]: n».
  ans=''
  read_menu ans || return 1
  case "$ans" in n|N|н|Н) return 1 ;; esac
  return 0
}

confirm_no() {
  ask "${1:-Continue?} [y/N]: "
  read_menu ans
  case "$ans" in y|Y|д|Д) return 0 ;; esac
  return 1
}

# Интерфейсы из FALLBACK_IFACES, которые есть в системе и не в состоянии down.
# WireGuard/Amnezia часто дают operstate=unknown — их тоже берём.
list_up_fallback_ifaces() {
  local iface oper
  for iface in $FALLBACK_IFACES; do
    [ -d "/sys/class/net/$iface" ] || continue
    oper=$(cat "/sys/class/net/$iface/operstate" 2>/dev/null || echo down)
    case "$oper" in
      down) continue ;;
    esac
    echo "$iface"
  done
}

# Локальный кэш загрузок (offline / при блокировке GitHub)
CACHE_DIR="/opt/etc/nfqws-menu"

cache_strategy_path() {
  # $1=ver(1|2) $2=имя.conf или default
  local ver="$1" name="$2"
  echo "${CACHE_DIR}/strategies/nfqws${ver}/${name}"
}

save_strategy_cache() {
  # $1=ver $2=name $3=src_file
  local ver="$1" name="$2" src="$3" dest
  [ -f "$src" ] && [ -s "$src" ] || return 1
  dest=$(cache_strategy_path "$ver" "$name")
  mkdir -p "$(dirname "$dest")" 2>/dev/null || true
  cp "$src" "$dest" 2>/dev/null || return 1
  return 0
}

list_strategies_from_cache() {
  local ver="$1" d
  d="${CACHE_DIR}/strategies/nfqws${ver}"
  [ -d "$d" ] || return 1
  # только *.conf, не default (его показываем отдельно)
  ls -1 "$d"/*.conf 2>/dev/null | while read -r f; do
    [ -f "$f" ] && [ -s "$f" ] || continue
    basename "$f"
  done
}

# Альтернативные URL для raw.githubusercontent.com / api.github.com (зеркала CDN).
# Печатает по одному URL на строку; исходный — первым.
github_alt_urls() {
  # Порядок: оригинал → CDN → ghproxy (мёртвый proxy не первым)
  local url="$1" rest owner repo ref path_rest

  case "$url" in
    https://raw.githubusercontent.com/*)
      rest="${url#https://raw.githubusercontent.com/}"
      owner="${rest%%/*}"; rest="${rest#*/}"
      repo="${rest%%/*}"; rest="${rest#*/}"
      ref="${rest%%/*}"; path_rest="${rest#*/}"
      # cache-bust query (?t=…) не входит в путь для CDN
      case "$path_rest" in *\?*) path_rest="${path_rest%%\?*}" ;; esac
      if [ -n "$owner" ] && [ -n "$repo" ] && [ -n "$ref" ] && [ -n "$path_rest" ]; then
        case "$ref" in
          refs/heads/*) ref="${ref#refs/heads/}" ;;
          refs/tags/*)  ref="${ref#refs/tags/}" ;;
        esac
        printf '%s\n' "https://raw.githubusercontent.com/${owner}/${repo}/${ref}/${path_rest}"
        printf '%s\n' "https://fastly.jsdelivr.net/gh/${owner}/${repo}@${ref}/${path_rest}"
        printf '%s\n' "https://cdn.jsdelivr.net/gh/${owner}/${repo}@${ref}/${path_rest}"
        printf '%s\n' "https://ghproxy.net/https://raw.githubusercontent.com/${owner}/${repo}/${ref}/${path_rest}"
        return 0
      fi
      ;;
    https://api.github.com/*)
      printf '%s\n' "$url"
      printf '%s\n' "https://ghproxy.net/${url}"
      return 0
      ;;
    https://github.com/*/releases/download/*)
      printf '%s\n' "$url"
      printf '%s\n' "https://ghproxy.net/${url}"
      return 0
      ;;
    https://*.github.io/*|http://*.github.io/*)
      printf '%s\n' "$url"
      printf '%s\n' "https://ghproxy.net/${url}"
      return 0
      ;;
  esac
  printf '%s\n' "$url"
}

# Проверка HTTPS-клиента: curl должен реально запускаться (не только path).
# Битый curl (libnghttp2 / symbol lookup) → предупреждение и fallback на wget.
http_client_probe() {
  local err
  if [ -n "$HTTP_CLIENT" ]; then
    [ "$HTTP_CLIENT" != "none" ]
    return $?
  fi

  if command -v curl >/dev/null 2>&1; then
    if curl --version >/dev/null 2>&1; then
      HTTP_CLIENT=curl
      return 0
    fi
    if [ "$HTTP_CLIENT_WARNED" -eq 0 ]; then
      HTTP_CLIENT_WARNED=1
      err=$(curl --version 2>&1 | head -1)
      warn "curl установлен, но не работает${err:+: $err}"
      warn "Частая причина: libnghttp2 / рассинхрон curl и libcurl."
      warn "Исправление: opkg update && opkg install --force-reinstall curl libcurl libnghttp2 ca-certificates"
    fi
  fi

  if command -v wget >/dev/null 2>&1; then
    # GNU wget-ssl: --version; BusyBox: может не поддержать — всё равно пробуем
    HTTP_CLIENT=wget
    return 0
  fi
  if [ -x /opt/libexec/wget-ssl ]; then
    HTTP_CLIENT=wget
    return 0
  fi

  HTTP_CLIENT=none
  if [ "$HTTP_CLIENT_WARNED" -eq 0 ]; then
    HTTP_CLIENT_WARNED=1
    error "Нет рабочего HTTPS-клиента (curl/wget-ssl)."
    warn "Установите: opkg install curl libcurl wget-ssl ca-certificates libnghttp2"
  fi
  return 1
}

# Одна попытка HTTP GET в stdout
_http_get_stdout() {
  local url="$1" iface="${2:-}"
  http_client_probe || return 1
  case "$HTTP_CLIENT" in
    curl)
      if [ -n "$iface" ]; then
        curl -fsSL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" \
          --interface "$iface" "$url" 2>/dev/null
      else
        curl -fsSL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" \
          "$url" 2>/dev/null
      fi
      ;;
    wget)
      [ -n "$iface" ] && return 1
      wget -qO- -T "$WGET_TIMEOUT" "$url" 2>/dev/null
      ;;
    *) return 1 ;;
  esac
}

# Одна попытка HTTP GET в файл
_http_get_file() {
  local url="$1" dest="$2" iface="${3:-}"
  rm -f "$dest"
  http_client_probe || return 1
  case "$HTTP_CLIENT" in
    curl)
      if [ -n "$iface" ]; then
        curl -fsSL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" \
          --interface "$iface" \
          -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' \
          "$url" -o "$dest" 2>/dev/null
      else
        curl -fsSL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" \
          -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' \
          "$url" -o "$dest" 2>/dev/null
      fi
      ;;
    wget)
      [ -n "$iface" ] && return 1
      wget -qO "$dest" -T "$WGET_TIMEOUT" --no-cache "$url" 2>/dev/null || \
        wget -qO "$dest" -T "$WGET_TIMEOUT" "$url" 2>/dev/null
      ;;
    *) return 1 ;;
  esac
  [ -f "$dest" ] && [ -s "$dest" ]
}

# Скачивание с прогрессом (для больших файлов: rkn.list и т.п.)
# curl: progress-bar; wget: обычный индикатор (без -q).
_http_get_file_progress() {
  local url="$1" dest="$2" iface="${3:-}"
  rm -f "$dest"
  http_client_probe || return 1
  case "$HTTP_CLIENT" in
    curl)
      if [ -n "$iface" ]; then
        curl -fL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" \
          --interface "$iface" --progress-bar -o "$dest" "$url"
      else
        curl -fL --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time "$CURL_MAX_TIME" \
          --progress-bar -o "$dest" "$url"
      fi
      ;;
    wget)
      [ -n "$iface" ] && return 1
      wget -O "$dest" -T "$WGET_TIMEOUT" --no-cache "$url" || \
        wget -O "$dest" -T "$WGET_TIMEOUT" "$url"
      ;;
    *) return 1 ;;
  esac
  [ -f "$dest" ] && [ -s "$dest" ]
}

# Как download_file, но с отображением хода (stderr).
# ---------------------------------------------------------------------------
# Единое скачивание: зеркала → (опц.) туннели → проверки
# download_file URL DEST [progress] [sh] [min=N] [timeout=N] [connect=N]
#   progress  — progress-bar (большие файлы)
#   sh        — shebang + sh -n (install.sh / меню)
#   min=N     — минимум байт (для sh по умолчанию 8000)
#   timeout=N — CURL_MAX_TIME / WGET на эту загрузку
# ---------------------------------------------------------------------------
download_file() {
  local url="$1" dest="$2"
  shift 2
  local progress=0 validate_sh=0 min_bytes=0 timeout="" connect=""
  local alt iface sz syn_err ok=0 _c _m _w

  while [ $# -gt 0 ]; do
    case "$1" in
      progress) progress=1 ;;
      sh|script) validate_sh=1 ;;
      min=*) min_bytes="${1#min=}" ;;
      timeout=*) timeout="${1#timeout=}" ;;
      connect=*) connect="${1#connect=}" ;;
    esac
    shift
  done

  case "$min_bytes" in ''|*[!0-9]*) min_bytes=0 ;; esac
  if [ "$validate_sh" -eq 1 ] && [ "$min_bytes" -eq 0 ]; then
    min_bytes=8000
  fi

  mkdir -p "$(dirname "$dest")" 2>/dev/null || true
  rm -f "$dest"

  _c="$CURL_CONNECT_TIMEOUT"
  _m="$CURL_MAX_TIME"
  _w="$WGET_TIMEOUT"
  if [ -n "$connect" ]; then
    CURL_CONNECT_TIMEOUT="$connect"
  else
    CURL_CONNECT_TIMEOUT=5
  fi
  if [ -n "$timeout" ]; then
    CURL_MAX_TIME="$timeout"
    WGET_TIMEOUT="$timeout"
  elif [ "$progress" -eq 1 ]; then
    CURL_MAX_TIME="$CURL_MAX_TIME_LARGE"
    WGET_TIMEOUT="$CURL_MAX_TIME_LARGE"
  else
    CURL_MAX_TIME=25
    WGET_TIMEOUT=20
  fi

  for alt in $(github_alt_urls "$url"); do
    rm -f "$dest"
    # Только fallback-зеркала (основной URL уже в «Источник:»)
    [ "$validate_sh" -eq 1 ] && [ "$alt" != "$url" ] && info "Пробуем зеркало: $alt" >&2
    if [ "$progress" -eq 1 ]; then
      _http_get_file_progress "$alt" "$dest" || continue
    else
      _http_get_file "$alt" "$dest" || continue
    fi

    sz=$(wc -c < "$dest" 2>/dev/null | tr -d ' \t')
    case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
    if [ "$min_bytes" -gt 0 ] && [ "$sz" -lt "$min_bytes" ]; then
      warn "Обрывок (${sz} Б < ${min_bytes}) — другой источник..." >&2
      rm -f "$dest"
      continue
    fi
    if [ "$validate_sh" -eq 1 ]; then
      if ! head -1 "$dest" | grep -qE '^#!/(usr/)?bin/(sh|bash)'; then
        warn "Нет shebang — пропуск источника" >&2
        rm -f "$dest"
        continue
      fi
      syn_err=$(sh -n "$dest" 2>&1) || {
        warn "Скрипт битый (syntax) — пропуск источника" >&2
        [ -n "$syn_err" ] && printf '%s\n' "$syn_err" >&2
        rm -f "$dest"
        continue
      }
    fi

    ok=1
    [ "$alt" != "$url" ] && info "Скачано через зеркало" >&2
    break
  done

  # --interface только у рабочего curl (битый curl сюда не попадёт)
  http_client_probe 2>/dev/null || true
  if [ "$ok" -ne 1 ] && [ "$HTTP_CLIENT" = "curl" ]; then
    for iface in $(list_up_fallback_ifaces); do
      warn "Основной канал недоступен, пробуем через $iface ..." >&2
      for alt in $(github_alt_urls "$url"); do
        rm -f "$dest"
        if [ "$progress" -eq 1 ]; then
          _http_get_file_progress "$alt" "$dest" "$iface" || continue
        else
          _http_get_file "$alt" "$dest" "$iface" || continue
        fi
        sz=$(wc -c < "$dest" 2>/dev/null | tr -d ' \t')
        case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
        if [ "$min_bytes" -gt 0 ] && [ "$sz" -lt "$min_bytes" ]; then
          rm -f "$dest"
          continue
        fi
        if [ "$validate_sh" -eq 1 ]; then
          head -1 "$dest" | grep -qE '^#!/(usr/)?bin/(sh|bash)' || { rm -f "$dest"; continue; }
          sh -n "$dest" 2>/dev/null || { rm -f "$dest"; continue; }
        fi
        ok=1
        info "Скачано через $iface" >&2
        break 2
      done
    done
  fi

  CURL_CONNECT_TIMEOUT="$_c"
  CURL_MAX_TIME="$_m"
  WGET_TIMEOUT="$_w"

  if [ "$ok" -ne 1 ] || [ ! -s "$dest" ]; then
    rm -f "$dest"
    return 1
  fi
  return 0
}

# Совместимость: тонкие обёртки (1–2 вызова в меню)
download_file_progress() {
  download_file "$1" "$2" progress
}

download_sh_validated() {
  download_file "$1" "$2" sh "min=${3:-8000}" connect=5 timeout=25
}


# Скачать URL в stdout: прямой → зеркала GitHub → туннели (--interface).
fetch_url() {
  local url="$1" alt iface body
  # 1) оригинал + CDN-зеркала
  for alt in $(github_alt_urls "$url"); do
    if body=$(_http_get_stdout "$alt"); then
      if [ -n "$body" ]; then
        [ "$alt" != "$url" ] && info "Скачано через зеркало" >&2
        printf '%s' "$body"
        return 0
      fi
    fi
  done
  # 2) туннели
  if command -v curl >/dev/null 2>&1; then
    for iface in $(list_up_fallback_ifaces); do
      warn "Основной канал недоступен, пробуем через $iface ..." >&2
      for alt in $(github_alt_urls "$url"); do
        if body=$(_http_get_stdout "$alt" "$iface"); then
          if [ -n "$body" ]; then
            info "Скачано через $iface" >&2
            printf '%s' "$body"
            return 0
          fi
        fi
      done
    done
  fi
  return 1
}

# ---------------------------------------------------------------------------
# SHA256 для blobs (strategies/blobs/SHA256SUMS)
# ---------------------------------------------------------------------------
BLOBS_SHA256SUMS_URL="${RAW_BASE}/strategies/blobs/SHA256SUMS"
BLOBS_SHA256SUMS_CACHE="/tmp/nfqws-blobs-SHA256SUMS"

# 0 = есть sha256sum или openssl
have_sha256() {
  command -v sha256sum >/dev/null 2>&1 || command -v openssl >/dev/null 2>&1
}

# SHA256 файла → stdout (только хеш). При ошибке return 1.
file_sha256() {
  local f="$1"
  [ -f "$f" ] || return 1
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$f" 2>/dev/null | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$f" 2>/dev/null | awk '{print $NF}'
  else
    return 1
  fi
}

# Скачать/обновить кэш SHA256SUMS (TTL ~1ч). Не фатально при ошибке сети.
ensure_blobs_sha256sums() {
  local ttl=3600 now age tmp
  now=$(date +%s 2>/dev/null || echo 0)
  if [ -f "$BLOBS_SHA256SUMS_CACHE" ] && [ -s "$BLOBS_SHA256SUMS_CACHE" ]; then
    # mtime кэша
    if age=$(stat -c %Y "$BLOBS_SHA256SUMS_CACHE" 2>/dev/null); then
      if [ $((now - age)) -lt "$ttl" ]; then
        return 0
      fi
    elif age=$(date -r "$BLOBS_SHA256SUMS_CACHE" +%s 2>/dev/null); then
      if [ $((now - age)) -lt "$ttl" ]; then
        return 0
      fi
    else
      # нет stat — считаем кэш свежим, пока файл есть
      return 0
    fi
  fi
  tmp="${BLOBS_SHA256SUMS_CACHE}.tmp.$$"
  if download_file "$BLOBS_SHA256SUMS_URL" "$tmp" && [ -s "$tmp" ] && mv -f "$tmp" "$BLOBS_SHA256SUMS_CACHE"; then
    return 0
  fi
  rm -f "$tmp"
  # старый кэш лучше, чем ничего
  [ -s "$BLOBS_SHA256SUMS_CACHE" ] && return 0
  return 1
}

# Ожидаемый SHA256 для basename из кэша SUMS (пусто если нет)
blob_expected_sha256() {
  local name="$1"
  [ -s "$BLOBS_SHA256SUMS_CACHE" ] || return 0
  # формат: <hash>  <filename>  (два пробела) или hash + пробелы + name
  awk -v n="$name" '
    $2 == n { print $1; exit }
    NF >= 2 {
      # путь мог быть strategies/blobs/name
      bn = $2
      sub(/.*\//, "", bn)
      if (bn == n) { print $1; exit }
    }
  ' "$BLOBS_SHA256SUMS_CACHE" 2>/dev/null
}

# ---------------------------------------------------------------------------
# Удалённые .sh: скачать (validated) + выполнить на полном tty
# ---------------------------------------------------------------------------
# $1=url  [$2=min_bytes, по умолчанию 8000; для коротких installers — 2000]

# Убить зависшие sh /tmp/nfqws-remote-*.sh (обрыв SSH / Ctrl+C / дубли)
_kill_stale_remote_sh() {
  _self="$$"
  if command -v pkill >/dev/null 2>&1; then
    pkill -9 -f '/tmp/nfqws-remote-[0-9][0-9]*\.sh' 2>/dev/null || true
  fi
  # BusyBox ps: PID в 1-м поле; grep [n] — без себя в списке grep
  ps 2>/dev/null | grep -E '[n]fqws-remote-[0-9]+\.sh' | while read -r _line; do
    _pid=$(printf '%s\n' "$_line" | awk '{print $1}')
    case "$_pid" in ''|*[!0-9]*) continue ;; esac
    [ "$_pid" = "$_self" ] && continue
    kill -9 "$_pid" 2>/dev/null || true
  done
  sleep 1 2>/dev/null || true
  rm -f /tmp/nfqws-remote-*.sh 2>/dev/null || true
}

_run_remote_sh_restore_traps() {
  if [ -n "${MENU_PID:-}" ]; then
    trap 'upd_cleanup' EXIT
  else
    trap - EXIT
  fi
  trap - INT TERM
}

run_remote_sh() {
  local url="$1" min_bytes="${2:-8000}" tmp rc=0 _rpid="" ver h sz
  _kill_stale_remote_sh
  tmp="/tmp/nfqws-remote-$$.sh"
  # anti-cache: raw.githubusercontent.com иногда отдаёт старый main
  case "$url" in
    *raw.githubusercontent.com/*)
      url="${url%%\?*}?t=$(date +%s)"
      ;;
  esac
  # при INT/TERM — убить дочерний remote, иначе остаются зомби sh
  trap 'if [ -n "${_rpid:-}" ]; then kill -9 "$_rpid" 2>/dev/null; fi; rm -f /tmp/nfqws-remote-$$.sh 2>/dev/null; _run_remote_sh_restore_traps' EXIT INT TERM

  if ! download_sh_validated "$url" "$tmp" "$min_bytes"; then
    error "Не удалось скачать целый скрипт: $url"
    rm -f "$tmp"
    _run_remote_sh_restore_traps
    return 1
  fi

  # какая версия реально скачалась (не кэш в голове)
  ver=$(sed -n 's/^INSTALLER_VERSION="\([^"]*\)".*/\1/p' "$tmp" 2>/dev/null | head -1)
  [ -z "$ver" ] && ver=$(sed -n 's/^SCRIPT_VERSION="\([^"]*\)".*/\1/p' "$tmp" 2>/dev/null | head -1)
  h=$(sha256sum "$tmp" 2>/dev/null | awk '{print $1}' | cut -c1-12)
  [ -z "$h" ] && h=$(md5sum "$tmp" 2>/dev/null | awk '{print $1}' | cut -c1-12)
  sz=$(wc -c < "$tmp" 2>/dev/null | tr -d ' \r\n')
  if [ -n "$ver" ]; then
    info "Скачан скрипт: v${ver}  hash:${h:-?}  ${sz:-?} байт"
  else
    info "Скачан скрипт: hash:${h:-?}  ${sz:-?} байт (без метки версии)"
  fi

  # opkg.lock от предыдущих update → удалённые скрипты не видят arch
  opkg_kill_others 2>/dev/null || true
  export PATH="/opt/bin:/opt/sbin:/opt/usr/bin:/bin:/sbin:/usr/bin:/usr/sbin:$PATH"

  # Полный tty — иначе интерактив (awg-menu и т.п.) не поднимается
  # фон + wait: можно гарантированно kill по PID при обрыве
  if [ -c /dev/tty ]; then
    sh "$tmp" < /dev/tty > /dev/tty 2>&1 &
    _rpid=$!
  else
    sh "$tmp" &
    _rpid=$!
  fi
  wait "$_rpid" 2>/dev/null || rc=$?
  _rpid=""
  rm -f "$tmp"
  _run_remote_sh_restore_traps
  drain_stdin
  return "$rc"
}

# Единый формат пункта меню → удалённый установщик:
#   [+] Открываем: 11. awg-manager
#   [+] Источник: https://...
# $1=номер  $2=название  $3=url  [$4=min_bytes]
run_menu_remote_sh() {
  local num="$1" name="$2" url="$3" min_bytes="${4:-8000}"
  echo
  info "Открываем: ${num}. ${name}"
  info "Источник: $url"
  run_remote_sh "$url" "$min_bytes"
}

# Убить чужие процессы opkg и снять lock (без ожидания).
# Снять чужой opkg + stale lock (иначе: Could not lock /opt/tmp/opkg.lock).
opkg_kill_others() {
  local lock="/opt/tmp/opkg.lock" pids="" p
  pids=$(pgrep -x opkg 2>/dev/null || true)
  for p in $(pgrep -f '[ /]opkg( |$)' 2>/dev/null || true); do
    case " $pids " in *" $p "*) ;; *) pids="$pids $p" ;; esac
  done
  # фоновые wget/curl от зависшего probe (часто после ^C)
  for p in $(pgrep -f 'wget.*(Packages\.gz|entware|github\.io|sw\.ext\.io)' 2>/dev/null || true); do
    case " $pids " in *" $p "*) ;; *) pids="$pids $p" ;; esac
  done
  pids=$(printf '%s\n' $pids | tr -s ' \n' ' ' | sed 's/^ //;s/ $//')
  if [ -n "$pids" ]; then
    warn "Останавливаем сторонний opkg: $pids"
    # shellcheck disable=SC2086
    kill -9 $pids 2>/dev/null || true
    sleep 1
    # shellcheck disable=SC2086
    kill -9 $pids 2>/dev/null || true
  fi
  rm -f "$lock" /opt/tmp/opkg.lock /var/lock/opkg.lock /opt/var/lock/opkg.lock 2>/dev/null || true
  [ -e "$lock" ] && rm -rf "$lock" 2>/dev/null || true
  # на всякий случай после ^C
  rm -f /opt/tmp/opkg.lock /tmp/opkg.lock 2>/dev/null || true
}

# Записать opkg-репозиторий и обновить индекс
ensure_opkg_repo() {
  local name="$1" url="$2"
  mkdir -p /opt/etc/opkg
  echo "src/gz $name $url" > "/opt/etc/opkg/${name}.conf"
  opkg_kill_others
  opkg update
}

# Перезапуск init-скрипта, если есть
service_restart() {
  local init="$1"
  [ -x "$init" ] && "$init" restart 2>/dev/null || true
}

# Бэкап файла с меткой времени
backup_file() {
  local f="$1" dest
  [ -f "$f" ] || return 0
  dest="${f}.bak.$(date +%Y%m%d%H%M%S)"
  cp -a "$f" "$dest" && info "Бэкап: $dest"
}

# ---------------------------------------------------------------------------
# Архитектура / модель (кэш)
# ---------------------------------------------------------------------------
ARCH=""
ARCH_RAW=""
ARCH_SOURCE=""   # opkg | conf | uname | ""
ROUTER_MODEL=""
ROUTER_TITLE=""  # title из RCI, напр. 5.1.5
RCI_CHECKED=0
RCI_HAS_NF_KMOD=""  # 1=есть opkg-kmod-netfilter в components, 0=нет, ""=RCI недоступен

# Нормализация сырого идентификатора → ARCH (mipsel|mips|aarch64|x86_64|x86).
# Пустой результат = не распознано. mipsel* / mipselsf* проверяются ДО mips*.
_arch_normalize() {
  case "$1" in
    aarch64*|arm64*)                    echo "aarch64" ;;
    # 32-bit ARM: в репозиториях nfqws обычно нет отдельной ветки
    armv7*|armv6*|arm*)                 echo "" ;;
    mipsel*|mipselsf*|mips64el*)        echo "mipsel" ;;
    mips*|mipssf*)                      echo "mips" ;;
    x86_64*|amd64*|x64*)                echo "x86_64" ;;
    i[3-6]86*|x86*|i686*)               echo "x86" ;;
    *)                                  echo "" ;;
  esac
}

# Лучшая строка «arch NAME PRIORITY» из stdin (opkg print-architecture или opkg.conf).
_arch_pick_best() {
  awk '
    $1 == "arch" && $2 != "" && $2 != "all" {
      p = $3 + 0
      n = $2
      bonus = 0
      if (n ~ /^mipsel/ || n ~ /^mipselsf/ || n ~ /^mips64el/) bonus = 2
      else if (n ~ /^aarch64/ || n ~ /^arm64/) bonus = 2
      score = p * 10 + bonus
      if (score > best) { best = score; name = n }
    }
    END { if (name != "") print name }
  '
}

_arch_from_opkg() {
  opkg print-architecture 2>/dev/null | _arch_pick_best
}

# /opt/etc/opkg.conf — arch … или URL src/gz (mipselsf-k3.4, aarch64-k3.10, …)
_arch_from_opkg_conf() {
  local conf="${1:-/opt/etc/opkg.conf}" line name from_url=""
  [ -f "$conf" ] || return 0

  name=$(grep -E '^[[:space:]]*arch[[:space:]]+' "$conf" 2>/dev/null | _arch_pick_best)
  if [ -n "$name" ]; then
    printf '%s\n' "$name"
    return 0
  fi

  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      src/gz*|src\ *)
        case "$line" in
          *mipselsf*|*mips64el*) from_url="mipselsf"; break ;;
          *mipssf*)              from_url="mipssf"; break ;;
          *aarch64*|*arm64*)     from_url="aarch64"; break ;;
          */x64*|*x86_64*)       from_url="x86_64"; break ;;
          */x86*|*i386*)         from_url="x86"; break ;;
        esac
        ;;
    esac
  done < "$conf"
  [ -n "$from_url" ] && printf '%s\n' "$from_url"
}

# RCI show/version: модель + opkg-kmod-netfilter (один раз за сессию).
# HTTP :79 на 5.1.9 часто 403 без токена; fallback — SCGI /var/run/ndm.scgi.socket
# (как awg-manager, AUTH_ALLOWED=1)
_rci_scgi_get() {
  # $1 = path (/rci/show/version) → JSON на stdout
  local path="${1:-/rci/show/version}" sock="/var/run/ndm.scgi.socket" resp
  [ -S "$sock" ] || return 1

  resp=$(
    RCI_PATH="$path" awk '
      function add(k, v) { h = h k "\0" v "\0" }
      BEGIN {
        p = ENVIRON["RCI_PATH"]
        if (p == "") p = "/rci/show/version"
        h = ""
        add("CONTENT_LENGTH", "0")
        add("SCGI", "1")
        add("REQUEST_METHOD", "GET")
        add("REQUEST_URI", p)
        add("NORMALIZED_URI", p)
        add("QUERY_STRING", "")
        add("CONTENT_TYPE", "")
        add("SERVER_PROTOCOL", "HTTP/1.1")
        add("REMOTE_ADDR", "127.0.0.1")
        add("SERVER_ADDR", "127.0.0.1")
        add("SERVER_PORT", "79")
        add("HTTP_HOST", "127.0.0.1")
        add("REMOTE_IDENT", "nfqws-menu")
        add("SCGI_AGENT", "http/rci")
        add("AUTH_ALLOWED", "1")
        printf "%d:%s,", length(h), h
      }
    ' 2>/dev/null | {
      if command -v socat >/dev/null 2>&1; then
        socat -t3 STDIO "UNIX-CONNECT:$sock" 2>/dev/null
      elif command -v nc >/dev/null 2>&1; then
        nc -w 3 -U "$sock" 2>/dev/null
      else
        cat >/dev/null
        exit 1
      fi
    }
  ) || return 1

  [ -n "$resp" ] || return 1
  case "$resp" in
    *\"model\"*|*\"title\"*|*\"components\"*|*\"release\"*) ;;
    *) return 1 ;;
  esac
  printf '%s' "$resp" | sed -n '/{/,$p'
  return 0
}

_rci_fetch() {
  local json code=""
  [ "$RCI_CHECKED" = "1" ] && return 0
  RCI_CHECKED=1
  RCI_HAS_NF_KMOD=""

  # 1) HTTP 127.0.0.1:79
  if command -v curl >/dev/null 2>&1; then
    json=$(curl -s -w '\n%{http_code}' --connect-timeout 2 --max-time 3 \
      "http://127.0.0.1:79/rci/show/version" 2>/dev/null) || json=""
    code=$(printf '%s\n' "$json" | tail -n 1)
    json=$(printf '%s\n' "$json" | sed '$d')
  else
    json=$(wget -qO- -T 3 "http://127.0.0.1:79/rci/show/version" 2>/dev/null) || json=""
    code=""
  fi

  case "$code" in
    200|"") ;;
    *) json="" ;;
  esac
  case "$json" in
    *\"model\"*|*\"title\"*|*\"components\"*|*\"release\"*) ;;
    *)
      # 2) SCGI ndm (5.1.9 без токена)
      json=$(_rci_scgi_get "/rci/show/version" 2>/dev/null) || json=""
      ;;
  esac

  case "$json" in
    *\"model\"*|*\"title\"*|*\"components\"*|*\"release\"*) ;;
    *) return 0 ;;
  esac

  ROUTER_MODEL=$(printf '%s' "$json" | sed -n 's/.*"model"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
  ROUTER_TITLE=$(printf '%s' "$json" | sed -n 's/.*"title"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
  if printf '%s' "$json" | grep -q 'opkg-kmod-netfilter'; then
    RCI_HAS_NF_KMOD=1
  else
    RCI_HAS_NF_KMOD=0
  fi
}


# Строка под заголовком: Модель: WR3000P (KN-3811) 5.1.5 aarch64
# ARCH зелёный из opkg, жёлтый из opkg.conf / uname.
print_arch_line() {
  local arch_col
  case "$ARCH_SOURCE" in
    opkg) arch_col="$GREEN" ;;
    conf|uname) arch_col="$YELLOW" ;;
    *) arch_col="$DIM" ;;
  esac

  printf '%s' "${LBL_MODEL:-Model:}"
  if [ -n "$ROUTER_MODEL" ]; then
    printf ' %s' "$ROUTER_MODEL"
  else
    printf ' %s—%s' "$DIM" "$NC"
  fi
  [ -n "$ROUTER_TITLE" ] && printf ' %s' "$ROUTER_TITLE"
  if [ -n "$ARCH" ]; then
    printf ' %s%s%s' "$arch_col" "$ARCH" "$NC"
  fi
  printf '\n'

  if [ "$RCI_HAS_NF_KMOD" = "0" ]; then
    printf '%s\n' "${RED}${BOLD}[!] Через web-интерфейс Keenetic/Netcraze установить пакет «Модули ядра подсистемы Netfilter» (OPKG → Kernel modules for Netfilter).${NC}"
  fi
}

detect_arch() {
  local um cand

  # Уже определено — только перерисовать строку (RCI кэшируется)
  if [ -n "$ARCH" ] || [ -n "$ARCH_SOURCE" ]; then
    _rci_fetch
    print_arch_line
    return 0
  fi

  # 1) opkg print-architecture
  ARCH_RAW=$(_arch_from_opkg)
  ARCH=$(_arch_normalize "$ARCH_RAW")
  [ -n "$ARCH" ] && ARCH_SOURCE="opkg"

  # 2) /opt/etc/opkg.conf
  if [ -z "$ARCH" ]; then
    ARCH_RAW=$(_arch_from_opkg_conf /opt/etc/opkg.conf)
    ARCH=$(_arch_normalize "$ARCH_RAW")
    [ -n "$ARCH" ] && ARCH_SOURCE="conf"
  fi

  # 3) uname -m (mips* не берём — на Keenetic врёт)
  if [ -z "$ARCH" ]; then
    um=$(uname -m 2>/dev/null || true)
    case "$um" in
      mips|mipsel|mips64|mips64el|"") ;;
      *)
        cand=$(_arch_normalize "$um")
        if [ -n "$cand" ]; then
          ARCH="$cand"
          ARCH_RAW="$um"
          ARCH_SOURCE="uname"
        fi
        ;;
    esac
  fi

  [ -z "$ARCH_SOURCE" ] && ARCH_SOURCE="none"

  _rci_fetch
  print_arch_line

  if [ -z "$ARCH" ]; then
    warn "ARCH не определена — установка NFQWS/usque по архитектуре может быть недоступна."
  fi
  return 0
}

need_arch() {
  [ -z "$ARCH" ] && detect_arch
  if [ -z "$ARCH" ]; then
    error "Нужна архитектура: opkg print-architecture или /opt/etc/opkg.conf (uname/RCI на mipsel врут)."
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
# Кэш opkg / процессов
# ---------------------------------------------------------------------------
OPKG_INSTALLED_CACHE=""
PROC_CACHE=""
PORT90_CACHE=""

# Список установленных из /opt/lib/opkg/status (без вызова opkg, без lock).
# Только Status «… installed» (не «not-installed» — старые residual-записи).
# Формат строк: «name - version».
refresh_opkg_cache() {
  local status="/opt/lib/opkg/status"
  [ -r "$status" ] || status="/usr/lib/opkg/status"
  if [ ! -r "$status" ]; then
    OPKG_INSTALLED_CACHE=""
    return 0
  fi
  OPKG_INSTALLED_CACHE=$(awk '
    function flush() {
      # « installed» есть у installed; у not-installed пробела перед installed нет
      if (ok && pkg != "" && ver != "") print pkg " - " ver
      pkg = ""; ver = ""; ok = 0
    }
    /^Package:[[:space:]]*/ {
      flush()
      pkg = $0
      sub(/^Package:[[:space:]]*/, "", pkg)
      next
    }
    /^Version:[[:space:]]*/ {
      ver = $0
      sub(/^Version:[[:space:]]*/, "", ver)
      next
    }
    /^Status:[[:space:]]*/ {
      ok = ($0 ~ / installed/)
      next
    }
    /^$/ { flush() }
    END { flush() }
  ' "$status" 2>/dev/null) || OPKG_INSTALLED_CACHE=""
}

refresh_proc_cache() {
  PROC_CACHE=$(ps w 2>/dev/null || ps 2>/dev/null || true)
}

# Без fork: shell-цикл по кэшу
is_installed() {
  local line pref
  [ -n "$OPKG_INSTALLED_CACHE" ] || refresh_opkg_cache
  pref="$1 - "
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "$pref"*) return 0 ;;
    esac
  done <<EOF
$OPKG_INSTALLED_CACHE
EOF
  return 1
}

# Без grep/sed/head — один shell-цикл по кэшу
pkg_version() {
  local line pref
  [ -n "$OPKG_INSTALLED_CACHE" ] || refresh_opkg_cache
  pref="$1 - "
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "$pref"*) printf '%s\n' "${line#"$pref"}"; return 0 ;;
    esac
  done <<EOF
$OPKG_INSTALLED_CACHE
EOF
  return 1
}

port_is_open() {
  local port="$1" ok=1
  if [ "$port" = "90" ] && [ -n "$PORT90_CACHE" ]; then
    [ "$PORT90_CACHE" = "1" ]
    return $?
  fi
  if command -v netstat >/dev/null 2>&1; then
    netstat -lnt 2>/dev/null | grep -qE "[.:]${port}[[:space:]]" && ok=0
  elif command -v ss >/dev/null 2>&1; then
    ss -lnt 2>/dev/null | grep -qE "[.:]${port}[[:space:]]" && ok=0
  elif [ -r /proc/net/tcp ]; then
    grep -q ":$(printf '%04X' "$port") " /proc/net/tcp 2>/dev/null && ok=0
  fi
  if [ "$port" = "90" ]; then
    if [ "$ok" -eq 0 ]; then PORT90_CACHE=1; else PORT90_CACHE=0; fi
  fi
  return "$ok"
}

# Один awk: OPKG + PROC + UPD → готовые строки статуса (минимум fork на MIPS)
# Метки ⭡: ключи UPD_CACHE = nfqws-keenetic|nfqws2-keenetic|nfqws-keenetic-web|
#   tg-ws-proxy-rs|dpi-detector|awg-manager (см. upd_check_bg).
show_installed() {
  local out web_up=0 ui_up=0 has_sb=0 ascn_up=0 extras="" v

  PORT90_CACHE=""
  refresh_opkg_cache
  refresh_proc_cache

  echo
  printf '%s\n' "${BOLD}${LBL_INSTALLED}${NC}"

  # порты web/ui и sing-box — по одному разу
  port_is_open 90 && web_up=1
  port_is_open 8090 && ui_up=1
  # Antiscan не держит процесс: признак работы — /tmp/ascn.run (S99ascn)
  [ -f /tmp/ascn.run ] && ascn_up=1
  # sing-box (до .40) или awgm-box (с .41 / hoaxisr/awgm-box)
  { [ -x /opt/etc/awg-manager/singbox/awgm-box ] || [ -f /opt/etc/awg-manager/singbox/awgm-box ] ||     [ -x /opt/etc/awg-manager/singbox/sing-box ] || [ -f /opt/etc/awg-manager/singbox/sing-box ]; } && has_sb=1

  # --- внешние tools (не из opkg status) → extras tool|name|ver|proc ---
  if [ -x "${TG_WS_PROXY_RS_BIN:-/opt/bin/tg-ws-proxy-rs}" ]; then
    v=$(tg_ws_proxy_rs_version 2>/dev/null) || v="ok"
    extras="${extras}tool|tg-ws-proxy-rs|${v:-ok}|tg-ws-proxy-rs
"
  fi
  if is_tg_ws_proxy_go_installed 2>/dev/null; then
    v=$(tg_ws_proxy_go_version 2>/dev/null) || v="ok"
    extras="${extras}tool|tg-ws-proxy|${v:-ok}|tg-ws-proxy
"
  fi
  if [ -x /opt/bin/dpi-detector ]; then
    v=$(dpi_detector_version 2>/dev/null) || v="ok"
    extras="${extras}tool|dpi-detector|${v:-ok}|
"
  fi
  if [ -f /opt/keenkit.sh ]; then
    v=$(sed -n 's/^SCRIPT_VERSION=["'\'']\([^"'\'']*\)["'\''].*/\1/p' /opt/keenkit.sh 2>/dev/null | head -1)
    extras="${extras}tool|KeenKit|${v:-ok}|
"
  fi
  # telemt / telemt-panel: .version → (telemt) бинарь --version → (panel) pkg_version из кэша
  if [ -x /opt/usr/bin/telemt ] || [ -x /opt/etc/init.d/S99telemt ] || [ -d /opt/etc/telemt ]; then
    v=""
    [ -f /opt/etc/telemt/.version ] && v=$(head -n1 /opt/etc/telemt/.version 2>/dev/null | tr -d ' \r\n')
    case "$v" in v*|V*) v=${v#v}; v=${v#V} ;; esac
    if [ -z "$v" ] && [ -x /opt/usr/bin/telemt ]; then
      v=$(/opt/usr/bin/telemt --version 2>/dev/null | head -n1 | sed -n 's/.*\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')
    fi
    extras="${extras}tool|telemt|${v:-ok}|telemt
"
  fi
  if [ -x /opt/sbin/telemt-panel ] || [ -x /opt/etc/init.d/S99telemt-panel ] || [ -d /opt/etc/telemt-panel ]; then
    v=""
    [ -f /opt/etc/telemt-panel/.version ] && v=$(head -n1 /opt/etc/telemt-panel/.version 2>/dev/null | tr -d ' \r\n')
    case "$v" in v*|V*) v=${v#v}; v=${v#V} ;; esac
    [ -z "$v" ] && v=$(pkg_version telemt-panel 2>/dev/null || true)
    case "$v" in *-* ) v=${v%%-*} ;; esac
    extras="${extras}tool|telemt-panel|${v:-ok}|telemt-panel
"
  fi
  # xkeen-ui: бинарь --version → pkg_version из кэша
  if [ -x /opt/sbin/xkeen-ui ] || [ -x /opt/bin/xkeen-ui ] || [ -x /opt/etc/init.d/S99xkeen-ui ]; then
    v=""
    if [ -x /opt/sbin/xkeen-ui ]; then
      v=$(/opt/sbin/xkeen-ui --version 2>/dev/null | head -n1 | sed -n 's/.*[vV]\([0-9][0-9]*\.[0-9][0-9.]*\).*/\1/p')
    elif [ -x /opt/bin/xkeen-ui ]; then
      v=$(/opt/bin/xkeen-ui --version 2>/dev/null | head -n1 | sed -n 's/.*[vV]\([0-9][0-9]*\.[0-9][0-9.]*\).*/\1/p')
    fi
    [ -z "$v" ] && v=$(pkg_version xkeen-ui 2>/dev/null || true)
    extras="${extras}tool|xkeen-ui|${v:-ok}|xkeen-ui
"
  fi
  [ -d /opt/etc/awg-manager ] && extras="${extras}awgdir
"

  # S* init → init|name (имена без Sxx)
  if [ -d /opt/etc/init.d ]; then
    local f base
    for f in /opt/etc/init.d/S[0-9][0-9]*; do
      [ -f "$f" ] && [ -x "$f" ] || continue
      base=${f##*/}
      base=$(printf '%s' "$base" | sed 's/^S[0-9][0-9]//')
      [ -n "$base" ] || continue
      extras="${extras}init|${base}
"
    done
  fi

  out=$(
    WEB_UP="$web_up" UI_UP="$ui_up" HAS_SB="$has_sb" ASCN_UP="$ascn_up" \
    G="$GREEN" N="$NC" R="${RUN_MARK}" U="${UPD_MARK}" D="$DIM" \
    awk -v none="$LBL_NONE" '
    function ver_gt(a, b,   i, na, nb, xa, xb, ca, cb) {
      sub(/^[vV]/, "", a); sub(/^[vV]/, "", b)
      if (a == "" || b == "" || a == b) return 0
      if (b == "ok" || b == "?") return 1
      na = split(a, A, /[^0-9A-Za-z]+/)
      nb = split(b, B, /[^0-9A-Za-z]+/)
      for (i = 1; i <= na || i <= nb; i++) {
        xa = (i <= na) ? A[i] : "0"
        xb = (i <= nb) ? B[i] : "0"
        if (xa ~ /^[0-9]+$/ && xb ~ /^[0-9]+$/) {
          ca = xa + 0; cb = xb + 0
          if (ca > cb) return 1
          if (ca < cb) return 0
        } else {
          if (xa > xb) return 1
          if (xa < xb) return 0
        }
      }
      return 0
    }
    function row(name, ver, mark) {
      printf "  %s%-22s%s %s%s\n", G, name, N, ver, mark
      shown++
    }
    function mark_run(on) { return on ? R : "" }
    function mark_upd(pkg, localv,   rem) {
      rem = remote[pkg]
      if (rem == "" || localv == "" || rem == localv) return ""
      if (ver_gt(rem, localv)) return U G rem N
      return ""
    }
    function proc_has(s) {
      if (s == "") return 0
      return (s in procs)
    }
    # pkg из opkg: proc-маркер; спец: web/ui/none
    function emit_opkg(pkg, proc, special,   up) {
      if (!(pkg in opkg)) return
      if (special == "web") up = (WEB_UP || proc_has("lighttpd"))
      else if (special == "ui") up = (UI_UP || proc_has("lighttpd"))
      else if (special == "ascn") up = ASCN_UP
      else if (proc != "") up = proc_has(proc)
      else up = 0
      row(pkg, opkg[pkg], mark_run(up) mark_upd(pkg, opkg[pkg]))
    }

    BEGIN {
      section = "opkg"; shown = 0
      G = ENVIRON["G"]; N = ENVIRON["N"]; R = ENVIRON["R"]
      U = ENVIRON["U"]; D = ENVIRON["D"]
      WEB_UP = ENVIRON["WEB_UP"] + 0
      UI_UP  = ENVIRON["UI_UP"] + 0
      ASCN_UP = ENVIRON["ASCN_UP"] + 0
      HAS_SB = ENVIRON["HAS_SB"] + 0
    }
    /^---PROC---$/  { section = "proc";  next }
    /^---UPD---$/   { section = "upd";   next }
    /^---EXTRA---$/ { section = "extra"; next }
    section == "opkg" {
      if ($0 ~ /^[^ ]+ - /) {
        pkg = $1; ver = $0; sub(/^[^ ]+ - /, "", ver); opkg[pkg] = ver
      }
      next
    }
    section == "proc" {
      if (NF >= 5) {
        c5 = $5; sub(/^.*\//, "", c5); procs[c5] = 1
        if (NF >= 6) { c6 = $6; sub(/^.*\//, "", c6); procs[c6] = 1 }
      }
      next
    }
    section == "upd" {
      if ($1 != "" && $1 != "checked") {
        rem = $0; sub(/^[^ ]+ /, "", rem); remote[$1] = rem
      }
      next
    }
    section == "extra" {
      if ($0 == "awgdir") { awgdir = 1; next }
      if ($0 ~ /^tool\|/) {
        split($0, t, "|")
        tools[t[2]] = t[3]
        next
      }
      if ($0 ~ /^init\|/) {
        svc = substr($0, 6)
        if (svc != "") inits[svc] = 1
        next
      }
      next
    }
    END {
      # порядок фиксирован (for-in в awk недетерминирован)
      emit_opkg("nfqws-keenetic",     "nfqws",  "")
      emit_opkg("nfqws2-keenetic",    "nfqws2", "")
      emit_opkg("nfqws-keenetic-web", "",       "web")
      emit_opkg("nfqws2-ui",          "",       "ui")
      emit_opkg("usque-keenetic",     "usque",  "")
      emit_opkg("firc",               "firc",   "")
      emit_opkg("antiscan",           "",       "ascn")
      emit_opkg("keenloom",           "keenloom", "")

      if ("tg-ws-proxy-rs" in tools) {
        row("tg-ws-proxy-rs", tools["tg-ws-proxy-rs"],
            mark_run(proc_has("tg-ws-proxy-rs")) mark_upd("tg-ws-proxy-rs", tools["tg-ws-proxy-rs"]))
      }
      if ("tg-ws-proxy" in tools) {
        row("tg-ws-proxy", tools["tg-ws-proxy"],
            mark_run(proc_has("tg-ws-proxy")))
      }
      emit_opkg("magitrickle", "magitrickle", "")
      if ("dpi-detector" in tools) {
        row("dpi-detector", tools["dpi-detector"], mark_upd("dpi-detector", tools["dpi-detector"]))
      }

      if (("awg-manager" in opkg) || awgdir) {
        aver = ("awg-manager" in opkg) ? opkg["awg-manager"] : "ok"
        if (HAS_SB) aver = aver " [+SB]"
        up = proc_has("awg-manager") || proc_has("amneziawg") || (HAS_SB && (proc_has("sing-box") || proc_has("awgm-box")))
        row("awg-manager", aver,
            mark_run(up) mark_upd("awg-manager", ("awg-manager" in opkg) ? opkg["awg-manager"] : ""))
      }
      if ("KeenKit" in tools) row("KeenKit", tools["KeenKit"], "")
      if ("telemt" in tools)
        row("telemt", tools["telemt"], mark_run(proc_has("telemt")))
      if ("telemt-panel" in tools)
        row("telemt-panel", tools["telemt-panel"], mark_run(proc_has("telemt-panel")))
      if ("xkeen-ui" in tools)
        row("xkeen-ui", tools["xkeen-ui"], mark_run(proc_has("xkeen-ui")))

      # прочие init.d (cron, dropbear, opera-proxy, …)
      skip["nfqws"]=1; skip["nfqws2"]=1; skip["lighttpd"]=1; skip["usque"]=1
      skip["tg-ws-proxy"]=1; skip["tg-ws-proxy-rs"]=1; skip["magitrickle"]=1
      skip["telemt"]=1; skip["telemt-panel"]=1; skip["firc"]=1; skip["ascn"]=1
      skip["keenloom"]=1; skip["xkeen-ui"]=1
      # init S*nfqws-ui = пакет nfqws2-ui (уже в emit_opkg) — не дублировать без версии
      skip["nfqws2-ui"]=1; skip["nfqws-ui"]=1
      if (("awg-manager" in opkg) || awgdir) skip["awg-manager"]=1
      n_init = 0
      for (svc in inits) {
        if (svc in skip) continue
        init_list[++n_init] = svc
      }
      for (i = 1; i <= n_init; i++) {
        for (j = i + 1; j <= n_init; j++) {
          if (init_list[i] > init_list[j]) {
            tmp_s = init_list[i]; init_list[i] = init_list[j]; init_list[j] = tmp_s
          }
        }
      }
      for (i = 1; i <= n_init; i++) {
        svc = init_list[i]
        sver = (svc in opkg) ? opkg[svc] : ""
        if (sver == "" && svc == "crond") {
          sver = ("cron" in opkg) ? opkg["cron"] : (("busybox" in opkg) ? opkg["busybox"] : "")
        }
        if (sver == "" && (svc == "nfqws-ui" || svc == "nfqws2-ui")) {
          sver = ("nfqws2-ui" in opkg) ? opkg["nfqws2-ui"] : (("nfqws-ui" in opkg) ? opkg["nfqws-ui"] : "")
        }
        if (svc == "xkeen") {
          sup = proc_has("xkeen") || proc_has("xray") || proc_has("mihomo")
        } else {
          sup = proc_has(svc)
        }
        row(svc, sver, mark_run(sup))
      }
      if (shown == 0) printf "  %s%s%s\n", D, none, N
    }
    ' <<EOF
$OPKG_INSTALLED_CACHE
---PROC---
$PROC_CACHE
---UPD---
$( [ -f "${UPD_CACHE:-}" ] && cat "$UPD_CACHE" 2>/dev/null )
---EXTRA---
$extras
EOF
  )
  printf '%s\n' "$out"
  echo
}


# ---------------------------------------------------------------------------
# Выбор версии NFQWS (1 / 2 / both) — общий для strategy и ipset
# ---------------------------------------------------------------------------
# $1 = allow_both (1|0). Результат в переменную NFQWS_VER.
need_nfqws_installed() {
  local has1=0 has2=0
  is_installed "nfqws-keenetic"  && has1=1
  is_installed "nfqws2-keenetic" && has2=1
  if [ "$has1" -eq 0 ] && [ "$has2" -eq 0 ]; then
    warn "Ни одна версия NFQWS не установлена."
    if confirm_yes "Перейти к установке?"; then
      menu_install_nfqws
    fi
    return 1
  fi
  HAS_NFQWS1=$has1
  HAS_NFQWS2=$has2
  return 0
}

pick_nfqws_ver() {
  # $1 = allow_both (1|0). Ставит NFQWS_VER = 1|2|both
  local allow_both="${1:-0}"
  if [ "$HAS_NFQWS1" -eq 1 ] && [ "$HAS_NFQWS2" -eq 1 ]; then
    echo
    echo "Установлены обе версии."
    echo "  1) nfqws-keenetic  (v1)"
    echo "  2) nfqws2-keenetic (v2)"
    [ "$allow_both" = "1" ] && echo "  a) Обе"
    ask "${LBL_YOUR_CHOICE} [0]: "
    read -r c
    case "$c" in
      1) NFQWS_VER=1 ;;
      2) NFQWS_VER=2 ;;
      a|A|а|А)
        [ "$allow_both" = "1" ] || return 1
        NFQWS_VER=both
        ;;
      *) return 1 ;;
    esac
  elif [ "$HAS_NFQWS1" -eq 1 ]; then
    NFQWS_VER=1
  else
    NFQWS_VER=2
  fi
  return 0
}

nfqws_conf_path() {
  case "$1" in
    1) echo "/opt/etc/nfqws/nfqws.conf" ;;
    2) echo "/opt/etc/nfqws2/nfqws2.conf" ;;
  esac
}

nfqws_init_path() {
  case "$1" in
    1) echo "/opt/etc/init.d/S51nfqws" ;;
    2) echo "/opt/etc/init.d/S51nfqws2" ;;
  esac
}

nfqws_lists_dir() {
  case "$1" in
    1) echo "/opt/etc/nfqws" ;;
    2) echo "/opt/etc/nfqws2/lists" ;;
  esac
}

# ---------------------------------------------------------------------------
# 1–2. Установка пакетов
# ---------------------------------------------------------------------------
install_deps() {
  info "Установка зависимостей..."
  opkg_kill_others
  opkg update
  opkg_kill_others
  opkg install ca-certificates wget-ssl 2>/dev/null || true
  opkg remove wget-nossl 2>/dev/null || true
}

ask_web_install() {
  echo
  if confirm_no "Установить веб-интерфейс nfqws-keenetic-web?"; then
    install_web
  fi
}

install_nfqws1() {
  need_arch || return 1
  info "Установка nfqws-keenetic (версия 1)..."
  if is_installed "nfqws2-keenetic"; then
    warn "Обнаружен nfqws2-keenetic. Пакеты конфликтуют — nfqws-keenetic нельзя ставить вместе с nfqws2."
    if confirm_no "Удалить nfqws2-keenetic (и веб-интерфейс) перед установкой nfqws-keenetic?"; then
      stop_nfqws2_hard
      if is_installed "nfqws-keenetic-web"; then remove_nfqws_web || true; fi
      opkg remove nfqws2-keenetic 2>/dev/null || true
      stop_nfqws2_hard
      stop_lighttpd_hard
      refresh_opkg_cache
    else
      warn "Установка nfqws-keenetic отменена (nfqws2-keenetic остаётся)."
      return 1
    fi
  fi
  install_deps
  ensure_opkg_repo "nfqws-keenetic" "$(_opkg_nfqws_pick_base nfqws "$ARCH")"
  if opkg install nfqws-keenetic; then
    refresh_opkg_cache
    if is_installed "nfqws-keenetic"; then
      info "nfqws-keenetic установлен."
      ask_web_install
    else
      error "opkg не сообщил об ошибке, но пакет nfqws-keenetic не установлен."
      return 1
    fi
  else
    error "Не удалось установить nfqws-keenetic (конфликт или ошибка opkg)."
    return 1
  fi
}

install_nfqws2() {
  need_arch || return 1
  info "Установка nfqws2-keenetic (версия 2)..."
  if is_installed "nfqws-keenetic"; then
    warn "Обнаружен nfqws-keenetic. Пакеты конфликтуют — nfqws2 нельзя ставить вместе с nfqws-keenetic."
    if confirm_no "Удалить nfqws-keenetic (и веб-интерфейс) перед установкой nfqws2?"; then
      stop_nfqws1_hard
      if is_installed "nfqws-keenetic-web"; then remove_nfqws_web || true; fi
      opkg remove nfqws-keenetic 2>/dev/null || true
      stop_nfqws1_hard
      stop_lighttpd_hard
      refresh_opkg_cache
    else
      warn "Установка nfqws2-keenetic отменена (nfqws-keenetic остаётся)."
      return 1
    fi
  fi
  install_deps
  ensure_opkg_repo "nfqws2-keenetic" "$(_opkg_nfqws_pick_base nfqws2 "$ARCH")"
  if opkg install nfqws2-keenetic; then
    refresh_opkg_cache
    if is_installed "nfqws2-keenetic"; then
      info "nfqws2-keenetic установлен."
      ask_web_install
    else
      error "opkg не сообщил об ошибке, но пакет nfqws2-keenetic не установлен."
      return 1
    fi
  else
    error "Не удалось установить nfqws2-keenetic (конфликт или ошибка opkg)."
    return 1
  fi
}

# Суффикс архитектуры в имени .ipk
ipk_arch_suffix() {
  case "${ARCH:-}" in
    mipsel)  echo "mipsel-3.4" ;;
    mips)    echo "mips-3.4" ;;
    aarch64) echo "aarch64-3.10" ;;
    x86_64)  echo "x86_64" ;;
    x86)     echo "x86" ;;
    *)       echo "${ARCH:-unknown}" ;;
  esac
}

ipk_github_repo() {
  case "$1" in
    nfqws-keenetic)     echo "nfqws/nfqws-keenetic" ;;
    nfqws2-keenetic)    echo "nfqws/nfqws2-keenetic" ;;
    nfqws-keenetic-web) echo "nfqws/nfqws-keenetic-web" ;;
    *) return 1 ;;
  esac
}

# Версия из raw VERSION (fetch_url → зеркала jsDelivr/ghproxy)
fetch_pkg_version_file() {
  # Только быстрые зеркала, короткие таймауты (без долгого GitHub)
  local repo="$1" ver url _c _m _w
  _c="$CURL_CONNECT_TIMEOUT"; _m="$CURL_MAX_TIME"; _w="$WGET_TIMEOUT"
  CURL_CONNECT_TIMEOUT=4
  CURL_MAX_TIME=10
  WGET_TIMEOUT=10
  ver=""
  for url in \
    "https://ghproxy.net/https://raw.githubusercontent.com/${repo}/master/VERSION" \
    "https://cdn.jsdelivr.net/gh/${repo}@master/VERSION" \
    "https://fastly.jsdelivr.net/gh/${repo}@master/VERSION"
  do
    ver=$(_http_get_stdout "$url" 2>/dev/null | tr -d ' \t\r\n' | head -1)
    [ -n "$ver" ] && break
    ver=""
  done
  CURL_CONNECT_TIMEOUT="$_c"
  CURL_MAX_TIME="$_m"
  WGET_TIMEOUT="$_w"
  [ -n "$ver" ] || return 1
  printf '%s\n' "$ver"
}

ipk_filename() {
  local pkg="$1" ver="$2" suf
  case "$pkg" in
    nfqws-keenetic-web)
      echo "${pkg}_${ver}_all_entware.ipk"
      ;;
    *)
      suf=$(ipk_arch_suffix)
      echo "${pkg}_${ver}_${suf}.ipk"
      ;;
  esac
}

# Метаданные .ipk: Packages (github.io) → fallback VERSION + имя файла
# stdout: VERSION<TAB>FILENAME
fetch_ipk_meta() {
  # Только VERSION (быстро). Packages не трогаем.
  local base="$1" pkg="$2" ver fn repo
  repo=$(ipk_github_repo "$pkg") || return 1
  ver=$(fetch_pkg_version_file "$repo") || return 1
  fn=$(ipk_filename "$pkg" "$ver")
  printf '%s\t%s\n' "$ver" "$fn"
  return 0
}

# Скачать .ipk: github.io → GitHub Releases
# Путь основного конфига пакета (пусто если не nfqws*)
ipk_conf_path() {
  case "$1" in
    nfqws-keenetic)  echo "/opt/etc/nfqws/nfqws.conf" ;;
    nfqws2-keenetic) echo "/opt/etc/nfqws2/nfqws2.conf" ;;
    *) echo "" ;;
  esac
}

# Каталог etc пакета в data.tar.gz
ipk_etc_dir() {
  case "$1" in
    nfqws-keenetic)  echo "/opt/etc/nfqws" ;;
    nfqws2-keenetic) echo "/opt/etc/nfqws2" ;;
    *) echo "" ;;
  esac
}

# Если opkg не положил conffiles — достаём их из data.tar.gz .ipk
# (типично после «Not deleting modified conffile» + rm -rf: статус opkg
#  считает файлы «пользовательскими» и при install не восстанавливает)
extract_ipk_etc() {
  local ipk="$1" pkg="$2" tmp etc
  etc=$(ipk_etc_dir "$pkg")
  [ -n "$etc" ] && [ -f "$ipk" ] || return 1

  tmp="/tmp/ipk-ex-$$"
  rm -rf "$tmp"
  mkdir -p "$tmp" || return 1

  if ! tar -xzf "$ipk" -C "$tmp" 2>/dev/null; then
    rm -rf "$tmp"
    return 1
  fi
  if [ ! -f "$tmp/data.tar.gz" ]; then
    rm -rf "$tmp"
    return 1
  fi

  # пути в архиве: ./opt/etc/nfqws2/...
  if tar -xzf "$tmp/data.tar.gz" -C / ".$etc" 2>/dev/null; then
    :
  elif tar -xzf "$tmp/data.tar.gz" -C / "${etc#/}" 2>/dev/null; then
    :
  else
    # вытащить весь opt/etc/...
    tar -xzf "$tmp/data.tar.gz" -C / --wildcards '*/etc/nfqws2/*' 2>/dev/null || \
    tar -xzf "$tmp/data.tar.gz" -C / --wildcards '*/etc/nfqws/*' 2>/dev/null || true
  fi

  rm -rf "$tmp"
  [ -d "$etc" ] || return 1
  return 0
}

# Установка локального .ipk
#
#  не установлен     → opkg install
#  стоит другая ver  → opkg install (upgrade 1.3.0→1.3.1)
#  стоит та же ver   → force-reinstall
_opkg_install_ipk() {
  # Установка локального .ipk. Даунгрейд — только с --force-downgrade.
  local dest="$1" pkg="$2" new_ver="$3"
  local cur lowest rc out

  refresh_opkg_cache
  cur=$(pkg_version "$pkg" 2>/dev/null || true)
  # запасной путь, если кэш status пуст/битый
  if [ -z "$cur" ]; then
    cur=$(opkg list-installed "$pkg" 2>/dev/null | sed -n "s/^${pkg} - //p" | head -1)
  fi

  case "$pkg" in
    nfqws2-keenetic) stop_nfqws2_hard 2>/dev/null || true ;;
    nfqws-keenetic)  stop_nfqws1_hard 2>/dev/null || true ;;
  esac

  if [ -z "$cur" ]; then
    info "Чистая установка $pkg $new_ver"
    opkg install "$dest"
    return $?
  fi

  if [ -n "$new_ver" ] && [ "$cur" = "$new_ver" ]; then
    info "Та же версия ($cur) — force-reinstall"
    PKG_UPGRADE=1 opkg install --force-reinstall "$dest"
    return $?
  fi

  # сравнение версий: sort -V если есть, иначе строковое
  lowest=""
  if [ -n "$cur" ] && [ -n "$new_ver" ]; then
    if lowest=$(printf '%s\n%s\n' "$cur" "$new_ver" | sort -V 2>/dev/null | head -1); then
      :
    else
      lowest="$new_ver"
    fi
  fi

  if [ -n "$lowest" ] && [ "$lowest" = "$new_ver" ] && [ "$cur" != "$new_ver" ]; then
    info "Понижение $pkg: $cur → $new_ver (--force-downgrade)"
    opkg install --force-downgrade "$dest"
    rc=$?
  else
    info "Обновление $pkg: $cur → $new_ver"
    out=$(opkg install "$dest" 2>&1)
    rc=$?
    printf '%s\n' "$out"
    # opkg отказался даунгрейдить без флага
    if printf '%s' "$out" | grep -qi 'Not downgrading\|Cannot install'; then
      warn "opkg отказал в смене версии — повтор с --force-downgrade"
      opkg install --force-downgrade "$dest"
      rc=$?
    fi
  fi
  return $rc
}

install_ipk_from_repo() {
  # $1=label $2=pkg $3=base $4=version (опционально)
  local label="$1" pkg="$2" base="$3" ver_hint="${4:-}"
  local meta ver fn url dest repo ok=0 _c _m _w conf

  [ -z "$ARCH" ] && detect_arch
  conf=$(ipk_conf_path "$pkg")
  refresh_opkg_cache

  if [ -n "$ver_hint" ] && [ "$ver_hint" != "?" ]; then
    ver="$ver_hint"
    fn=$(ipk_filename "$pkg" "$ver")
    info "Пакет $pkg $ver"
  else
    info "Получение сведений о пакете $pkg ..."
    meta=$(fetch_ipk_meta "$base" "$pkg") || {
      error "Не удалось определить версию $pkg"
      return 1
    }
    ver=$(printf '%s\n' "$meta" | head -1 | cut -f1 | tr -d '\r')
    fn=$(printf '%s\n' "$meta" | head -1 | cut -f2 | tr -d '\r')
  fi
  [ -n "$ver" ] && [ -n "$fn" ] || {
    error "Пустые метаданные для $pkg"
    return 1
  }

  dest="/tmp/${fn}"
  rm -f "$dest"
  info "Скачивание $fn ..."

  repo=$(ipk_github_repo "$pkg") || repo=""
  _c="$CURL_CONNECT_TIMEOUT"; _m="$CURL_MAX_TIME"; _w="$WGET_TIMEOUT"
  CURL_CONNECT_TIMEOUT=8
  CURL_MAX_TIME=90
  WGET_TIMEOUT=90

  # Приоритет: github.com → ghproxy → github.io; затем all_entware.ipk (если arch-имя)
  fn_all="${pkg}_${ver}_all_entware.ipk"
  for try_fn in "$fn" "$fn_all"; do
    [ "$try_fn" = "$fn_all" ] && [ "$try_fn" = "$fn" ] && continue
    for url in \
      ${repo:+"https://github.com/${repo}/releases/download/v${ver}/${try_fn}"} \
      ${repo:+"https://ghproxy.net/https://github.com/${repo}/releases/download/v${ver}/${try_fn}"} \
      "${base}/${try_fn}" \
      "https://ghproxy.net/${base}/${try_fn}"
    do
      [ -n "$url" ] || continue
      printf '%s\n' "${DIM}  ← $url${NC}" >&2
      if _http_get_file_progress "$url" "$dest" && [ -s "$dest" ]; then
        info "Скачано ($(( $(wc -c < "$dest" | tr -d ' ') / 1024 )) КБ) — $try_fn"
        ok=1
        break 2
      fi
      rm -f "$dest"
    done
  done

  CURL_CONNECT_TIMEOUT="$_c"
  CURL_MAX_TIME="$_m"
  WGET_TIMEOUT="$_w"

  if [ "$ok" -ne 1 ] || [ ! -s "$dest" ]; then
    error "Не удалось скачать $fn"
    rm -f "$dest"
    return 1
  fi

  if ! _opkg_install_ipk "$dest" "$pkg" "$ver"; then
    error "Не удалось установить $fn"
    rm -f "$dest"
    return 1
  fi

  refresh_opkg_cache

  # opkg иногда не кладёт conffiles — докладываем из .ipk
  if [ -n "$conf" ] && [ ! -f "$conf" ]; then
    warn "opkg не создал $conf — распаковка из .ipk..."
    if extract_ipk_etc "$dest" "$pkg" && [ -f "$conf" ]; then
      info "Конфиги восстановлены из .ipk"
    else
      error "После установки нет $conf"
      rm -f "$dest"
      return 1
    fi
  fi

  if [ -n "$conf" ]; then
    info "$label $ver OK. Конфиг: $conf"
  else
    info "$label $ver установлен."
  fi

  rm -f "$dest"
  return 0
}


# Список последних N релизов (без префикса v), newer first.
# Источник: GitHub Releases API (+ ghproxy). При сбое — только latest.
fetch_ipk_versions() {
  local pkg="$1" max="${2:-5}" repo url json tag count=0
  local tmp="/tmp/ipk-vers-$$.txt" raw="/tmp/ipk-vers-raw-$$.txt"
  repo=$(ipk_github_repo "$pkg") || return 1

  for url in \
    "https://api.github.com/repos/${repo}/releases?per_page=15" \
    "https://ghproxy.net/https://api.github.com/repos/${repo}/releases?per_page=15"
  do
    json=$(_http_get_stdout "$url" 2>/dev/null) || continue
    [ -n "$json" ] || continue
    printf '%s\n' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' > "$raw" 2>/dev/null || true
    : > "$tmp"
    count=0
    while IFS= read -r tag || [ -n "$tag" ]; do
      tag=$(printf '%s' "$tag" | sed 's/^v//;s/[[:space:]]//g')
      [ -n "$tag" ] || continue
      case "$tag" in
        *[!0-9.]*|'') continue ;;
      esac
      echo "$tag" >> "$tmp"
      count=$((count + 1))
    done < "$raw"
    rm -f "$raw"
    if [ "$count" -gt 0 ]; then
      # newer first: sort -rV (BusyBox ok) → head
      if sort -rV "$tmp" 2>/dev/null | head -n "$max"; then
        :
      else
        head -n "$max" "$tmp"
      fi
      rm -f "$tmp"
      return 0
    fi
  done
  rm -f "$tmp" "$raw"
  return 1
}

menu_pick_ipk_version() {
  local pkg="$1" latest="${2:-}" vers v choice sel n=0 manual_idx
  local tmp="/tmp/ipk-pick-$$.txt"
  IPK_PICKED_VER=""

  info "Загрузка списка релизов $pkg ..."
  vers=$(fetch_ipk_versions "$pkg" 5 2>/dev/null) || vers=""

  if [ -z "$vers" ]; then
    if [ -n "$latest" ] && [ "$latest" != "?" ]; then
      vers="$latest"
      warn "Список релизов недоступен — только крайняя: $latest"
    else
      # запасной список для nfqws2 (типичный откат 1.6.x → 1.5.x)
      case "$pkg" in
        nfqws2-keenetic)
          vers="1.6.1
1.5.4
1.5.3
1.5.2
1.5.1"
          warn "API недоступен — встроенный список nfqws2"
          ;;
        nfqws-keenetic)
          vers="2.11.4
2.11.3
2.11.2
2.11.1
2.10.9"
          warn "API недоступен — встроенный список nfqws"
          ;;
        nfqws-keenetic-web)
          vers="3.1.4
3.1.3
3.1.2
3.1.1
3.0.24"
          warn "API недоступен — встроенный список web"
          ;;
        *)
          error "Не удалось получить список версий $pkg"
          return 1
          ;;
      esac
    fi
  fi

  # latest первым, без дублей
  : > "$tmp"
  if [ -n "$latest" ] && [ "$latest" != "?" ]; then
    echo "$latest" >> "$tmp"
  fi
  printf '%s\n' "$vers" | while read -r v; do
    [ -n "$v" ] || continue
    if [ -n "$latest" ] && [ "$v" = "$latest" ]; then
      continue
    fi
    echo "$v"
  done >> "$tmp"

  # уникальные, newer first, max 5
  vers=$(awk 'NF && !seen[$0]++' "$tmp" | sort -rV 2>/dev/null | head -n 5)
  [ -n "$vers" ] || vers=$(awk 'NF && !seen[$0]++ {print; if (++n >= 5) exit}' "$tmp")
  rm -f "$tmp"
  [ -n "$vers" ] || {
    error "Пустой список версий $pkg"
    return 1
  }

  echo
  printf '%s\n' "${BOLD}── $pkg: выбор версии ──${NC}"
  n=0
  for v in $vers; do
    [ -n "$v" ] || continue
    n=$((n + 1))
    if [ "$n" -eq 1 ]; then
      printf "  %s%2d)%s  %s%s%s  (latest)\n" "$GREEN" "$n" "$NC" "$CYAN" "$v" "$NC"
    else
      printf "  %s%2d)%s  %s\n" "$GREEN" "$n" "$NC" "$v"
    fi
    eval "IPK_VER_$n=\"\$v\""
  done
  manual_idx=$((n + 1))
  printf "  %s%2d)%s  Ввести версию вручную\n" "$GREEN" "$manual_idx" "$NC"
  printf "  %s0)%s  ${LBL_CANCEL}\n" "$DIM" "$NC"
  ask "${LBL_YOUR_CHOICE} [1]: "
  read_menu choice
  [ -z "$choice" ] && choice=1

  if [ "$choice" = "0" ]; then
    info "${LBL_CANCEL}."
    return 1
  fi
  if [ "$choice" = "$manual_idx" ]; then
    ask "Версия (например 1.5.4): "
    read_menu sel
    sel=$(printf '%s' "$sel" | sed 's/^v//;s/[[:space:]]//g')
    [ -n "$sel" ] || { warn "Пустая версия"; return 1; }
    IPK_PICKED_VER="$sel"
    return 0
  fi
  if [ "$choice" -ge 1 ] 2>/dev/null && [ "$choice" -le "$n" ] 2>/dev/null; then
    eval "sel=\$IPK_VER_$choice"
    [ -n "$sel" ] || { warn "${LBL_INVALID}"; return 1; }
    IPK_PICKED_VER="$sel"
    return 0
  fi
  warn "${LBL_INVALID}"
  return 1
}


menu_install_ipk_direct() {
  local base choice ver cur1 cur2 curweb

  need_arch || return 1

  # Без сети: только локальный список. Probe github.io — после выбора пакета+версии.
  cur1=""; cur2=""; curweb=""
  is_installed "nfqws-keenetic" && cur1=$(pkg_version "nfqws-keenetic" 2>/dev/null)
  is_installed "nfqws2-keenetic" && cur2=$(pkg_version "nfqws2-keenetic" 2>/dev/null)
  is_installed "nfqws-keenetic-web" && curweb=$(pkg_version "nfqws-keenetic-web" 2>/dev/null)

  echo
  printf '%s\n' "${BOLD}── ${LBL_IPK_TITLE} ──${NC}"
  printf '%s\n' "${DIM}  arch: $ARCH · источник и релизы — после выбора${NC}"
  if [ -n "$cur1" ]; then
    printf "  %s1)%s  nfqws-keenetic       %s(уст. %s)%s\n" "$GREEN" "$NC" "$CYAN" "$cur1" "$NC"
  else
    printf "  %s1)%s  nfqws-keenetic\n" "$GREEN" "$NC"
  fi
  if [ -n "$cur2" ]; then
    printf "  %s2)%s  nfqws2-keenetic      %s(уст. %s)%s\n" "$GREEN" "$NC" "$CYAN" "$cur2" "$NC"
  else
    printf "  %s2)%s  nfqws2-keenetic\n" "$GREEN" "$NC"
  fi
  if [ -n "$curweb" ]; then
    printf "  %s3)%s  nfqws-keenetic-web   %s(уст. %s)%s\n" "$GREEN" "$NC" "$CYAN" "$curweb" "$NC"
  else
    printf "  %s3)%s  nfqws-keenetic-web\n" "$GREEN" "$NC"
  fi
  printf "  %s0)%s  ${LBL_CANCEL}\n" "$DIM" "$NC"
  ask "${LBL_YOUR_CHOICE} [0]: "
  read_menu choice
  case "$choice" in
    1)
      if is_installed "nfqws2-keenetic"; then
        warn "Обнаружен nfqws2-keenetic. Пакеты конфликтуют — nfqws-keenetic нельзя ставить вместе с nfqws2."
        if confirm_no "Удалить nfqws2-keenetic (и веб-интерфейс) перед установкой nfqws-keenetic?"; then
          stop_nfqws2_hard
          if is_installed "nfqws-keenetic-web"; then remove_nfqws_web || true; fi
          opkg remove nfqws2-keenetic 2>/dev/null || true
          stop_nfqws2_hard
          stop_lighttpd_hard
          refresh_opkg_cache
        else
          warn "Установка nfqws-keenetic отменена (nfqws2-keenetic остаётся)."
          return 1
        fi
      fi
      menu_pick_ipk_version "nfqws-keenetic" "" || return 1
      ver="$IPK_PICKED_VER"
      base=$(_opkg_nfqws_pick_base nfqws "$ARCH")
      install_ipk_from_repo "nfqws-keenetic" "nfqws-keenetic" "$base" "$ver" || return 1
      ask_web_install
      ;;
    2)
      if is_installed "nfqws-keenetic"; then
        warn "Обнаружен nfqws-keenetic. Пакеты конфликтуют — nfqws2 нельзя ставить вместе с nfqws-keenetic."
        if confirm_no "Удалить nfqws-keenetic (и веб-интерфейс) перед установкой nfqws2?"; then
          stop_nfqws1_hard
          if is_installed "nfqws-keenetic-web"; then remove_nfqws_web || true; fi
          opkg remove nfqws-keenetic 2>/dev/null || true
          stop_nfqws1_hard
          stop_lighttpd_hard
          refresh_opkg_cache
        else
          warn "Установка nfqws2-keenetic отменена (nfqws-keenetic остаётся)."
          return 1
        fi
      fi
      menu_pick_ipk_version "nfqws2-keenetic" "" || return 1
      ver="$IPK_PICKED_VER"
      base=$(_opkg_nfqws_pick_base nfqws2 "$ARCH")
      install_ipk_from_repo "nfqws2-keenetic" "nfqws2-keenetic" "$base" "$ver" || return 1
      ask_web_install
      ;;
    3)
      menu_pick_ipk_version "nfqws-keenetic-web" "" || return 1
      ver="$IPK_PICKED_VER"
      base=$(_opkg_nfqws_pick_base web all)
      install_ipk_from_repo "nfqws-keenetic-web" "nfqws-keenetic-web" "$base" "$ver" || return 1
      info "Адрес: http://<IP-роутера>:90"
      info "Логин/пароль — учётные данные Entware (по умолчанию root / keenetic)"
      ;;
    0|"") info "${LBL_CANCEL}."; return 0 ;;
    *) warn "${LBL_INVALID}"; return 1 ;;
  esac
}

menu_install_nfqws() {
  echo
  printf '%s\n' "${BOLD}── ${LBL_INSTALL_TITLE} ──${NC}"
  printf "  %s1)%s  nfqws-keenetic\n" "$GREEN" "$NC"
  printf "  %s2)%s  nfqws2-keenetic\n" "$GREEN" "$NC"
  printf "  %s3)%s  nfqws-keenetic-web\n" "$GREEN" "$NC"
  printf "  %s4)%s  nfqws-ui от zemidala\n" "$GREEN" "$NC"
  printf "  %s5)%s  ${LBL_IPK_MENU}\n" "$GREEN" "$NC"
  printf "  %s0)%s  ${LBL_BACK_ITEM}\n" "$DIM" "$NC"
  ask "${LBL_YOUR_CHOICE} [0]: "
  read_menu choice
  case "$choice" in
    1) install_nfqws1 ;;
    2) install_nfqws2 ;;
    3) install_web ;;
    4) install_nfqws2_ui ;;
    5) menu_install_ipk_direct ;;
    0|"") return ;;
    *) warn "${LBL_INVALID}" ;;
  esac
}

# nfqws2-ui (zemidala) — веб-интерфейс для nfqws2
# https://github.com/zemidala/nfqws2-ui
NFQWS2_UI_INSTALL_URL="https://github.com/zemidala/nfqws2-ui/releases/latest/download/install.sh"

install_nfqws2_ui() {
  echo
  info "Установка nfqws2-ui (zemidala)..."
  if ! is_installed "nfqws2-keenetic"; then
    warn "Рекомендуется сначала установить nfqws2-keenetic — интерфейс рассчитан на него."
    if ! confirm_yes "Продолжить установку nfqws2-ui без nfqws2-keenetic?"; then
      info "Отменено."
      return 1
    fi
  fi
  info "Источник: $NFQWS2_UI_INSTALL_URL"
  # ~12 КБ; default min=8000 в run_remote_sh подходит
  if run_remote_sh "$NFQWS2_UI_INSTALL_URL"; then
    info "nfqws2-ui: установщик завершился."
    info "Адрес (Keenetic): http://<IP-роутера>:8090"
    info "Логин — root Entware (пароль как для SSH, по умолчанию keenetic)."
    if command -v nfqws-ui-setup >/dev/null 2>&1 || [ -x /opt/sbin/nfqws-ui-setup ]; then
      info "Управление: nfqws-ui-setup status | version | update"
    fi
  else
    error "Не удалось установить nfqws2-ui."
    return 1
  fi
}

install_web() {
  info "Установка nfqws-keenetic-web..."
  install_deps
  ensure_opkg_repo "nfqws-keenetic-web" "$(_opkg_nfqws_pick_base web all)"
  opkg install nfqws-keenetic-web
  info "Веб-интерфейс установлен."
  info "Адрес: http://<IP-роутера>:90"
  info "Логин/пароль — учётные данные Entware (по умолчанию root / keenetic)"
}

# ---------------------------------------------------------------------------
# 3. Стратегии
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Корневой SHA256SUMS (список strategies/nfqwsN/*.conf без GitHub API)
# ---------------------------------------------------------------------------
REPO_SHA256SUMS_URL="${RAW_BASE}/SHA256SUMS"
REPO_SHA256SUMS_CACHE="/tmp/nfqws-repo-SHA256SUMS"

ensure_repo_sha256sums() {
  local ttl=3600 now age tmp
  now=$(date +%s 2>/dev/null || echo 0)
  if [ -f "$REPO_SHA256SUMS_CACHE" ] && [ -s "$REPO_SHA256SUMS_CACHE" ]; then
    if age=$(stat -c %Y "$REPO_SHA256SUMS_CACHE" 2>/dev/null); then
      [ $((now - age)) -lt "$ttl" ] && return 0
    elif age=$(date -r "$REPO_SHA256SUMS_CACHE" +%s 2>/dev/null); then
      [ $((now - age)) -lt "$ttl" ] && return 0
    else
      return 0
    fi
  fi
  tmp="${REPO_SHA256SUMS_CACHE}.tmp.$$"
  if download_file "$REPO_SHA256SUMS_URL" "$tmp" && [ -s "$tmp" ] && mv -f "$tmp" "$REPO_SHA256SUMS_CACHE"; then
    return 0
  fi
  rm -f "$tmp"
  [ -s "$REPO_SHA256SUMS_CACHE" ] && return 0
  return 1
}

# Имена *.conf из strategies/<ver>/ по корневому SHA256SUMS
list_strategies_from_sums() {
  local ver="$1"
  [ -s "$REPO_SHA256SUMS_CACHE" ] || return 1
  awk -v pref="strategies/${ver}/" '
    NF >= 2 {
      p = $2
      # только strategies/nfqwsN/name.conf (без подкаталогов)
      if (index(p, pref) != 1) next
      rest = substr(p, length(pref) + 1)
      if (rest ~ /\//) next
      if (rest ~ /\.conf$/) print rest
    }
  ' "$REPO_SHA256SUMS_CACHE" | sort -u
}

list_strategies() {
  # 1) SHA256SUMS  2) GitHub API  3) локальный кэш (offline)
  local ver="$1"
  local list="" url cache_list

  if ensure_repo_sha256sums; then
    list=$(list_strategies_from_sums "$ver" || true)
  fi
  if [ -z "$list" ]; then
    url="${STRATEGIES_API}/${ver}"
    list=$(fetch_url "$url" 2>/dev/null | grep -o '"name": *"[^"]*\.conf"' | sed 's/.*"\([^"]*\)".*/\1/' || true)
  fi

  cache_list=$(list_strategies_from_cache "$ver" 2>/dev/null || true)
  if [ -n "$cache_list" ]; then
    list=$(printf '%s\n%s\n' "$list" "$cache_list" | grep -E '\.conf$' | sort -u)
  fi

  if [ -n "$list" ]; then
    printf '%s\n' "$list" | grep -E '\.conf$' || true
    return 0
  fi
  return 1
}


detect_isp_interface() {
  local iface=""
  if command -v ip >/dev/null 2>&1; then
    iface=$(ip route 2>/dev/null | awk '/^default/ {for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
  fi
  if [ -z "$iface" ]; then
    iface=$(route -n 2>/dev/null | awk '/^0\.0\.0\.0/ {print $8; exit}')
  fi
  if [ -z "$iface" ]; then
    iface=$(route 2>/dev/null | awk '/^default/ {print $NF; exit}')
  fi
  echo "$iface"
}

# Проверка глобального IPv6 на интерфейсе (любой scope global, не только 2a00*).
# $1 — один iface или несколько через пробел ("ppp0 eth3"): достаточно одного с global.
# Возвращает 0 если найден, иначе 1.
iface_has_global_ipv6() {
  local ifaces="$1" iface
  [ -z "$ifaces" ] && return 1
  for iface in $ifaces; do
    [ -z "$iface" ] && continue
    if command -v ip >/dev/null 2>&1; then
      # любой inet6 … scope global (2a00, 2a02, 2606, 2001, …); без link/host
      if ip -6 addr show dev "$iface" scope global 2>/dev/null | grep -qE 'inet6[[:space:]]+[0-9a-fA-F]'; then
        return 0
      fi
    else
      # ifconfig (BusyBox): "inet6 addr: 2a02:…/64 Scope:Global"
      if ifconfig "$iface" 2>/dev/null | grep -qiE 'inet6.*Scope:Global'; then
        return 0
      fi
    fi
  done
  return 1
}

# Записать ISP_INTERFACE="…" в conf (замена или вставка в начало).
set_isp_interface_line() {
  local conf="$1" val="$2"
  [ -n "$val" ] || return 0
  if grep -qE '^ISP_INTERFACE=' "$conf" 2>/dev/null; then
    sed -i "s|^ISP_INTERFACE=.*|ISP_INTERFACE=\"$val\"|" "$conf"
  else
    printf 'ISP_INTERFACE="%s"\n' "$val" | cat - "$conf" > "${conf}.new" && mv "${conf}.new" "$conf"
  fi
}

# $1=conf  $2=опционально: ISP из конфига ДО смены стратегии (эталон для сравнения)
fix_isp_interface() {
  local conf="$1" preferred="${2:-}" detected current ipv6_val current_ipv6 chosen iface_for_v6 conf_isp
  detected=$(detect_isp_interface)
  if [ -z "$detected" ]; then
    warn "Не удалось определить интерфейс провайдера (route/ip route)."
    return 1
  fi

  # Эталон: переданное значение из старого конфига, иначе то что уже в conf
  # tr -d '\r"' — иначе CRLF из .conf даёт \r и ломает вывод
  if [ -n "$preferred" ]; then
    current=$(printf '%s' "$preferred" | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  else
    current=$(grep -E '^ISP_INTERFACE=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  fi

  info "Интерфейс провайдера (default route): ${GREEN}${detected}${NC}"
  if [ -n "$current" ]; then
    info "В текущем конфиге: ISP_INTERFACE=\"${RED}${current}${NC}\""
  else
    info "В текущем конфиге ISP_INTERFACE не задан."
  fi

  chosen=""
  if [ -n "$current" ] && [ "$current" = "$detected" ]; then
    info "ISP_INTERFACE уже совпадает с интерфейсом провайдера."
    chosen="$detected"
  elif [ -z "$current" ]; then
    ask "Установить ISP_INTERFACE=\"${GREEN}${detected}${NC}\"? [${GREEN}Y${NC}/${RED}n${NC}]: "
    read -r ans
    case "$ans" in
      n|N|н|Н) warn "ISP_INTERFACE не изменён." ;;
      *) chosen="$detected" ;;
    esac
  else
    # current ≠ detected: Y → detected, N → оставить как в текущем конфиге
    ask "Установить ISP_INTERFACE=\"${GREEN}${detected}${NC}\"? (в текущем конфиге: \"${RED}${current}${NC}\") [${GREEN}Y${NC}/${RED}n${NC}]: "
    read -r ans
    case "$ans" in
      n|N|н|Н)
        chosen="$current"
        info "Оставляем ISP_INTERFACE=\"${RED}${current}${NC}\" из текущего конфига."
        ;;
      *) chosen="$detected" ;;
    esac
  fi

  if [ -n "$chosen" ]; then
    conf_isp=$(grep -E '^ISP_INTERFACE=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    if [ "$conf_isp" != "$chosen" ]; then
      set_isp_interface_line "$conf" "$chosen"
      info "ISP_INTERFACE=\"$chosen\" записан в $conf"
    fi
  fi

  # --- IPV6_ENABLED: по фактическому ISP (chosen или то что в conf / detected) ---
  iface_for_v6="$chosen"
  [ -z "$iface_for_v6" ] && iface_for_v6=$(grep -E '^ISP_INTERFACE=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  [ -z "$iface_for_v6" ] && iface_for_v6="$detected"

  echo
  info "=== Проверка IPv6 на $iface_for_v6 ==="
  if iface_has_global_ipv6 "$iface_for_v6"; then
    ipv6_val=1
    info "Найден глобальный IPv6 (scope global) на $iface_for_v6 → IPV6_ENABLED=1"
  else
    ipv6_val=0
    info "Глобальный IPv6 на $iface_for_v6 не найден → IPV6_ENABLED=0"
  fi

  current_ipv6=$(grep -E '^IPV6_ENABLED=' "$conf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  if [ "$current_ipv6" = "$ipv6_val" ]; then
    info "IPV6_ENABLED уже = $ipv6_val — без изменений."
  else
    if grep -qE '^IPV6_ENABLED=' "$conf" 2>/dev/null; then
      sed -i "s|^IPV6_ENABLED=.*|IPV6_ENABLED=$ipv6_val|" "$conf"
    else
      if grep -qE '^ISP_INTERFACE=' "$conf" 2>/dev/null; then
        sed -i "/^ISP_INTERFACE=/a IPV6_ENABLED=$ipv6_val" "$conf"
      else
        printf 'IPV6_ENABLED=%s\n' "$ipv6_val" | cat - "$conf" > "${conf}.new" && mv "${conf}.new" "$conf"
      fi
    fi
    info "IPV6_ENABLED=$ipv6_val записан в $conf"
  fi
}

extract_blob_paths() {
  grep -vE '^[[:space:]]*#' "$1" 2>/dev/null | tr ' \t' '\n' | \
    sed -n -e 's/.*@\(\/[^[:space:]"]*\.bin\).*/\1/p' \
           -e 's/.*=\(\/[^[:space:]"]*\.bin\).*/\1/p' | sort -u
}

extract_list_paths() {
  grep -vE '^[[:space:]]*#' "$1" 2>/dev/null | tr ' \t' '\n' | \
    sed -n -e 's/.*[=:]\(\/[^[:space:]"]*\.list\).*/\1/p' \
           -e 's/^\(\/[^[:space:]"]*\.list\)$/\1/p' | sort -u
}

# Пути --lua-init=@/opt/etc/nfqws2/lua/....lua из конфига
extract_lua_paths() {
  grep -vE '^[[:space:]]*#' "$1" 2>/dev/null | tr ' \t' '\n' | \
    sed -n -e 's/.*@\(\/[^[:space:]"]*\.lua\(\.gz\)\?\).*/\1/p' \
           -e 's/.*=\(\/[^[:space:]"]*\.lua\(\.gz\)\?\).*/\1/p' | sort -u
}

# lua считается на месте, если есть .lua или .lua.gz (nfqws2 принимает оба)
lua_file_present() {
  local p="$1"
  [ -f "$p" ] && return 0
  case "$p" in
    *.lua.gz)
      [ -f "${p%.gz}" ] && return 0
      ;;
    *.lua)
      [ -f "${p}.gz" ] && return 0
      ;;
  esac
  return 1
}

# Проверка lua из --lua-init; отсутствующие качаем из strategies/lua/
# $1=ver (совместимость) $2=conf  $3=auto (1 — без confirm)
check_lua() {
  local conf="$2" auto="${3:-0}"
  local paths path name missing=0 missing_list="" dest

  if [ ! -f "$conf" ]; then
    warn "Конфиг $conf не найден — проверка lua пропущена."
    return 1
  fi

  paths=$(extract_lua_paths "$conf")
  if [ -z "$paths" ]; then
    info "В конфиге нет --lua-init — проверка lua не требуется."
    return 0
  fi

  info "lua, указанные в конфиге (.lua или .lua.gz):"
  for path in $paths; do
    if lua_file_present "$path"; then
      if [ -f "$path" ]; then
        info "  OK  $path"
      elif [ -f "${path}.gz" ]; then
        info "  OK  ${path}.gz"
      else
        info "  OK  ${path%.gz}"
      fi
    else
      warn "  нет $path / ${path}.gz"
      missing=1
      missing_list="$missing_list $path"
    fi
  done

  [ "$missing" -eq 0 ] && { info "Все используемые lua на месте."; return 0; }

  warn "Часть lua отсутствует."
  if [ "$auto" != "1" ]; then
    confirm_yes "Скачать отсутствующие lua из strategies/lua/?" || return 0
  else
    info "Скачивание отсутствующих lua..."
  fi

  for path in $missing_list; do
    name=$(basename "$path")
    # качаем без .gz — в репозитории strategies/lua/*.lua
    case "$name" in
      *.lua.gz) name="${name%.gz}" ;;
    esac
    dest="$(dirname "$path")/$name"
    mkdir -p "$(dirname "$dest")"
    info "Скачивание $name → $dest"
    if download_file "${RAW_BASE}/strategies/lua/${name}" "$dest"; then
      info "  готово"
    else
      rm -f "$dest"
      warn "  нет в репозитории / ошибка загрузки — $name"
    fi
  done
}

# Универсальная проверка отсутствующих файлов из конфига
# $1=label $2=conf $3=extractor_func $4=repo_subdir $5=ask_msg
# $6=auto — без confirm, сразу скачать отсутствующие
check_conf_files() {
  local label="$1" conf="$2" extractor="$3" repo_sub="$4" ask_msg="$5" auto="${6:-0}"
  local paths path name missing=0 missing_list=""

  if [ ! -f "$conf" ]; then
    warn "Конфиг $conf не найден — проверка $label пропущена."
    return 1
  fi

  paths=$($extractor "$conf")
  if [ -z "$paths" ]; then
    info "В конфиге нет ссылок на $label — проверка не требуется."
    return 0
  fi

  info "$label, указанные в конфиге:"
  for path in $paths; do
    if [ -f "$path" ]; then
      info "  OK  $path"
    else
      warn "  нет $path"
      missing=1
      missing_list="$missing_list $path"
    fi
  done

  [ "$missing" -eq 0 ] && { info "Все используемые $label на месте."; return 0; }

  warn "Часть $label отсутствует."
  if [ "$auto" != "1" ]; then
    confirm_yes "$ask_msg" || return 0
  else
    info "Скачивание отсутствующих $label..."
  fi

  for path in $missing_list; do
    name=$(basename "$path")
    mkdir -p "$(dirname "$path")"
    # auto.list заполняется демоном — пустой допустим только для него
    if [ "$repo_sub" = "lists" ] && [ "$name" = "auto.list" ]; then
      touch "$path"
      info "  создан пустой $path (заполняется демоном)"
      continue
    fi
    info "Скачивание $name → $path"
    if download_file "${RAW_BASE}/strategies/${repo_sub}/${name}" "$path"; then
      info "  готово"
    else
      rm -f "$path"
      warn "  нет в репозитории / ошибка загрузки — файл не создан ($name)"
    fi
  done
}

# Проверка blobs: наличие + SHA256 (по strategies/blobs/SHA256SUMS).
# Устаревшие/битые и отсутствующие предлагается скачать.
# $1=ver (не используется, совместимость) $2=conf
check_blobs() {
  local conf="$2"
  local paths path name missing=0 missing_list="" expected local_sha sums_ok=0

  if [ ! -f "$conf" ]; then
    warn "Конфиг $conf не найден — проверка blobs пропущена."
    return 1
  fi

  paths=$(extract_blob_paths "$conf")
  if [ -z "$paths" ]; then
    info "В конфиге нет ссылок на blobs — проверка не требуется."
    return 0
  fi

  if ensure_blobs_sha256sums; then
    sums_ok=1
    info "Эталон SHA256SUMS загружен (кэш: $BLOBS_SHA256SUMS_CACHE)."
  else
    warn "SHA256SUMS недоступен — проверка только по наличию файлов."
  fi

  info "blobs, указанные в конфиге:"
  for path in $paths; do
    name=$(basename "$path")
    if [ ! -f "$path" ]; then
      warn "  нет $path"
      missing=1
      missing_list="$missing_list $path"
      continue
    fi

    if [ "$sums_ok" -eq 1 ] && have_sha256; then
      expected=$(blob_expected_sha256 "$name")
      if [ -n "$expected" ]; then
        local_sha=$(file_sha256 "$path" || true)
        if [ -n "$local_sha" ] && [ "$local_sha" = "$expected" ]; then
          info "  OK  $path  (sha256)"
        else
          warn "  устарел/повреждён $path"
          [ -n "$local_sha" ] && info "    local  $local_sha"
          info "    expect $expected"
          missing=1
          missing_list="$missing_list $path"
        fi
      else
        info "  OK  $path  (нет в SHA256SUMS)"
      fi
    else
      info "  OK  $path"
    fi
  done

  [ "$missing" -eq 0 ] && { info "Все используемые blobs на месте и актуальны."; return 0; }

  warn "Часть blobs отсутствует или не совпадает с репозиторием."
  confirm_yes "Скачать отсутствующие/устаревшие blobs из strategies/blobs/?" || return 0

  for path in $missing_list; do
    name=$(basename "$path")
    mkdir -p "$(dirname "$path")"
    info "Скачивание $name → $path"
    if ! download_file "${RAW_BASE}/strategies/blobs/${name}" "$path"; then
      rm -f "$path"
      warn "  нет в репозитории / ошибка загрузки — файл не создан ($name)"
      continue
    fi
    # пост-проверка SHA при наличии эталона
    if [ "$sums_ok" -eq 1 ] && have_sha256; then
      expected=$(blob_expected_sha256 "$name")
      if [ -n "$expected" ]; then
        local_sha=$(file_sha256 "$path" || true)
        if [ -n "$local_sha" ] && [ "$local_sha" = "$expected" ]; then
          info "  готово (sha256 OK)"
        else
          warn "  скачан, но sha256 не совпал — удаляю $path"
          [ -n "$local_sha" ] && info "    local  $local_sha"
          info "    expect $expected"
          rm -f "$path"
        fi
      else
        info "  готово (нет эталона в SHA256SUMS)"
      fi
    else
      info "  готово"
    fi
  done
}

# $3=1 — сразу скачать отсутствующие без вопроса
check_lists() { check_conf_files "lists" "$2" extract_list_paths "lists" "Скачать отсутствующие lists из strategies/lists/?" "${3:-0}"; }


# Создать отсутствующие list-файлы из conf (пустые), чтобы nfqws2 не падал на hostlist
ensure_conf_list_files() {
  local conf="$1" paths path
  [ -n "$conf" ] && [ -f "$conf" ] || return 0
  paths=$(extract_list_paths "$conf")
  [ -n "$paths" ] || return 0
  for path in $paths; do
    mkdir -p "$(dirname "$path")"
    if [ ! -f "$path" ]; then
      touch "$path"
      warn "Создан пустой list (отсутствовал): $path"
    fi
  done
}

# Обновить все .list, на которые ссылается конфиг (пути из extract_list_paths).
# $1=ver  $2=conf
# auto.list не качается из репозитория (заполняется демоном) — только touch при отсутствии.
update_lists() {
  local ver="$1" conf="$2" paths path name dest_dir count=0
  dest_dir=$(nfqws_lists_dir "$ver")
  mkdir -p "$dest_dir"

  if [ -n "$conf" ] && [ -f "$conf" ]; then
    paths=$(extract_list_paths "$conf")
  fi
  if [ -z "$paths" ]; then
    # fallback: стандартный набор, если в конфиге нет явных путей
    paths=""
    for name in user.list exclude.list ipset.list ipset_exclude.list; do
      paths="$paths ${dest_dir}/${name}"
    done
    warn "В конфиге нет ссылок на lists — обновляем стандартный набор."
  fi

  info "Обновление lists из strategies/lists/:"
  for path in $paths; do
    name=$(basename "$path")
    mkdir -p "$(dirname "$path")"
    # auto.list / user-extra / exclude-extra — часто пустые; демон/пользователь наполняет сам
    case "$name" in
      auto.list|user-extra.list|exclude-extra.list|ipset_exclude-extra.list)
        if [ ! -f "$path" ]; then
          touch "$path"
          info "  создан пустой $path ($name)"
        else
          info "  $name уже есть (не перезаписываем пустым)"
        fi
        # всё равно пробуем скачать из репо, если есть непустой
        if download_file "${RAW_BASE}/strategies/lists/${name}" "/tmp/nfqws-list-$$-$name"; then
          if [ -s "/tmp/nfqws-list-$$-$name" ]; then
            mv -f "/tmp/nfqws-list-$$-$name" "$path"
            info "    → $path (из репозитория)"
            count=$((count + 1))
          else
            rm -f "/tmp/nfqws-list-$$-$name"
          fi
        else
          rm -f "/tmp/nfqws-list-$$-$name"
        fi
        continue
        ;;
    esac
    info "  $name ..."
    if download_file "${RAW_BASE}/strategies/lists/${name}" "$path"; then
      info "    → $path"
      count=$((count + 1))
    else
      warn "    не удалось скачать $name"
      if [ ! -f "$path" ]; then
        touch "$path"
        warn "    создан пустой $path (иначе nfqws2 не стартует)"
      fi
    fi
  done
  info "Обновлено lists: $count"
}

# Восстановить строку VAR=… в конфиге (полная строка как была, без CRLF).
# $1=conf  $2=имя переменной (POLICY_NAME)  $3=сохранённая строка целиком (POLICY_NAME="nfqws")
restore_conf_var_line() {
  local conf="$1" var="$2" line="$3"
  [ -n "$line" ] || return 0
  line=$(printf '%s' "$line" | tr -d '\r')
  if grep -qE "^${var}=" "$conf" 2>/dev/null; then
    sed -i "s|^${var}=.*|${line}|" "$conf"
  elif grep -qE '^(POLICY_|ISP_INTERFACE=)' "$conf" 2>/dev/null; then
    # вставить после последней строки POLICY_* / ISP_INTERFACE
    awk -v line="$line" '
      { buf[NR] = $0; if ($0 ~ /^(POLICY_|ISP_INTERFACE=)/) last = NR }
      END {
        n = NR
        for (i = 1; i <= n; i++) {
          print buf[i]
          if (i == last) print line
        }
        if (!last) print line
      }
    ' "$conf" > "${conf}.new" && mv "${conf}.new" "$conf"
  else
    printf '%s\n' "$line" >> "$conf"
  fi
}

apply_strategy() {
  local ver="$1" conf_name="$2" conf_path conf_dest tmp had_rkn=0 rkn_path
  local saved_policy_name="" saved_policy_exclude="" had_policy=0
  local pn_val pe_val policy_nondefault=0
  local init_script stopped_svc=0 cache_file saved_isp=""

  conf_dest=$(nfqws_conf_path "$ver")

  if [ "$conf_name" = "default" ]; then
    if [ "$ver" = "1" ]; then
      conf_path="https://raw.githubusercontent.com/nfqws/nfqws-keenetic/master/etc/nfqws/nfqws.conf"
    else
      conf_path="https://raw.githubusercontent.com/nfqws/nfqws2-keenetic/master/etc/nfqws2/nfqws2.conf"
    fi
  else
    conf_path="${RAW_BASE}/strategies/nfqws${ver}/${conf_name}"
  fi

  if [ ! -f "$conf_dest" ]; then
    error "Конфиг $conf_dest не найден. Сначала установите соответствующий пакет."
    return 1
  fi

  # Запоминаем привязку rkn.list в MODE_LIST — стратегия перезапишет весь конфиг
  if conf_has_rkn_hostlist "$conf_dest" "$ver"; then
    had_rkn=1
    info "В текущем конфиге есть привязка rkn.list — будет восстановлена после смены стратегии."
  fi

  # Сохранить POLICY_NAME / POLICY_EXCLUDE (стратегия обычно их затирает).
  # Стандарт: POLICY_NAME="nfqws" POLICY_EXCLUDE=0 — без лишних сообщений в лог.
  if grep -qE '^POLICY_NAME=' "$conf_dest" 2>/dev/null; then
    saved_policy_name=$(grep -E '^POLICY_NAME=' "$conf_dest" 2>/dev/null | head -1 | tr -d '\r')
    had_policy=1
  fi
  if grep -qE '^POLICY_EXCLUDE=' "$conf_dest" 2>/dev/null; then
    saved_policy_exclude=$(grep -E '^POLICY_EXCLUDE=' "$conf_dest" 2>/dev/null | head -1 | tr -d '\r')
    had_policy=1
  fi

  # ISP_INTERFACE из текущего конфига (до замены стратегией) — эталон для сравнения с route
  if grep -qE '^ISP_INTERFACE=' "$conf_dest" 2>/dev/null; then
    saved_isp=$(grep -E '^ISP_INTERFACE=' "$conf_dest" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  fi

  info "Скачивание стратегии: $conf_name"
  info "URL: $conf_path"
  tmp="/tmp/nfqws-strategy-$$.conf"
  init_script=$(nfqws_init_path "$ver")

  if ! download_file "$conf_path" "$tmp"; then
    # default: запасной branch main
    if [ "$conf_name" = "default" ] && echo "$conf_path" | grep -q '/master/'; then
      conf_path=$(echo "$conf_path" | sed 's|/master/|/main/|')
      info "Пробуем branch main: $conf_path"
      download_file "$conf_path" "$tmp" || true
    fi
  fi

  # Сеть/DPI мешают — остановить nfqws и повторить (сервис может ломать загрузку)
  if [ ! -s "$tmp" ] && [ -x "$init_script" ]; then
    warn "Скачивание не удалось — останавливаем $(basename "$init_script") и пробуем снова..."
    "$init_script" stop 2>/dev/null || true
    stopped_svc=1
    sleep 1
    download_file "$conf_path" "$tmp" || true
  fi

  if [ ! -s "$tmp" ]; then
    # offline: локальный кэш
    cache_file=$(cache_strategy_path "$ver" "$conf_name")
    if [ -f "$cache_file" ] && [ -s "$cache_file" ]; then
      warn "Сеть недоступна — берём из кэша: $cache_file"
      cp "$cache_file" "$tmp"
    else
      error "Не удалось скачать $conf_path (и нет кэша offline)"
      [ "$stopped_svc" -eq 1 ] && service_restart "$init_script"
      return 1
    fi
  else
    save_strategy_cache "$ver" "$conf_name" "$tmp" 2>/dev/null || true
  fi

  # CRLF → LF: иначе source конфига даёт «: not found» и ломает порты в iptables
  if tr -d '\r' < "$tmp" > "${tmp}.lf" 2>/dev/null; then
    mv "${tmp}.lf" "$tmp"
  else
    rm -f "${tmp}.lf"
  fi

  backup_file "$conf_dest"

  if grep -qE '^(ISP_INTERFACE|NFQWS_ARGS|NFQWS_BASE_ARGS)=' "$tmp" 2>/dev/null; then
    cp "$tmp" "$conf_dest"
    info "Конфиг полностью заменён стратегией $conf_name"
  else
    warn "Файл стратегии не выглядит как полный конфиг — попробуйте вручную."
    cat "$tmp"
    rm -f "$tmp"
    return 1
  fi
  rm -f "$tmp"

  # POLICY_*: стандарт (nfqws / 0) не трогаем; нестандартные — восстановить по Y/n (да по умолчанию)
  if [ "$had_policy" -eq 1 ]; then
    pn_val=$(printf '%s' "${saved_policy_name#POLICY_NAME=}" | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    pe_val=$(printf '%s' "${saved_policy_exclude#POLICY_EXCLUDE=}" | tr -d '\r"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    policy_nondefault=0
    [ -n "$saved_policy_name" ] && [ "$pn_val" != "nfqws" ] && policy_nondefault=1
    [ -n "$saved_policy_exclude" ] && [ "$pe_val" != "0" ] && policy_nondefault=1

    if [ "$policy_nondefault" -eq 1 ]; then
      echo
      info "Сохранённые POLICY_* отличаются от стандартных (nfqws / 0):"
      [ -n "$saved_policy_name" ] && info "  $saved_policy_name"
      [ -n "$saved_policy_exclude" ] && info "  $saved_policy_exclude"
      if confirm_yes "Восстановить эти POLICY_NAME / POLICY_EXCLUDE?"; then
        [ -n "$saved_policy_name" ] && restore_conf_var_line "$conf_dest" "POLICY_NAME" "$saved_policy_name"
        [ -n "$saved_policy_exclude" ] && restore_conf_var_line "$conf_dest" "POLICY_EXCLUDE" "$saved_policy_exclude"
        info "POLICY_* восстановлены."
      else
        info "Восстановление POLICY_* пропущено."
      fi
    fi
  fi

  echo
  info "=== Проверка ISP_INTERFACE / IPV6_ENABLED ==="
  # $saved_isp — значение из конфига до смены стратегии
  fix_isp_interface "$conf_dest" "$saved_isp"

  echo
  info "=== Проверка blobs ==="
  check_blobs "$ver" "$conf_dest"

  echo
  info "=== Проверка lua ==="
  check_lua "$ver" "$conf_dest"

  echo
  info "=== Lists ==="
  # Y — все lists из конфига; N — только отсутствующие (без дополнительного вопроса)
  if confirm_no "Обновить все lists, указанные в конфиге, из репозитория?"; then
    update_lists "$ver" "$conf_dest"
  else
    info "Полное обновление lists пропущено — скачиваем отсутствующие..."
    check_lists "$ver" "$conf_dest" 1
  fi
  # Любой пропуск/ошибка загрузки не должен оставлять дыры в hostlist
  ensure_conf_list_files "$conf_dest"

  # Восстановить привязку rkn.list в MODE_LIST, если она была до смены стратегии
  if [ "$had_rkn" -eq 1 ]; then
    echo
    info "=== Восстановление rkn.list (MODE_LIST + CUSTOM exclude) ==="
    # skip_backup=1 — бэкап уже сделан перед заменой конфига стратегией
    if inject_rkn_into_mode_list "$ver" "$conf_dest" 1; then
      rkn_path=$(rkn_list_path "$ver" 2>/dev/null || true)
      if [ -n "$rkn_path" ] && [ ! -f "$rkn_path" ]; then
        warn "Файл $rkn_path отсутствует — скачайте через пункт меню «rkn.list»."
      fi
    fi
  fi

  # ts-фулинг: нужен TCP timestamp на Windows
  warn_ts_fooling "$conf_dest"

  echo
  service_restart "$(nfqws_init_path "$ver")"
  info "Сервис перезапущен."
}

# Предупреждение, если в конфиге --dpi-desync-fooling=ts или tcp_ts
warn_ts_fooling() {
  local conf="$1"
  [ -f "$conf" ] || return 0
  # ищем в не-комментариях
  if ! grep -vE '^[[:space:]]*#' "$conf" 2>/dev/null | grep -qE -- '--dpi-desync-fooling=ts|tcp_ts'; then
    return 0
  fi
  echo
  printf '%s\n' "${RED}${BOLD}⚠ ВАЖНО${NC}"
  printf '%s\n' "${RED}При использовании ts-фулинг в стратегиях нужно убедиться,${NC}"
  printf '%s\n' "${RED}что TCP timestamp включён и работает (только для WINDOWS ОС).${NC}"
  echo
  printf '%s\n' "${RED}Включить метки времени RFC 1323 (CMD от администратора):${NC}"
  echo
  printf '%s\n' "${RED}  netsh interface tcp set global timestamps=enabled${NC}"
  echo
}

# Метка стратегии из комментария: # general (SIMPLE FAKE ALT).bat -> nfqws2
# Возвращает текст в скобках как есть (для отображения).
detect_current_strategy() {
  local conf="$1" id line
  [ -f "$conf" ] || return 0
  # 1) классика: # general (ALT11).bat -> NFQWS2 / Flowseal ...
  id=$(grep -iE 'general[[:space:]]*\(' "$conf" 2>/dev/null | \
    sed -n 's/.*(\([^)]*\)).*/\1/p' | head -1 | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  if [ -n "$id" ]; then
    printf '%s\n' "$id"
    return 0
  fi
  # 2) Flowseal 2.x без general(): # Flowseal 2.0.0 / ALT11 [/ ...]
  line=$(grep -iE '^[[:space:]]*#[[:space:]]*Flowseal[[:space:]]+[0-9]' "$conf" 2>/dev/null | head -1)
  if [ -n "$line" ]; then
    id=$(printf '%s\n' "$line" | sed -n 's|^[[:space:]]*#[^/]*/[[:space:]]*\([^/]*\).*|\1|p' | sed 's/[[:space:]]*$//;s/^[[:space:]]*//')
    [ -n "$id" ] && printf '%s\n' "$id"
  fi
}

strategy_id_norm() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]_-'
}

# Восстановление конфига из .bak.* (nfqws.conf.bak.YYYYMMDDHHMMSS / nfqws2.conf.bak.…)
restore_conf_from_backup() {
  local ver="$1"
  local conf_dest conf_dir conf_base bak_list i f num selected count=0

  conf_dest=$(nfqws_conf_path "$ver")
  conf_dir=$(dirname "$conf_dest")
  conf_base=$(basename "$conf_dest")

  echo
  info "Резервные копии конфига ($conf_base) — NFQWS V${ver}:"
  # от свежего к старому (timestamp в имени: .bak.YYYYMMDDHHMMSS)
  bak_list=$(
    for f in "$conf_dir"/"$conf_base".bak.*; do
      [ -f "$f" ] || continue
      echo "$f"
    done | sort -r
  )
  count=0
  for f in $bak_list; do
    count=$((count + 1))
    # стратегия из комментария вида: #  general (ALT11).bat  ->  nfqws2
    strat=$(grep -iE 'general[[:space:]]*\(' "$f" 2>/dev/null | \
      sed -n 's/.*(\([^)]*\)).*/\1/p' | head -1 | tr -d '[:space:]')
    if [ -n "$strat" ]; then
      tag=" ($strat)"
    else
      tag=""
    fi
    if [ "$count" -eq 1 ]; then
      printf "  %s%2d) %s%s%s\n" "$YELLOW$BOLD" "$count" "$(basename "$f")" "$tag" "$NC"
    else
      printf "  %2d) %s%s\n" "$count" "$(basename "$f")" "$tag"
    fi
  done

  if [ "$count" -eq 0 ]; then
    warn "Резервные копии не найдены в $conf_dir"
    return 0
  fi

  echo "   0) ${LBL_BACK_ITEM}"
  ask "${LBL_YOUR_CHOICE} [0]: "
  read -r num
  [ -z "$num" ] || [ "$num" = "0" ] && return 0

  i=1
  selected=""
  for f in $bak_list; do
    if [ "$i" = "$num" ]; then
      selected="$f"
      break
    fi
    i=$((i + 1))
  done
  [ -z "$selected" ] && { warn "Неверный номер"; return 1; }

  echo
  info "Восстановление из: $(basename "$selected")"
  info "В текущий конфиг:  $conf_dest"
  if ! confirm_yes "Восстановить этот бэкап?"; then
    info "Отменено."
    return 0
  fi

  if ! cp -a "$selected" "$conf_dest"; then
    error "Не удалось скопировать $selected → $conf_dest"
    return 1
  fi
  info "Конфиг восстановлен из $(basename "$selected")"

  echo
  info "=== Проверка ISP_INTERFACE / IPV6_ENABLED ==="
  fix_isp_interface "$conf_dest"

  echo
  service_restart "$(nfqws_init_path "$ver")"
  info "Сервис перезапущен."
}


# ---------------------------------------------------------------------------
# Fortnite UDP (ошибка #5) — ipset + профиль в NFQWS_ARGS_CUSTOM (nfqws2)
# Discussion: Flowseal/zapret-discord-youtube #19837 способ 2
# ---------------------------------------------------------------------------
FORTNITE_IPSET_NAME="ipset_fortnite.list"
FORTNITE_IPSET_PATH="/opt/etc/nfqws2/lists/ipset_fortnite.list"
# iptables multiport: max 15 slots (range a:b = 2). Держим минимум под #5.
# Основные матч-порты; 5222/5795/6250 — опционально, если есть слоты.
FORTNITE_UDP_PORTS_CORE="9000:10000,15000:15999"
FORTNITE_UDP_PORTS_EXTRA="5222,5795,6250"
FORTNITE_UDP_PORTS_CONF="9000:10000,15000:15999"
FORTNITE_MARKER="Fortnite_UDP"
FORTNITE_ACTIVE_GAME_BLOB="/opt/etc/nfqws2/blobs/quic_initial_4pda_to.bin"

fortnite_profile_lines() {
  cat <<'PROF'
--name=Fortnite_UDP
--filter-udp=5222,5795,6250,9000-10000,15000-15999
--ipset=/opt/etc/nfqws2/lists/ipset_fortnite.list
--out-range=-n2
--payload=all
--lua-desync=fake:blob=ACTIVE_GAME:repeats=12:payload=all
PROF
}

fortnite_is_enabled() {
  local conf="$1"
  [ -f "$conf" ] || return 1
  grep -qE -- "--name=[[:space:]]*${FORTNITE_MARKER}|--name=\"${FORTNITE_MARKER}\"" "$conf" 2>/dev/null
}

fortnite_ensure_ipset_file() {
  local dest="$FORTNITE_IPSET_PATH" url name="$FORTNITE_IPSET_NAME"
  mkdir -p "$(dirname "$dest")" 2>/dev/null || true
  if [ -s "$dest" ]; then
    info "ipset Fortnite уже есть: $dest ($(wc -c < "$dest" 2>/dev/null | tr -d ' ') байт)"
    return 0
  fi
  info "Скачивание $name ..."
  if download_file "${RAW_BASE}/strategies/lists/${name}" "$dest" && [ -s "$dest" ]; then
    info "  → $dest"
    return 0
  fi
  error "Не удалось скачать $name"
  return 1
}

# Слоты xt_multiport: одиночный порт=1, диапазон a:b=2. Лимит ядра — 15.
fortnite_multiport_slots() {
  local list="$1" p slots=0
  list=$(printf '%s' "$list" | tr -d '"' | tr -d "'")
  IFS=','
  for p in $list; do
    p=$(printf '%s' "$p" | tr -d ' ')
    [ -n "$p" ] || continue
    case "$p" in
      *:*) slots=$((slots + 2)) ;;
      *)   slots=$((slots + 1)) ;;
    esac
  done
  unset IFS
  printf '%s' "$slots"
}

fortnite_get_udp_ports() {
  local conf="$1" line val
  line=$(grep -E '^UDP_PORTS=' "$conf" 2>/dev/null | head -1)
  [ -n "$line" ] || { printf ''; return 0; }
  val=${line#UDP_PORTS=}
  printf '%s' "$val" | tr -d '"' | tr -d "'"
}

fortnite_set_udp_ports() {
  local conf="$1" val="$2"
  if grep -qE '^UDP_PORTS=' "$conf" 2>/dev/null; then
    sed -i "s|^UDP_PORTS=.*|UDP_PORTS=${val}|" "$conf"
  else
    printf 'UDP_PORTS=%s\n' "$val" >> "$conf"
  fi
}

# Убрать токены Fortnite из UDP_PORTS (core+extra)
fortnite_strip_udp_ports() {
  local conf="$1" val new="" p keep
  val=$(fortnite_get_udp_ports "$conf")
  [ -n "$val" ] || return 0
  IFS=','
  for p in $val; do
    p=$(printf '%s' "$p" | tr -d ' ')
    [ -n "$p" ] || continue
    keep=1
    case ",${FORTNITE_UDP_PORTS_CORE},${FORTNITE_UDP_PORTS_EXTRA}," in
      *",${p},"*) keep=0 ;;
    esac
    [ "$keep" -eq 1 ] || continue
    if [ -z "$new" ]; then new="$p"; else new="${new},${p}"; fi
  done
  unset IFS
  fortnite_set_udp_ports "$conf" "$new"
  info "UDP_PORTS: порты Fortnite сняты → ${new:-<пусто>}"
}

# Добавить порты Fortnite с учётом лимита multiport=15 (иначе iptables: too many ports)
fortnite_ensure_udp_ports() {
  local conf="$1" val slots room p missing="" skipped=""
  local max=15
  val=$(fortnite_get_udp_ports "$conf")
  # сначала убрать старые fortnite-токены (чтобы не дублировать и пересчитать)
  if [ -n "$val" ]; then
    local cleaned="" keep
    IFS=','
    for p in $val; do
      p=$(printf '%s' "$p" | tr -d ' ')
      [ -n "$p" ] || continue
      keep=1
      case ",${FORTNITE_UDP_PORTS_CORE},${FORTNITE_UDP_PORTS_EXTRA}," in
        *",${p},"*) keep=0 ;;
      esac
      [ "$keep" -eq 1 ] || continue
      if [ -z "$cleaned" ]; then cleaned="$p"; else cleaned="${cleaned},${p}"; fi
    done
    unset IFS
    val="$cleaned"
  fi
  slots=$(fortnite_multiport_slots "$val")
  room=$((max - slots))
  if [ "$room" -lt 4 ]; then
    error "UDP_PORTS уже занимает $slots/$max слотов multiport — нет места даже для 9000:10000,15000:15999 (нужно 4)."
    error "Освободите порты в UDP_PORTS вручную или смените стратегию, затем снова 90→1."
    fortnite_set_udp_ports "$conf" "$val"
    return 1
  fi
  # core всегда
  IFS=','
  for p in $FORTNITE_UDP_PORTS_CORE; do
    p=$(printf '%s' "$p" | tr -d ' ')
    [ -n "$p" ] || continue
    if [ -z "$val" ]; then val="$p"; else val="${val},${p}"; fi
    missing="${missing} ${p}"
  done
  unset IFS
  slots=$(fortnite_multiport_slots "$val")
  room=$((max - slots))
  # extra — только если влезает
  IFS=','
  for p in $FORTNITE_UDP_PORTS_EXTRA; do
    p=$(printf '%s' "$p" | tr -d ' ')
    [ -n "$p" ] || continue
    case "$p" in *:*) need=2 ;; *) need=1 ;; esac
    if [ "$room" -ge "$need" ]; then
      val="${val},${p}"
      missing="${missing} ${p}"
      room=$((room - need))
    else
      skipped="${skipped} ${p}"
    fi
  done
  unset IFS
  fortnite_set_udp_ports "$conf" "$val"
  FORTNITE_UDP_PORTS_CONF=$(printf '%s' "$missing" | sed 's/^ //;s/ /,/g')
  info "UDP_PORTS: Fortnite добавлены:${missing} (слотов $(fortnite_multiport_slots "$val")/$max)"
  info "UDP_PORTS → $val"
  if [ -n "$skipped" ]; then
    warn "Не влезли в multiport (лимит 15):${skipped} — для #5 обычно хватает 9000:10000 и 15000:15999"
  fi
  return 0
}


# Зарегистрировать blob ACTIVE_GAME в NFQWS_BASE_ARGS при отсутствии
fortnite_ensure_active_game_blob() {
  local conf="$1" blob="$FORTNITE_ACTIVE_GAME_BLOB"
  if grep -qE -- '--blob=ACTIVE_GAME:' "$conf" 2>/dev/null; then
    info "blob ACTIVE_GAME уже в конфиге"
    return 0
  fi
  # скачать blob если нет
  if [ ! -s "$blob" ]; then
    mkdir -p "$(dirname "$blob")" 2>/dev/null || true
    info "Скачивание quic_initial_4pda_to.bin (ACTIVE_GAME) ..."
    download_file "${RAW_BASE}/strategies/blobs/quic_initial_4pda_to.bin" "$blob" || true
  fi
  if [ ! -s "$blob" ]; then
    warn "Нет $blob — Fortnite-профиль может не стартовать без ACTIVE_GAME"
    return 1
  fi
  # вставить строку blob после первой строки NFQWS_BASE_ARGS="
  local tmp="/tmp/nfqws-fn-blob-$$.tmp"
  awk -v blobline="                 --blob=ACTIVE_GAME:@${blob}" '
    BEGIN { done=0 }
    {
      print
      if (!done && $0 ~ /^NFQWS_BASE_ARGS="/) {
        print blobline
        done=1
      }
    }
  ' "$conf" > "$tmp" && mv "$tmp" "$conf"
  info "Добавлен --blob=ACTIVE_GAME в NFQWS_BASE_ARGS"
  return 0
}

fortnite_remove_from_custom() {
  local conf="$1" tmp="/tmp/nfqws-fn-rm-$$.tmp"
  # Удаляет блок --name=Fortnite_UDP ... до следующего --new/--name= или закрытия CUSTOM
  awk '
    BEGIN { skip=0; in_custom=0; q=0 }
    function countq(s,   n,i,c) { n=0; for(i=1;i<=length(s);i++){c=substr(s,i,1); if(c=="\"") n++} return n }
    {
      line=$0
      if (line ~ /^[[:space:]]*NFQWS_ARGS_CUSTOM=/) {
        in_custom=1
        q = countq(line) % 2
        if (q==0 && line ~ /"/) { in_custom=0 }
        print line
        next
      }
      if (in_custom) {
        q = (q + countq(line)) % 2
        if (skip) {
          if (line ~ /^[[:space:]]*--name=/) { skip=0; print line; next }
          if (line ~ /^[[:space:]]*--new[[:space:]]*$/) { next }
          if (line ~ /^[[:space:]]*"[[:space:]]*$/ || line ~ /^"/) { skip=0; print line; in_custom=0; next }
          if (q==0 && line ~ /"/) { skip=0; print line; in_custom=0; next }
          next
        }
        if (line ~ /--name=[[:space:]]*Fortnite_UDP/ || line ~ /--name="Fortnite_UDP"/) {
          skip=1
          next
        }
        # убрать сиротский --new перед Fortnite если следующий блок был только Fortnite — обрабатывается выше
        print line
        if (q==0 && line ~ /"/) in_custom=0
        next
      }
      print line
    }
  ' "$conf" > "$tmp" || { rm -f "$tmp"; return 1; }
  # подчистить двойные --new подряд
  awk '
    BEGIN { prev_new=0 }
    {
      if ($0 ~ /^[[:space:]]*--new[[:space:]]*$/) {
        if (prev_new) next
        prev_new=1
        print
        next
      }
      prev_new=0
      print
    }
  ' "$tmp" > "${tmp}.2" && mv "${tmp}.2" "$conf"
  rm -f "$tmp"
  return 0
}

fortnite_enable() {
  local conf init_script
  conf=$(nfqws_conf_path 2)
  init_script=$(nfqws_init_path 2)
  if [ ! -f "$conf" ]; then
    error "Нет $conf — сначала установите nfqws2-keenetic"
    return 1
  fi
  if fortnite_is_enabled "$conf"; then
    info "Профиль Fortnite_UDP уже в конфиге"
  else
    backup_file "$conf" 2>/dev/null || true
    fortnite_ensure_ipset_file || return 1
    fortnite_ensure_active_game_blob "$conf" || true
    local strat="/tmp/nfqws-fn-prof-$$.txt"
    fortnite_profile_lines > "$strat"
    if ! inject_custom_strategy "$conf" "$strat"; then
      rm -f "$strat"
      return 1
    fi
    rm -f "$strat"
    info "Профиль Fortnite_UDP добавлен в NFQWS_ARGS_CUSTOM"
  fi
  if ! fortnite_ensure_udp_ports "$conf"; then
    error "Порты Fortnite не добавлены — профиль может быть в CUSTOM, но firewall не поднимется."
    warn "Снимите профиль: меню 2 → 90 → 2"
    return 1
  fi
  fortnite_ensure_ipset_file || true
  # list must exist even if empty-ish — nfqws2 fails on missing path
  [ -f "$FORTNITE_IPSET_PATH" ] || : > "$FORTNITE_IPSET_PATH"
  echo
  info "=== Проверка портов Fortnite ==="
  fortnite_check_ports "$conf"
  if [ -x "$init_script" ]; then
    service_restart "$init_script" 2>/dev/null || "$init_script" restart 2>/dev/null || true
    info "Сервис перезапущен"
  fi
  return 0
}

fortnite_disable() {
  local conf init_script
  conf=$(nfqws_conf_path 2)
  init_script=$(nfqws_init_path 2)
  if [ ! -f "$conf" ]; then
    error "Нет $conf"
    return 1
  fi
  if ! fortnite_is_enabled "$conf"; then
    info "Профиль Fortnite_UDP не найден — нечего удалять"
    return 0
  fi
  backup_file "$conf" 2>/dev/null || true
  fortnite_remove_from_custom "$conf" || return 1
  fortnite_strip_udp_ports "$conf"
  info "Профиль Fortnite_UDP удалён из NFQWS_ARGS_CUSTOM"
  info "$FORTNITE_IPSET_PATH оставлен (можно удалить вручную)"
  if [ -x "$init_script" ]; then
    service_restart "$init_script" 2>/dev/null || "$init_script" restart 2>/dev/null || true
    info "Сервис перезапущен"
  fi
  return 0
}

fortnite_check_ports() {
  local conf="$1" line val p ok=0 miss=0 slots=0
  [ -f "$conf" ] || conf=$(nfqws_conf_path 2)
  val=$(fortnite_get_udp_ports "$conf")
  slots=$(fortnite_multiport_slots "$val")
  info "UDP_PORTS=$val"
  info "Слотов multiport: $slots / 15 (лимит iptables; >15 → too many ports specified)"
  if [ "$slots" -gt 15 ] 2>/dev/null; then
    error "Превышен лимит multiport — NFQWS2 не установит firewall. Уберите лишние порты или 90→2."
  fi
  IFS=','
  for p in $FORTNITE_UDP_PORTS_CORE $FORTNITE_UDP_PORTS_EXTRA; do
    p=$(printf '%s' "$p" | tr -d ' ')
    [ -n "$p" ] || continue
    if printf ',%s,' "$val" | grep -qF ",${p},"; then
      printf '  %sOK%s  %s\n' "$GREEN" "$NC" "$p"
      ok=$((ok+1))
    else
      printf '  %sнет%s %s\n' "$RED" "$NC" "$p"
      miss=$((miss+1))
    fi
  done
  unset IFS
  if fortnite_is_enabled "$conf"; then
    info "Профиль Fortnite_UDP: включён"
  else
    warn "Профиль Fortnite_UDP: выключен"
  fi
  if [ -s "$FORTNITE_IPSET_PATH" ]; then
    info "ipset: $FORTNITE_IPSET_PATH ($(grep -cE '^[0-9]' "$FORTNITE_IPSET_PATH" 2>/dev/null || echo 0) CIDR)"
  else
    warn "ipset отсутствует или пуст: $FORTNITE_IPSET_PATH"
  fi
  if grep -qE -- '--blob=ACTIVE_GAME:' "$conf" 2>/dev/null; then
    info "blob ACTIVE_GAME: есть"
  else
    warn "blob ACTIVE_GAME: нет в конфиге"
  fi
  [ "$miss" -eq 0 ]
}

menu_fortnite_udp() {
  need_nfqws_installed || return 0
  if ! is_installed "nfqws2-keenetic"; then
    error "Fortnite UDP (ошибка #5) доступен только для nfqws2-keenetic"
    return 0
  fi
  local conf
  conf=$(nfqws_conf_path 2)
  echo
  info "Fortnite UDP — ошибка подключения #5 (способ 2: ipset)"
  info "Порты: $FORTNITE_UDP_PORTS_CONF"
  info "Список: strategies/lists/ipset_fortnite.list"
  if fortnite_is_enabled "$conf"; then
    info "Сейчас: профиль ВКЛЮЧЁН"
  else
    info "Сейчас: профиль выключен"
  fi
  echo
  echo "  1) Включить профиль Fortnite (добавить + порты + ipset)"
  echo "  2) Выключить профиль Fortnite"
  echo "  3) Проверить порты / ipset / blob"
  echo "  0) ${LBL_BACK_ITEM}"
  ask "${LBL_YOUR_CHOICE} [0]: "
  read_menu fn
  case "$fn" in
    1)
      confirm_yes "Добавить Fortnite_UDP в текущий nfqws2.conf?" || { info "Отменено."; return 0; }
      fortnite_enable || true
      ;;
    2)
      confirm_yes "Удалить Fortnite_UDP из конфига?" || { info "Отменено."; return 0; }
      fortnite_disable || true
      ;;
    3)
      fortnite_check_ports "$conf" || true
      ;;
    0|"") return 0 ;;
    *) warn "Неверный выбор." ;;
  esac
  return 0
}

menu_strategy() {
  need_nfqws_installed || return
  pick_nfqws_ver 0 || return

  local conf_dest current_id dir list i files f base num idx selected
  local cache_file has_cache
  conf_dest=$(nfqws_conf_path "$NFQWS_VER")
  current_id=$(detect_current_strategy "$conf_dest")
  [ -n "$current_id" ] && info "Текущая стратегия в конфиге: $current_id"

  dir="nfqws${NFQWS_VER}"
  echo
  info "Доступные стратегии ($dir):"
  list=$(list_strategies "$dir" || true)
  if [ -z "$list" ]; then
    warn "Не удалось получить список стратегий (сеть / GitHub)."
    warn "Пробуем зеркала CDN и offline-кэш; default — из nfqws или кэша."
  fi

  i=1
  files="default"
  cache_file=$(cache_strategy_path "$NFQWS_VER" "default")
  has_cache=0
  [ -f "$cache_file" ] && [ -s "$cache_file" ] && has_cache=1
  if [ -z "$current_id" ]; then
    printf "  %s%2d) default  (стандартная из репозитория nfqws)  <-- текущая?%s\n" "$GREEN$BOLD" "$i" "$NC"
  elif [ "$has_cache" -eq 1 ]; then
    printf "  %s%2d) default  (стандартная из репозитория nfqws)%s\n" "$CYAN" "$i" "$NC"
  else
    printf "  %2d) default  (стандартная из репозитория nfqws)\n" "$i"
  fi
  i=2

  # shellcheck disable=SC2086
  for f in $list; do
    base=$(echo "$f" | sed 's/\.conf$//' | tr '[:upper:]' '[:lower:]')
    cache_file=$(cache_strategy_path "$NFQWS_VER" "$f")
    has_cache=0
    [ -f "$cache_file" ] && [ -s "$cache_file" ] && has_cache=1
    # SIMPLE FAKE ALT ↔ simple_fake_alt (пробелы/подчёркивания не учитываем)
    if [ -n "$current_id" ] && [ "$(strategy_id_norm "$base")" = "$(strategy_id_norm "$current_id")" ]; then
      printf "  %s%2d) %s  <-- текущая%s\n" "$GREEN$BOLD" "$i" "$f" "$NC"
    elif [ "$has_cache" -eq 1 ]; then
      printf "  %s%2d) %s%s\n" "$CYAN" "$i" "$f" "$NC"
    else
      printf "  %2d) %s\n" "$i" "$f"
    fi
    files="$files $f"
    i=$((i + 1))
  done
  if [ "$NFQWS_VER" = "2" ]; then
    printf '  %s90) Fortnite UDP (ошибка #5, ipset)%s\n' "${YELLOW}${BOLD}" "$NC"
  fi
  printf '  %s99) Восстановление из backup%s\n' "${YELLOW}${BOLD}" "$NC"
  echo "   0) ${LBL_BACK_ITEM}"
  ask "${LBL_YOUR_CHOICE} [0]: "
  read -r num
  [ -z "$num" ] || [ "$num" = "0" ] && return

  if [ "$num" = "90" ]; then
    if [ "$NFQWS_VER" != "2" ]; then
      warn "Пункт 90 только для nfqws2"
      return
    fi
    menu_fortnite_udp
    return
  fi
  if [ "$num" = "99" ]; then
    restore_conf_from_backup "$NFQWS_VER"
    return
  fi

  idx=1
  selected=""
  for f in $files; do
    if [ "$idx" = "$num" ]; then
      selected="$f"
      break
    fi
    idx=$((idx + 1))
  done
  [ -z "$selected" ] && { warn "Неверный номер"; return; }

  apply_strategy "$NFQWS_VER" "$selected"
}

# ---------------------------------------------------------------------------
# 4. IPSet List
# ---------------------------------------------------------------------------
IPSET_FLOWSEAL_URL="https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/refs/heads/main/.service/ipset-service.txt"
# Стандартные списки из официальных пакетов nfqws
IPSET_NFQWS1_URL="https://raw.githubusercontent.com/nfqws/nfqws-keenetic/master/etc/nfqws/ipset.list"
IPSET_NFQWS2_URL="https://raw.githubusercontent.com/nfqws/nfqws2-keenetic/master/etc/nfqws2/lists/ipset.list"

# Санитизация hostlist/ipset: без #/; пустых, хвостовых пробелов и \r (CRLF).
# $1=src $2=dest → count. 0=ok, 1=пусто/ошибка.
_list_file_clean() {
  local src="$1" dest="$2"
  awk '!/^[[:space:]]*([#;]|$)/ {
    gsub(/[ \t\r]+$/, "")
    if ($0 != "") print
  }' "$src" > "$dest" 2>/dev/null || true
  count=$(wc -l < "$dest" 2>/dev/null | tr -d ' ')
  [ -n "$count" ] && [ "$count" != "0" ]
}

# Скачать URL → tmp (очищенный in-place). Выставляет count. 0=ok, 1=ошибка.
_ipset_fetch_clean() {
  local url="$1" tmp="$2"
  info "URL: $url"
  if ! download_file "$url" "$tmp"; then
    error "Не удалось скачать список."
    return 1
  fi
  if ! _list_file_clean "$tmp" "${tmp}.clean"; then
    error "Скачанный файл пуст или не содержит записей."
    rm -f "$tmp" "${tmp}.clean"
    return 1
  fi
  mv -f "${tmp}.clean" "$tmp"
  info "Записей в списке: $count"
  return 0
}

update_ipset_list() {
  need_nfqws_installed || return

  local choice tmp count src_label
  tmp="/tmp/nfqws-ipset-$$.txt"

  echo
  printf '%s\n' "${RED}${BOLD}${LBL_IPSET_WARN1}${NC}"
  printf '%s\n' "${RED}${LBL_IPSET_WARN2}${NC}"
  printf '%s\n' "${RED}${LBL_IPSET_WARN3}${NC}"
  printf '%s\n' "${RED}${LBL_IPSET_WARN4}${NC}"
  echo
  echo "  1) ${LBL_IPSET_OPT1}"
  echo "  2) ${LBL_IPSET_OPT2}"
  echo "  0) ${LBL_BACK_ITEM}"
  ask "${LBL_YOUR_CHOICE} [0]: "
  read -r choice
  case "$choice" in
    1) ;;
    2) ;;
    0|"") return 0 ;;
    *) warn "${LBL_INVALID}"; return 1 ;;
  esac

  pick_nfqws_ver 1 || return

  write_ipset() {
    local dest="$1" dir
    dir=$(dirname "$dest")
    mkdir -p "$dir"
    backup_file "$dest"
    cp "$tmp" "$dest"
    info "Записано: $dest ($count строк)"
  }

  apply_and_restart() {
    case "$NFQWS_VER" in
      1)
        write_ipset "/opt/etc/nfqws/ipset.list"
        service_restart /opt/etc/init.d/S51nfqws
        info "Сервис nfqws перезапущен."
        ;;
      2)
        write_ipset "/opt/etc/nfqws2/lists/ipset.list"
        service_restart /opt/etc/init.d/S51nfqws2
        info "Сервис nfqws2 перезапущен."
        ;;
      both)
        write_ipset "/opt/etc/nfqws/ipset.list"
        write_ipset "/opt/etc/nfqws2/lists/ipset.list"
        service_restart /opt/etc/init.d/S51nfqws
        service_restart /opt/etc/init.d/S51nfqws2
        info "Сервисы перезапущены."
        ;;
    esac
  }

  if [ "$choice" = "1" ]; then
    src_label="Flowseal/zapret-discord-youtube"
    info "Скачивание IPSet с $src_label ..."
    if ! _ipset_fetch_clean "$IPSET_FLOWSEAL_URL" "$tmp"; then
      rm -f "$tmp"
      return 1
    fi
    apply_and_restart
    rm -f "$tmp"
    return 0
  fi

  # choice=2 — стандартный ipset из репозитория пакета
  src_label="из репозитория nfqws-keenetic/nfqws2-keenetic"
  info "Скачивание стандартного IPSet ($src_label) ..."

  case "$NFQWS_VER" in
    1)
      if ! _ipset_fetch_clean "$IPSET_NFQWS1_URL" "$tmp"; then
        rm -f "$tmp"
        return 1
      fi
      write_ipset "/opt/etc/nfqws/ipset.list"
      service_restart /opt/etc/init.d/S51nfqws
      info "Сервис nfqws перезапущен."
      ;;
    2)
      if ! _ipset_fetch_clean "$IPSET_NFQWS2_URL" "$tmp"; then
        rm -f "$tmp"
        return 1
      fi
      write_ipset "/opt/etc/nfqws2/lists/ipset.list"
      service_restart /opt/etc/init.d/S51nfqws2
      info "Сервис nfqws2 перезапущен."
      ;;
    both)
      # v1
      if ! _ipset_fetch_clean "$IPSET_NFQWS1_URL" "$tmp"; then
        rm -f "$tmp"
        return 1
      fi
      write_ipset "/opt/etc/nfqws/ipset.list"
      # v2
      if ! _ipset_fetch_clean "$IPSET_NFQWS2_URL" "$tmp"; then
        rm -f "$tmp"
        return 1
      fi
      write_ipset "/opt/etc/nfqws2/lists/ipset.list"
      service_restart /opt/etc/init.d/S51nfqws
      service_restart /opt/etc/init.d/S51nfqws2
      info "Сервисы перезапущены."
      ;;
  esac
  rm -f "$tmp"
}

# ---------------------------------------------------------------------------
# 5. rkn.list (zapret4rocket) → lists + MODE_LIST (nfqws v1 / nfqws2)
# ---------------------------------------------------------------------------
RKN_LIST_URL="https://raw.githubusercontent.com/IndeecFOX/zapret4rocket/master/extra_strats/TCP/RKN/List.txt"
# Зеркало (как в zapret4rocket/z4r) — если GitHub raw режется DPI
RKN_LIST_MIRROR_URL="http://mizulina.shit.vc:666/IndeecFOX/zapret4rocket/master/extra_strats/TCP/RKN/List.txt"

# Аргумент --hostlist=.../rkn.list для указанной версии nfqws
rkn_hostlist_arg() {
  case "$1" in
    1) echo "--hostlist=/opt/etc/nfqws/rkn.list" ;;
    2) echo "--hostlist=/opt/etc/nfqws2/lists/rkn.list" ;;
    *) return 1 ;;
  esac
}

# --hostlist-exclude=.../rkn.list для IP-профилей в CUSTOM
rkn_hostlist_exclude_arg() {
  case "$1" in
    1) echo "--hostlist-exclude=/opt/etc/nfqws/rkn.list" ;;
    2) echo "--hostlist-exclude=/opt/etc/nfqws2/lists/rkn.list" ;;
    *) return 1 ;;
  esac
}

# Путь к rkn.list для версии
rkn_list_path() {
  case "$1" in
    1) echo "/opt/etc/nfqws/rkn.list" ;;
    2) echo "/opt/etc/nfqws2/lists/rkn.list" ;;
    *) return 1 ;;
  esac
}

# Есть ли в конфиге привязка rkn.list (MODE_LIST --hostlist)
conf_has_rkn_hostlist() {
  local conf="$1" ver="$2" arg
  arg=$(rkn_hostlist_arg "$ver") || return 1
  [ -f "$conf" ] || return 1
  grep -qF -- "$arg" "$conf" 2>/dev/null
}

# Вставить --hostlist=.../rkn.list в MODE_LIST конфига (идемпотентно).
# Возвращает 0 если уже было / успешно добавлено, 1 при ошибке.
# $1=ver  $2=conf (опционально; по умолчанию nfqws_conf_path)
# $3=1 — не делать backup (уже сделан, напр. в apply_strategy)
inject_rkn_into_mode_list() {
  local ver="$1" conf="${2:-}" skip_backup="${3:-0}"
  local hostlist_arg exclude_arg user_list tmp_conf
  local mode_ok=0

  hostlist_arg=$(rkn_hostlist_arg "$ver") || return 1
  exclude_arg=$(rkn_hostlist_exclude_arg "$ver") || return 1
  [ -z "$conf" ] && conf=$(nfqws_conf_path "$ver")
  [ -f "$conf" ] || { warn "Конфиг не найден: $conf — rkn не привязан."; return 1; }

  case "$ver" in
    1) user_list="/opt/etc/nfqws/user.list" ;;
    2) user_list="/opt/etc/nfqws2/lists/user.list" ;;
    *) return 1 ;;
  esac

  # --- 1) MODE_LIST: --hostlist=.../rkn.list ---
  if grep -qF -- "$hostlist_arg" "$conf" 2>/dev/null; then
    info "MODE_LIST уже содержит $hostlist_arg"
    mode_ok=1
  elif grep -qE '^[[:space:]]*MODE_LIST=' "$conf" 2>/dev/null; then
    [ "$skip_backup" = "1" ] || { backup_file "$conf"; skip_backup=1; }
    tmp_conf="/tmp/nfqws-mode-$$.conf"
    awk -v arg="$hostlist_arg" '
      BEGIN { done=0 }
      /^[[:space:]]*MODE_LIST=/ && !done {
        line=$0
        sub(/\r$/, "", line)
        if (match(line, /^[[:space:]]*MODE_LIST="/)) {
          prefix = substr(line, 1, RSTART+RLENGTH-1)
          rest = substr(line, RSTART+RLENGTH)
          if (match(rest, /"/)) {
            content = substr(rest, 1, RSTART-1)
            gsub(/[ \t]+$/, "", content)
            if (content == "")
              print prefix arg "\""
            else
              print prefix content " " arg "\""
          } else {
            print line " " arg
          }
        } else {
          print line " " arg
        }
        done=1
        next
      }
      { print }
    ' "$conf" > "$tmp_conf" && mv "$tmp_conf" "$conf"
    if grep -qF -- "$hostlist_arg" "$conf" 2>/dev/null; then
      info "В MODE_LIST добавлено: $hostlist_arg"
      mode_ok=1
    else
      warn "Не удалось изменить MODE_LIST — добавьте вручную: $hostlist_arg"
      rm -f "$tmp_conf"
    fi
  else
    [ "$skip_backup" = "1" ] || { backup_file "$conf"; skip_backup=1; }
    printf '\nMODE_LIST="--hostlist=%s %s"\n' "$user_list" "$hostlist_arg" >> "$conf"
    info "Создан MODE_LIST с user.list и rkn.list"
    mode_ok=1
  fi

  # --- 2) CUSTOM: --hostlist-exclude=.../rkn.list перед --ipset=.../ipset.list ---
  # Только внутри NFQWS_ARGS_CUSTOM; не трогаем NFQWS_ARGS_IPSET и комментарии.
  # Один exclude на профиль (между --new). Идемпотентно.
  tmp_conf="/tmp/nfqws-rkn-ex-$$.conf"
  awk -v rkn_ex="$exclude_arg" '
    BEGIN { in_custom=0; profile_has_rkn=0; qopen=0 }
    {
      line=$0
      sub(/\r$/, "", line)

      # комментарии — без изменений (иначе «голый» exclude рядом с # --ipset)
      if (line ~ /^[[:space:]]*#/) { print line; next }

      # вход в CUSTOM
      if (line ~ /^[[:space:]]*NFQWS_ARGS_CUSTOM=/) {
        in_custom=1
        profile_has_rkn=0
        qopen=0
      }

      # выход: top-level assignment вне CUSTOM (после закрытия кавычек)
      if (in_custom && qopen==0 && line ~ /^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=/ && line !~ /^[[:space:]]*NFQWS_ARGS_CUSTOM=/) {
        in_custom=0
      }

      if (in_custom) {
        # подсчёт кавычек для multiline "..."
        n = split(line, _a, "\"") - 1
        for (i = 1; i <= n; i++) qopen = 1 - qopen

        if (line ~ /(^|[[:space:]])--new([[:space:]]|$)/) profile_has_rkn=0
        if (index(line, rkn_ex) > 0) profile_has_rkn=1

        is_ipset = (line ~ /--ipset=\/[^[:space:]"]*\/ipset\.list/ || line ~ /--ipset=\/opt\/etc\/nfqws\/ipset\.list/)
        if (is_ipset && line !~ /ipset-exclude/ && line !~ /ipset_exclude/ && !profile_has_rkn) {
          indent = line
          sub(/[^ \t].*/, "", indent)
          if (indent == "") indent = "                   "
          print indent rkn_ex
          profile_has_rkn = 1
        }
        if (qopen == 0 && line !~ /^[[:space:]]*NFQWS_ARGS_CUSTOM="/) {
          # кавычка CUSTOM закрыта на этой строке
          in_custom = 0
        }
        if (qopen == 0 && line ~ /^[[:space:]]*NFQWS_ARGS_CUSTOM=".*".*$/) {
          in_custom = 0
        }
      }

      print line
    }
  ' "$conf" > "$tmp_conf"

  if cmp -s "$conf" "$tmp_conf" 2>/dev/null; then
    if grep -qF -- "$exclude_arg" "$conf" 2>/dev/null; then
      info "CUSTOM уже содержит $exclude_arg"
    else
      info "CUSTOM: нет IP-профилей (--ipset=.../ipset.list) для exclude (пропуск)"
    fi
    rm -f "$tmp_conf"
  else
    [ "$skip_backup" = "1" ] || backup_file "$conf"
    mv "$tmp_conf" "$conf"
    info "В CUSTOM добавлен $exclude_arg (IP-профили)"
  fi

  [ "$mode_ok" -eq 1 ] || return 1
  return 0
}


update_rkn_list() {
  need_nfqws_installed || return
  pick_nfqws_ver 1 || return

  local tmp="/tmp/nfqws-rkn-$$.txt" count
  local skip_download=0

  # Проверяем существующие файлы (любая из выбранных версий)
  local check_dest=""
  case "$NFQWS_VER" in
    1)   check_dest="/opt/etc/nfqws/rkn.list" ;;
    2)   check_dest="/opt/etc/nfqws2/lists/rkn.list" ;;
    both) check_dest="/opt/etc/nfqws2/lists/rkn.list"
          [ -f "/opt/etc/nfqws/rkn.list" ] && check_dest="/opt/etc/nfqws/rkn.list"
          ;;
  esac

  if [ -n "$check_dest" ] && [ -f "$check_dest" ]; then
    # Не считаем 125k строк через grep — на роутере это долго.
    # Размер в КБ (мгновенно); точный count — только после скачивания.
    local existing_kb
    existing_kb=$(wc -c < "$check_dest" 2>/dev/null | tr -d ' ')
    if [ -n "$existing_kb" ] && [ "$existing_kb" -gt 0 ] 2>/dev/null; then
      existing_kb=$((existing_kb / 1024))
    else
      existing_kb="?"
    fi
    info "Файл уже существует: $check_dest (${existing_kb} КБ)"
    if ! confirm_no "Обновить rkn.list?"; then
      info "Обновление списка пропущено."
      skip_download=1
    fi
  fi

  if [ "$skip_download" -eq 0 ]; then
    info "Скачивание rkn.list (zapret4rocket, ~2 МБ) ..."
    # Сначала GitHub raw; зеркала — если raw недоступен (DPI)
    local _old_max="$CURL_MAX_TIME" _old_wget="$WGET_TIMEOUT" _ok=0 _u
    CURL_MAX_TIME="${CURL_MAX_TIME_LARGE:-180}"
    WGET_TIMEOUT="$CURL_MAX_TIME"
    for _u in \
      "$RKN_LIST_URL" \
      "https://cdn.jsdelivr.net/gh/IndeecFOX/zapret4rocket@master/extra_strats/TCP/RKN/List.txt" \
      "https://fastly.jsdelivr.net/gh/IndeecFOX/zapret4rocket@master/extra_strats/TCP/RKN/List.txt" \
      "https://ghproxy.net/https://raw.githubusercontent.com/IndeecFOX/zapret4rocket/master/extra_strats/TCP/RKN/List.txt" \
      "$RKN_LIST_MIRROR_URL"
    do
      [ -n "$_u" ] || continue
      info "URL: $_u"
      if download_file_progress "$_u" "$tmp"; then
        # sanity: rkn.list должен быть заметного размера (>100 КБ)
        local _sz
        _sz=$(wc -c < "$tmp" 2>/dev/null | tr -d ' ')
        if [ -n "$_sz" ] && [ "$_sz" -gt 100000 ] 2>/dev/null; then
          info "Получено: $((_sz / 1024)) КБ"
          _ok=1
          break
        fi
        warn "Скачано слишком мало байт ($_sz) — пробуем следующий источник..."
        rm -f "$tmp"
      else
        warn "Не удалось с этого URL — следующий источник..."
      fi
    done
    CURL_MAX_TIME="$_old_max"
    WGET_TIMEOUT="$_old_wget"
    if [ "$_ok" -ne 1 ]; then
      error "Не удалось скачать rkn.list (все источники недоступны или таймаут)."
      rm -f "$tmp"
      return 1
    fi

    if ! _list_file_clean "$tmp" "${tmp}.clean"; then
      error "Скачанный файл пуст или не содержит записей."
      rm -f "$tmp" "${tmp}.clean"
      return 1
    fi
    mv -f "${tmp}.clean" "$tmp"
    info "Записей в списке: $count"
  fi

  # Применить к выбранной версии (или обеим)
  apply_rkn_for_ver() {
    local ver="$1"
    local dest init_script conf need_restart=0 had_rkn=0

    dest=$(rkn_list_path "$ver") || return 1
    init_script=$(nfqws_init_path "$ver")
    conf=$(nfqws_conf_path "$ver")

    if [ "$skip_download" -eq 0 ]; then
      mkdir -p "$(dirname "$dest")"
      cp "$tmp" "$dest"
      info "Записано: $dest ($count строк)"
      need_restart=1
    fi

    # Была ли привязка до inject (чтобы не перезапускать зря)
    conf_has_rkn_hostlist "$conf" "$ver" && had_rkn=1

    inject_rkn_into_mode_list "$ver" "$conf" || true

    # Перезапуск: обновили файл списка ИЛИ только что добавили в MODE_LIST
    if [ "$need_restart" -eq 1 ] || [ "$had_rkn" -eq 0 ]; then
      # had_rkn=0 → inject мог добавить (или conf отсутствовал) → restart
      if [ "$had_rkn" -eq 0 ] && conf_has_rkn_hostlist "$conf" "$ver"; then
        need_restart=1
      fi
    fi

    if [ "$need_restart" -eq 1 ]; then
      service_restart "$init_script"
      info "Сервис перезапущен ($init_script)."
    else
      info "Изменений нет — перезапуск сервиса не требуется (v$ver)."
    fi
  }

  case "$NFQWS_VER" in
    1)   apply_rkn_for_ver 1 ;;
    2)   apply_rkn_for_ver 2 ;;
    both)
      apply_rkn_for_ver 1
      apply_rkn_for_ver 2
      ;;
  esac

  rm -f "$tmp"
}

# ---------------------------------------------------------------------------
# 6. DoT/DoH bypass strategy в NFQWS_ARGS_CUSTOM
# Стратегии: strategies/dns_filter_nfqws1 | strategies/dns_filter_nfqws2
# ---------------------------------------------------------------------------

# Fallback, если скачивание с GitHub недоступно (формат nfqws2 / lua)
DOT_DOH_STRATEGY_NFQWS2='#DNS
--filter-tcp=443,853
--filter-l7=http,tls
--hostlist-domains=dns.iij.jp,dot.sb,dns.sb,doh.sb,dns.google,dot.pub,doh.pub,controld.com,opendns.com,anycast.censurfridns.dk,dns.alidns.com,libredns.gr,cloudflare-dns.com,one.one.one.one,opennameserver.org,cleanbrowsing.org,dns.adguard-dns.com,dns.comss.one,xbox-dns.ru,dns.malw.link,geohide.ru,dns.nextdns.io,dns10.quad9.net,dns.astracat.network,dns.bezmezhau.com,dns.dns-ai.ru,dns.mafioznik.xyz,free.shecan.ir
--out-range=-d10
--payload=tls_client_hello,http_req
--lua-desync=multisplit:pos=1,host+2,midsld+2,endsld-2:seqovl=4:tcp_ts_up
--lua-desync=fake:blob=tls_clienthello:tcp_md5:tcp_seq=10000:tls_mod=rnd,dupsid,sni=ozon.ru:repeats=3
--new
--filter-tcp=443,853
--filter-l7=http,tls
--ipset-ip=104.16.248.249,104.16.249.249,91.239.100.100,89.233.43.71,8.8.8.8,8.8.4.4,1.12.12.12,120.53.53.53,208.67.222.222,208.67.220.220,223.5.5.5,223.6.6.6,116.202.176.26,1.1.1.1,1.0.0.1,1.1.1.2,1.0.0.2,1.1.1.3,1.0.0.3,217.160.70.42,213.202.211.221,81.169.136.222,185.181.61.24,185.228.168.9,185.228.169.9,94.140.14.14,94.140.15.15,94.140.14.140,94.140.14.141,94.140.14.15,94.140.15.16,45.90.28.94,45.90.30.94,76.76.2.11,76.76.10.11,9.9.9.9,9.9.9.10,149.112.112.112,185.222.222.222,45.11.45.11,172.104.93.80
--out-range=-d10
--payload=tls_client_hello,http_req
--lua-desync=multisplit:pos=1,27:seqovl=4:tcp_ts_up
--lua-desync=fake:blob=tls_clienthello:tcp_md5:tcp_seq=10000:tls_mod=rnd,dupsid,sni=ozon.ru:repeats=3
--new
--filter-udp=443,853
--filter-l7=quic
--hostlist-domains=cloudflare-dns.com,dns.adguard-dns.com,dns.nextdns.io,nextdns.io,dns.google,controld.com
--payload=quic_initial
--lua-desync=send:ipfrag:ipfrag_pos_udp=88'

# Fallback для nfqws1 (классический dpi-desync)
DOT_DOH_STRATEGY_NFQWS1='#DNS
--filter-tcp=443,853 --filter-l7=http,tls --hostlist-domains=dns.iij.jp,dot.sb,dns.sb,doh.sb,dns.google,dot.pub,doh.pub,controld.com,opendns.com,anycast.censurfridns.dk,dns.alidns.com,libredns.gr,cloudflare-dns.com,one.one.one.one,opennameserver.org,cleanbrowsing.org,dns.adguard-dns.com,dns.comss.one,xbox-dns.ru,dns.malw.link,geohide.ru,dns.nextdns.io,dns10.quad9.net,dns.astracat.network,dns.bezmezhau.com,dns.dns-ai.ru,dns.mafioznik.xyz,free.shecan.ir --dpi-desync=fake,multisplit --dpi-desync-split-pos=1,host+2,midsld+2,endsld-2 --dpi-desync-split-seqovl=4 --dpi-desync-fooling=md5sig --dpi-desync-fake-tls=/opt/etc/nfqws/tls_clienthello.bin --dpi-desync-fake-tls-mod=rnd,dupsid,sni=ozon.ru --dpi-desync-repeats=3
--new
--filter-tcp=443,853 --filter-l7=http,tls --ipset-ip=104.16.248.249,104.16.249.249,91.239.100.100,89.233.43.71,8.8.8.8,8.8.4.4,1.12.12.12,120.53.53.120,208.67.222.222,208.67.220.220,223.5.5.5,223.6.6.6,116.202.176.26,1.1.1.1,1.0.0.1,1.1.1.2,1.0.0.2,1.1.1.3,1.0.0.3,217.160.70.42,213.202.211.221,81.169.136.222,185.181.61.24,185.228.168.9,185.228.169.9,94.140.14.14,94.140.15.15,94.140.14.140,94.140.14.141,94.140.14.15,94.140.15.16,45.90.28.94,45.90.30.94,76.76.2.11,76.76.10.11,9.9.9.9,9.9.9.10,149.112.112.112,185.222.222.222,45.11.45.11,172.104.93.80 --dpi-desync=fake,multisplit --dpi-desync-split-pos=1,27 --dpi-desync-split-seqovl=4 --dpi-desync-fooling=md5sig --dpi-desync-fake-tls=/opt/etc/nfqws/tls_clienthello.bin --dpi-desync-fake-tls-mod=rnd,dupsid,sni=ozon.ru --dpi-desync-repeats=3
--new
--filter-udp=443,853 --filter-l7=quic --hostlist-domains=cloudflare-dns.com,dns.adguard-dns.com,dns.nextdns.io,nextdns.io,dns.google,controld.com --dpi-desync=ipfrag2 --dpi-desync-ipfrag-pos-udp=88'

ensure_port_in_var() {
  local conf_file="$1" var="$2" port="$3" line val new_val
  line=$(grep -E "^${var}=" "$conf_file" 2>/dev/null | head -1)
  if [ -z "$line" ]; then
    printf '%s=%s\n' "$var" "$port" >> "$conf_file"
    info "${var}: создано со значением $port"
    return 0
  fi
  val=${line#${var}=}
  val=$(echo "$val" | tr -d '"' | tr -d "'")
  if echo ",$val," | grep -qE ",${port},"; then
    info "${var}: порт $port уже есть ($val)"
    return 0
  fi
  if [ -z "$val" ]; then new_val="$port"; else new_val="${val},${port}"; fi
  sed -i "s|^${var}=.*|${var}=${new_val}|" "$conf_file"
  info "${var}: добавлен порт $port → ${new_val}"
}

# Загрузить стратегию dns_filter для ver=1|2 в strat_tmp; return 0 при успехе
load_dot_doh_strategy() {
  local ver="$1" dest="$2"
  local url="${RAW_BASE}/strategies/dns_filter_nfqws${ver}"
  local tmp="/tmp/dns_filter_nfqws${ver}-$$.txt"

  rm -f "$tmp"
  if download_file "$url" "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    # убрать CRLF и пустые ведущие строки
    tr -d '\r' < "$tmp" | sed '/^[[:space:]]*$/d' > "$dest"
    rm -f "$tmp"
    # маркер #DNS в начало, если его нет
    if ! grep -qE '^[[:space:]]*#DNS' "$dest" 2>/dev/null; then
      { printf '%s\n' '#DNS'; cat "$dest"; } > "${dest}.n" && mv "${dest}.n" "$dest"
    fi
    info "Стратегия dns_filter_nfqws${ver} скачана с GitHub."
    return 0
  fi
  rm -f "$tmp"

  warn "Не удалось скачать dns_filter_nfqws${ver} — используем встроенный fallback."
  if [ "$ver" = "1" ]; then
    printf '%s\n' "$DOT_DOH_STRATEGY_NFQWS1" > "$dest"
  else
    printf '%s\n' "$DOT_DOH_STRATEGY_NFQWS2" > "$dest"
  fi
  return 0
}

# Вставить содержимое strat_tmp в NFQWS_ARGS_CUSTOM конфига conf
inject_custom_strategy() {
  local conf="$1" strat_tmp="$2"
  local tmp="/tmp/nfqws-conf-dot-$$.tmp"
  local found=0 in_block=0 has_content=0

  : > "$tmp"
  while IFS= read -r line || [ -n "$line" ]; do
    if [ "$in_block" -eq 0 ]; then
      case "$line" in
        NFQWS_ARGS_CUSTOM=\"\")
          found=1
          printf 'NFQWS_ARGS_CUSTOM="\n' >> "$tmp"
          cat "$strat_tmp" >> "$tmp"
          printf '"\n' >> "$tmp"
          ;;
        NFQWS_ARGS_CUSTOM=\")
          found=1; in_block=1
          printf '%s\n' "$line" >> "$tmp"
          ;;
        NFQWS_ARGS_CUSTOM=\"*\")
          found=1
          local body
          body=${line#NFQWS_ARGS_CUSTOM=\"}
          body=${body%\"}
          printf 'NFQWS_ARGS_CUSTOM="\n' >> "$tmp"
          if [ -n "$(echo "$body" | tr -d '[:space:]')" ]; then
            printf '%s\n' "$body" >> "$tmp"
            printf -- '--new\n' >> "$tmp"
          fi
          cat "$strat_tmp" >> "$tmp"
          printf '"\n' >> "$tmp"
          ;;
        NFQWS_ARGS_CUSTOM=\"*)
          found=1; in_block=1; has_content=1
          printf '%s\n' "$line" >> "$tmp"
          ;;
        *)
          printf '%s\n' "$line" >> "$tmp"
          ;;
      esac
    else
      case "$line" in
        \"|[[:space:]]*\")
          [ "$has_content" -eq 1 ] && printf -- '--new\n' >> "$tmp"
          cat "$strat_tmp" >> "$tmp"
          printf '%s\n' "$line" >> "$tmp"
          in_block=0
          ;;
        *\")
          local body
          body=${line%\"}
          if [ -n "$(echo "$body" | tr -d '[:space:]\\')" ]; then
            printf '%s\n' "$body" >> "$tmp"
            has_content=1
          fi
          [ "$has_content" -eq 1 ] && printf -- '--new\n' >> "$tmp"
          cat "$strat_tmp" >> "$tmp"
          printf '"\n' >> "$tmp"
          in_block=0
          ;;
        *)
          if [ -n "$(echo "$line" | tr -d '[:space:]\\')" ]; then
            has_content=1
          fi
          printf '%s\n' "$line" >> "$tmp"
          ;;
      esac
    fi
  done < "$conf"

  if [ "$found" -eq 0 ]; then
    printf '\nNFQWS_ARGS_CUSTOM="\n' >> "$tmp"
    cat "$strat_tmp" >> "$tmp"
    printf '"\n' >> "$tmp"
  fi

  if [ "$in_block" -eq 1 ]; then
    error "Не найдена закрывающая кавычка NFQWS_ARGS_CUSTOM — конфиг не изменён."
    rm -f "$tmp"
    return 1
  fi

  mv "$tmp" "$conf"
  return 0
}

apply_dot_doh_for_ver() {
  local ver="$1"
  local conf init_script strat_tmp svc_name

  conf=$(nfqws_conf_path "$ver")
  init_script=$(nfqws_init_path "$ver")
  if [ "$ver" = "1" ]; then
    svc_name="nfqws"
  else
    svc_name="nfqws2"
  fi

  if [ ! -f "$conf" ]; then
    error "Конфиг $conf не найден."
    return 1
  fi

  if grep -qE '#DNS|dot\.pub,doh\.pub|dns\.iij\.jp|xbox-dns\.ru' "$conf" 2>/dev/null; then
    warn "Похоже, стратегия DoT/DoH уже присутствует в конфиге (nfqws${ver})."
    confirm_no "Добавить повторно?" || { info "Пропуск nfqws${ver}."; return 0; }
  fi

  backup_file "$conf"

  strat_tmp="/tmp/nfqws${ver}-dot-$$.txt"
  load_dot_doh_strategy "$ver" "$strat_tmp" || {
    rm -f "$strat_tmp"
    return 1
  }

  if ! inject_custom_strategy "$conf" "$strat_tmp"; then
    rm -f "$strat_tmp"
    return 1
  fi
  rm -f "$strat_tmp"

  info "Стратегия DoT/DoH (dns_filter_nfqws${ver}) добавлена в NFQWS_ARGS_CUSTOM."

  echo
  info "=== Проверка портов 853 (DoT) [nfqws${ver}] ==="
  ensure_port_in_var "$conf" "TCP_PORTS" "853"
  ensure_port_in_var "$conf" "UDP_PORTS" "853"
  service_restart "$init_script"
  info "Сервис $svc_name перезапущен."
  return 0
}

menu_dot_doh() {
  # refresh — кэш мог устареть; return 0 — set -e не должен выкидывать из меню
  refresh_opkg_cache
  local has1=0 has2=0
  is_installed "nfqws-keenetic"  && has1=1
  is_installed "nfqws2-keenetic" && has2=1

  if [ "$has1" -eq 0 ] && [ "$has2" -eq 0 ]; then
    error "Пункт доступен при установленном nfqws-keenetic и/или nfqws2-keenetic."
    return 0
  fi

  echo
  info "Стратегии: dns_filter_nfqws1 / dns_filter_nfqws2"
  info "  https://github.com/rndnaame/nfqws-menu/blob/main/strategies/dns_filter_nfqws1"
  info "  https://github.com/rndnaame/nfqws-menu/blob/main/strategies/dns_filter_nfqws2"
  echo

  if [ "$has1" -eq 1 ] && [ "$has2" -eq 1 ]; then
    echo "Установлены обе версии."
    echo "  1) nfqws-keenetic  (v1) — dns_filter_nfqws1"
    echo "  2) nfqws2-keenetic (v2) — dns_filter_nfqws2"
    echo "  a) Обе"
    ask "${LBL_YOUR_CHOICE} [0 = отмена]: "
    read_menu c
    case "$c" in
      1)
        confirm_yes "Добавить стратегию обхода DoT/DoH в NFQWS_ARGS_CUSTOM (nfqws1)?" || { info "Отменено."; return 0; }
        apply_dot_doh_for_ver 1 || true
        ;;
      2)
        confirm_yes "Добавить стратегию обхода DoT/DoH в NFQWS_ARGS_CUSTOM (nfqws2)?" || { info "Отменено."; return 0; }
        apply_dot_doh_for_ver 2 || true
        ;;
      a|A|а|А)
        confirm_yes "Добавить стратегию обхода DoT/DoH в оба конфига?" || { info "Отменено."; return 0; }
        apply_dot_doh_for_ver 1 || true
        apply_dot_doh_for_ver 2 || true
        ;;
      *) info "Отменено."; return 0 ;;
    esac
  elif [ "$has1" -eq 1 ]; then
    confirm_yes "Добавить в NFQWS_ARGS_CUSTOM стратегию обхода блокировки DoT/DoH (nfqws1)?" || {
      info "Отменено."; return 0
    }
    apply_dot_doh_for_ver 1 || true
  else
    confirm_yes "Добавить в NFQWS_ARGS_CUSTOM стратегию обхода блокировки DoT/DoH (nfqws2)?" || {
      info "Отменено."; return 0
    }
    apply_dot_doh_for_ver 2 || true
  fi
  return 0
}

# ---------------------------------------------------------------------------
# 9. Управление DoT/DoH через ndmc
# ---------------------------------------------------------------------------
show_dns_servers() {
  if ! command -v ndmc >/dev/null 2>&1; then
    error "ndmc не найден. Функция доступна только на Keenetic/Netcraze OS."
    return 1
  fi

  ndmc_cli "show dns-proxy" 2>/dev/null | awk -v c_reset="$NC" \
    -v c_bold="$BOLD" -v c_cyan="$CYAN" -v c_green="$GREEN" \
    -v c_yellow="$YELLOW" -v c_magenta="$MAGENTA" -v c_dim="$DIM" '
    BEGIN {
      dot_gen_cnt = 0; doh_gen_cnt = 0; dom_cnt = 0; dot_c = 0; doh_c = 0
      scope = 0; in_filters = 0
    }
    /proxy-name:/ {
      if ($0 ~ /System/) { scope = 1 }
      else if (scope == 1) { scope = 2 }
      next
    }
    scope != 1 { next }
    /^[ \t]*proxy-tls-filters:/ || /^[ \t]*proxy-https-filters:/ {
      if (in_dot && addr != "") commit_dot()
      if (in_doh && uri != "") commit_doh()
      in_filters = 1; in_dot = 0; in_doh = 0
      addr = ""; sni = ""; uri = ""; domain = ""; reading_uri = 0
      next
    }
    /^[ \t]*proxy-tls:/ || /^[ \t]*proxy-https:/ {
      if (in_dot && addr != "") commit_dot()
      if (in_doh && uri != "") commit_doh()
      in_filters = 0; in_dot = 0; in_doh = 0
      addr = ""; sni = ""; uri = ""; domain = ""; reading_uri = 0
      next
    }
    /^[ \t]*server-tls:[ \t]*$/ {
      if (in_filters) next
      if (in_dot && addr != "") commit_dot()
      in_dot = 1; in_doh = 0; reading_uri = 0
      addr = ""; sni = ""; domain = ""; next
    }
    /^[ \t]*server-https:[ \t]*$/ {
      if (in_filters) next
      if (in_dot && addr != "") commit_dot()
      if (in_doh && uri != "") commit_doh()
      in_doh = 1; in_dot = 0; reading_uri = 0
      addr = ""; sni = ""; uri = ""; domain = ""; next
    }
    in_dot && $1 ~ /^address:$/ { addr = $2; next }
    in_dot && $1 ~ /^port:$/    { if ($2 != "" && $2 != "853") addr = addr ":" $2; next }
    in_dot && $1 ~ /^sni:$/     { sni = $2; next }
    in_dot && $1 ~ /^domain:$/  { domain = $2; next }
    in_doh && $1 ~ /^uri:$/     { reading_uri = 1; uri = $2; next }
    in_doh && reading_uri && ($1 ~ /^(format|spki|interface|domain):$/) { reading_uri = 0 }
    in_doh && reading_uri { uri = uri $1; next }
    in_doh && $1 ~ /^domain:$/  { domain = $2; reading_uri = 0; next }
    END {
      if (in_dot && addr != "") commit_dot()
      if (in_doh && uri != "") commit_doh()
      print c_cyan "┌────────────────────────────────────────────────────────┐" c_reset
      print c_cyan "│" c_bold "          УПРАВЛЕНИЕ DNS СЕРВЕРАМИ KEENETIC             " c_cyan "│" c_reset
      print c_cyan "└────────────────────────────────────────────────────────┘" c_reset
      print "\n" c_bold c_magenta "  [ DoT Серверы ]" c_reset " " c_dim "[" dot_c+0 "/8]" c_reset
      if (dot_gen_cnt == 0) print "  " c_dim "— нет общих серверов —" c_reset
      for (i = 0; i < dot_gen_cnt; i++) print dot_gen[i]
      print "\n" c_bold c_cyan "  [ DoH Серверы ]" c_reset " " c_dim "[" doh_c+0 "/8]" c_reset
      if (doh_gen_cnt == 0) print "  " c_dim "— нет общих серверов —" c_reset
      for (i = 0; i < doh_gen_cnt; i++) print doh_gen[i]
      print "\n" c_bold c_yellow "  [ Персональные привязки к доменам ]" c_reset
      if (dom_cnt == 0) print "  " c_dim "— привязки отсутствуют —" c_reset
      for (i = 0; i < dom_cnt; i++) print dom_list[i]
      print "\n" c_dim "────────────────────────────────────────────────────────" c_reset
    }
    function commit_dot() {
      target = (sni != "") ? addr " " sni : addr
      if (domain == "") {
        key = "dot|" target
        if (!(key in seen_gen)) { seen_gen[key] = 1; dot_gen[dot_gen_cnt++] = "  " c_cyan "🔒" c_reset " " target }
      } else {
        key = "dom|dot|" domain "|" target
        if (!(key in seen_dom)) {
          seen_dom[key] = 1
          dom_list[dom_cnt++] = "  " c_yellow "🌐" c_reset " " sprintf("%-18s", domain) " " c_dim "➔" c_reset " " target " " c_magenta "[DoT]" c_reset
        }
      }
      dot_c++; in_dot = 0; addr = ""; sni = ""; domain = ""
    }
    function commit_doh() {
      gsub(/[ \t\r\n]/, "", uri)
      if (uri == "") return
      if (domain == "") {
        key = "doh|" uri
        if (!(key in seen_gen)) { seen_gen[key] = 1; doh_gen[doh_gen_cnt++] = "  " c_green "⚡" c_reset " " uri }
      } else {
        key = "dom|doh|" domain "|" uri
        if (!(key in seen_dom)) {
          seen_dom[key] = 1
          dom_list[dom_cnt++] = "  " c_yellow "🌐" c_reset " " sprintf("%-18s", domain) " " c_dim "➔" c_reset " " uri " " c_cyan "[DoH]" c_reset
        }
      }
      doh_c++; in_doh = 0; uri = ""; domain = ""; reading_uri = 0
    }
  '
}

dns_save_config() {
  printf '%s' "Сохранение конфигурации..."
  if ndmc_cli "system configuration save" > /dev/null 2>&1; then
    printf ' %s\n' "${GREEN}[ГОТОВО]${NC}"
  else
    printf ' %s\n' "${RED}[ОШИБКА]${NC}"
    warn "ndmc не смог сохранить конфигурацию"
  fi
  sleep 1
}

apply_dot() {
  local ip="$1" sni="$2" domain="$3" port="$4" cmd
  cmd="dns-proxy tls upstream $ip"
  [ -n "$port" ] && cmd="$cmd $port"
  [ -n "$sni" ] && cmd="$cmd sni $sni"
  [ -n "$domain" ] && cmd="$cmd domain $domain"
  printf '%s\n' "${CYAN}Применение DoT ($ip):${NC} ndmc -c \"$cmd\""
  ndmc_cli "$cmd" > /dev/null 2>&1 || { warn "ndmc вернул ошибку при добавлении DoT $ip"; return 1; }
}

apply_doh() {
  local uri="$1" domain="$2" cmd
  cmd="dns-proxy https upstream $uri"
  [ -n "$domain" ] && cmd="$cmd domain $domain"
  printf '%s\n' "${CYAN}Применение DoH ($uri):${NC} ndmc -c \"$cmd\""
  ndmc_cli "$cmd" > /dev/null 2>&1 || warn "ndmc вернул ошибку при добавлении DoH $uri"
}

# Data-driven DoT: N|label|ip|sni|port
# port пустой = default 853
dot_servers_data() {
  cat <<'EOF'
1|Yandex Primary|77.88.8.8|common.dot.dns.yandex.net|
2|Yandex Secondary|77.88.8.1|common.dot.dns.yandex.net|
3|Cloudflare Standard Primary|1.1.1.1|cloudflare-dns.com|
4|Cloudflare Standard Secondary|1.0.0.1|cloudflare-dns.com|
5|Cloudflare Malware Primary|1.1.1.2|cloudflare-dns.com|
6|Cloudflare Malware Secondary|1.0.0.2|cloudflare-dns.com|
7|Cloudflare Malware+Adult Primary|1.1.1.3|cloudflare-dns.com|
8|Cloudflare Malware+Adult Secondary|1.0.0.3|cloudflare-dns.com|
9|Google Primary|8.8.8.8|dns.google|
10|Google Secondary|8.8.4.4|dns.google|
11|Quad9 Primary|9.9.9.9|dns.quad9.net|
12|Quad9 Secondary|149.112.112.112|dns.quad9.net|
13|Quad9 Hostname|dns.quad9.net|dns.quad9.net|
14|CleanBrowsing Sec Filter 1|185.228.168.9|security-filter-dns.cleanbrowsing.org|853
15|CleanBrowsing Sec Filter 2|185.228.169.9|security-filter-dns2.cleanbrowsing.org|853
16|OpenDNS Primary|208.67.222.222|dns.opendns.com|
17|OpenDNS Secondary|208.67.220.220|dns.opendns.com|
18|OpenDNS Hostname|dns.opendns.com|dns.opendns.com|
19|LibreDNS|dot.libredns.gr|dot.libredns.gr|
20|AdGuard Default|94.140.14.14|dns.adguard-dns.com|
21|AdGuard Family|94.140.14.15|family.adguard-dns.com|
22|ControlD Free|p0.freedns.controld.com|p0.freedns.controld.com|
23|DNS.SB Primary|185.222.222.222|dot.sb|
24|DNS.SB Secondary|45.11.45.11|dot.sb|
25|DNS4EU Protective|protective.joindns4.eu|protective.joindns4.eu|
26|DNS4EU Unfiltered|unfiltered.joindns4.eu|unfiltered.joindns4.eu|
27|OpenNameServer ns1|217.160.70.42|ns1.opennameserver.org|
28|OpenNameServer ns2|213.202.211.221|ns2.opennameserver.org|
29|OpenNameServer ns3|81.169.136.222|ns3.opennameserver.org|
30|OpenNameServer ns4|185.181.61.24|ns4.opennameserver.org|
31|IIJ Japan|public.dns.iij.jp|public.dns.iij.jp|
32|Alibaba DNS|dns.alidns.com|dns.alidns.com|
33|DNSPod|dot.pub|dot.pub|
34|Xbox-DNS|xbox-dns.ru|xbox-dns.ru|
35|Comss DNS|dns.comss.one|dns.comss.one|
36|Malw Link|dns.malw.link|dns.malw.link|
37|NullsProxy|dns.nullsproxy.com|dns.nullsproxy.com|
38|Cloudflare Gateway|5u35p8m9i7.cloudflare-gateway.com|5u35p8m9i7.cloudflare-gateway.com|
39|Geo Hide|geohide.ru|geohide.ru|
40|AstraCat|dns.astracat.network|dns.astracat.network|
41|Bezmezhau|dns.bezmezhau.com|dns.bezmezhau.com|
42|DNS-AI|dns.dns-ai.ru|dns.dns-ai.ru|
43|Mafioznik|dns.mafioznik.xyz|dns.mafioznik.xyz|
44|Shecan Free|free.shecan.ir|free.shecan.ir|
EOF
}

# Data-driven DoH: N|label|uri
doh_servers_data() {
  cat <<'EOF'
1|Yandex Primary|https://77.88.8.8/dns-query
2|Yandex Secondary|https://77.88.8.1/dns-query
3|Cloudflare|https://cloudflare-dns.com/dns-query
4|Google|https://dns.google/dns-query
5|Quad9|https://dns.quad9.net/dns-query
6|CleanBrowsing|https://doh.cleanbrowsing.org/doh/security-filter/
7|OpenDNS|https://doh.opendns.com/dns-query
8|LibreDNS|https://doh.libredns.gr/dns-query
9|AdGuard Default|https://dns.adguard-dns.com/dns-query
10|AdGuard Family|https://family.adguard-dns.com/dns-query
11|ControlD Free|https://freedns.controld.com/p0
12|DNS.SB|https://doh.dns.sb/dns-query
13|DNS4EU Protective|https://protective.joindns4.eu/dns-query
14|DNS4EU Unfiltered|https://unfiltered.joindns4.eu/dns-query
15|OpenNameServer ns1|https://ns1.opennameserver.org/dns-query
16|OpenNameServer ns2|https://ns2.opennameserver.org/dns-query
17|OpenNameServer ns3|https://ns3.opennameserver.org/dns-query
18|OpenNameServer ns4|https://ns4.opennameserver.org/dns-query
19|IIJ Japan|https://public.dns.iij.jp/dns-query
20|Alibaba DNS|https://dns.alidns.com/dns-query
21|DNSPod|https://doh.pub/dns-query
22|Xbox-DNS|https://xbox-dns.ru/dns-query
23|Comss DNS|https://dns.comss.one/dns-query
24|Malw Link|https://dns.malw.link/dns-query
25|NullsProxy|https://dns.nullsproxy.com/dns-query
26|Cloudflare Gateway|https://5u35p8m9i7.cloudflare-gateway.com/dns-query
27|Geo Hide|https://dns.geohide.ru/dns-query
28|AstraCat|https://dns.astracat.network/dns-query
29|Bezmezhau|https://dns.bezmezhau.com/dns-query
30|DNS-AI|https://dns.dns-ai.ru/dns-query
31|Mafioznik|https://dns.mafioznik.xyz/dns-query
32|Shecan Free|https://free.shecan.ir/dns-query
EOF
}

add_dot_menu() {
  echo
  printf '%s\n' "${BOLD}Выбор DoT серверов (можно несколько через запятую, напр. 1,3,20):${NC}"
  printf '%s\n' " ${YELLOW}--- Яндекс & Cloudflare & Google ---${NC}"
  echo " 1) Yandex Primary (77.88.8.8)"
  echo " 2) Yandex Secondary (77.88.8.1)"
  echo " 3) Cloudflare Standard Primary (1.1.1.1)"
  echo " 4) Cloudflare Standard Secondary (1.0.0.1)"
  echo " 5) Cloudflare Malware Primary (1.1.1.2)"
  echo " 6) Cloudflare Malware Secondary (1.0.0.2)"
  echo " 7) Cloudflare Malware+Adult Primary (1.1.1.3)"
  echo " 8) Cloudflare Malware+Adult Secondary (1.0.0.3)"
  echo " 9) Google Primary (8.8.8.8)"
  echo "10) Google Secondary (8.8.4.4)"
  printf '%s\n' " ${YELLOW}--- Безопасность & Приватность ---${NC}"
  echo "11) Quad9 Primary (9.9.9.9)"
  echo "12) Quad9 Secondary (149.112.112.112)"
  echo "13) Quad9 Hostname (dns.quad9.net)"
  echo "14) CleanBrowsing Sec Filter 1 (185.228.168.9)"
  echo "15) CleanBrowsing Sec Filter 2 (185.228.169.9)"
  echo "16) OpenDNS Primary (208.67.222.222)"
  echo "17) OpenDNS Secondary (208.67.220.220)"
  echo "18) OpenDNS Hostname (dns.opendns.com)"
  echo "19) LibreDNS (dot.libredns.gr)"
  echo "20) AdGuard Default (94.140.14.14)"
  echo "21) AdGuard Family (94.140.14.15)"
  echo "22) ControlD Free (p0.freedns.controld.com)"
  echo "23) DNS.SB Primary (185.222.222.222)"
  echo "24) DNS.SB Secondary (45.11.45.11)"
  echo "25) DNS4EU Protective (protective.joindns4.eu)"
  echo "26) DNS4EU Unfiltered (unfiltered.joindns4.eu)"
  printf '%s\n' " ${YELLOW}--- OpenNameServer ---${NC}"
  echo "27) OpenNameServer ns1 (217.160.70.42)"
  echo "28) OpenNameServer ns2 (213.202.211.221)"
  echo "29) OpenNameServer ns3 (81.169.136.222)"
  echo "30) OpenNameServer ns4 (185.181.61.24)"
  printf '%s\n' " ${YELLOW}--- Япония & Китай ---${NC}"
  echo "31) IIJ Japan (public.dns.iij.jp)"
  echo "32) Alibaba DNS (dns.alidns.com)"
  echo "33) DNSPod (dot.pub)"
  printf '%s\n' " ${GREEN}--- Proxy-DNS (Обход блокировок) ---${NC}"
  echo "34) Xbox-DNS (xbox-dns.ru)"
  echo "35) Comss DNS (dns.comss.one)"
  echo "36) Malw Link (dns.malw.link)"
  echo "37) NullsProxy (dns.nullsproxy.com)"
  echo "38) Cloudflare Gateway (5u35p8m9i7.cloudflare-gateway.com)"
  echo "39) Geo Hide (geohide.ru)"
  echo "40) AstraCat (dns.astracat.network)"
  echo "41) Bezmezhau (dns.bezmezhau.com)"
  echo "42) DNS-AI (dns.dns-ai.ru)"
  echo "43) Mafioznik (dns.mafioznik.xyz)"
  echo "44) Shecan Free (free.shecan.ir)"
  printf '%s\n' " ${YELLOW}--- Свой вариант ---${NC}"
  echo "45) Ввести вручную (IP / Port / SNI)"
  echo " 0) Отмена"
  printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
  ask "Выберите варианты: "
  read -r raw_choices
  [ -z "$raw_choices" ] || [ "$raw_choices" = "0" ] && return

  ask "Привязать выбранные к домену? (пусто для всех): "
  read -r domain

  local added_any=0 choice num label ip sni port
  for choice in $(echo "$raw_choices" | tr ',' ' '); do
    if [ "$choice" = "45" ]; then
      ask "Введите IP/Хост: "; read -r manual_ip
      ask "Введите Порт (по умолчанию 853, отмена - Enter): "; read -r manual_port
      ask "Введите SNI (отмена - Enter): "; read -r manual_sni
      if [ -n "$manual_ip" ]; then
        apply_dot "$manual_ip" "$manual_sni" "$domain" "$manual_port"
        added_any=1
      fi
      continue
    fi
    line=$(dot_servers_data | grep -E "^${choice}\|")
    [ -n "$line" ] || continue
    # N|label|ip|sni|port
    num=$(echo "$line" | cut -d'|' -f1)
    ip=$(echo "$line" | cut -d'|' -f3)
    sni=$(echo "$line" | cut -d'|' -f4)
    port=$(echo "$line" | cut -d'|' -f5)
    apply_dot "$ip" "$sni" "$domain" "$port"
    added_any=1
  done
  [ "$added_any" -eq 1 ] && dns_save_config
}

add_doh_menu() {
  echo
  printf '%s\n' "${BOLD}Выбор DoH серверов (можно несколько через запятую, напр. 1,3,13):${NC}"
  printf '%s\n' " ${YELLOW}--- Яндекс & Cloudflare & Google ---${NC}"
  echo " 1) Yandex Primary (https://77.88.8.8/dns-query)"
  echo " 2) Yandex Secondary (https://77.88.8.1/dns-query)"
  echo " 3) Cloudflare (https://cloudflare-dns.com/dns-query)"
  echo " 4) Google (https://dns.google/dns-query)"
  printf '%s\n' " ${YELLOW}--- Безопасность & Приватность ---${NC}"
  echo " 5) Quad9 (https://dns.quad9.net/dns-query)"
  echo " 6) CleanBrowsing (https://doh.cleanbrowsing.org/doh/security-filter/)"
  echo " 7) OpenDNS (https://doh.opendns.com/dns-query)"
  echo " 8) LibreDNS (https://doh.libredns.gr/dns-query)"
  echo " 9) AdGuard Default (https://dns.adguard-dns.com/dns-query)"
  echo "10) AdGuard Family (https://family.adguard-dns.com/dns-query)"
  echo "11) ControlD Free (https://freedns.controld.com/p0)"
  echo "12) DNS.SB (https://doh.dns.sb/dns-query)"
  echo "13) DNS4EU Protective (https://protective.joindns4.eu/dns-query)"
  echo "14) DNS4EU Unfiltered (https://unfiltered.joindns4.eu/dns-query)"
  printf '%s\n' " ${YELLOW}--- OpenNameServer ---${NC}"
  echo "15) OpenNameServer ns1 (https://ns1.opennameserver.org/dns-query)"
  echo "16) OpenNameServer ns2 (https://ns2.opennameserver.org/dns-query)"
  echo "17) OpenNameServer ns3 (https://ns3.opennameserver.org/dns-query)"
  echo "18) OpenNameServer ns4 (https://ns4.opennameserver.org/dns-query)"
  printf '%s\n' " ${YELLOW}--- Япония & Китай ---${NC}"
  echo "19) IIJ Japan (https://public.dns.iij.jp/dns-query)"
  echo "20) Alibaba DNS (https://dns.alidns.com/dns-query)"
  echo "21) DNSPod (https://doh.pub/dns-query)"
  printf '%s\n' " ${GREEN}--- Proxy-DNS (Обход блокировок) ---${NC}"
  echo "22) Xbox-DNS (https://xbox-dns.ru/dns-query)"
  echo "23) Comss DNS Keenetic/MikroTik (https://dns.comss.one/dns-query)"
  echo "24) Malw Link (https://dns.malw.link/dns-query)"
  echo "25) NullsProxy (https://dns.nullsproxy.com/dns-query)"
  echo "26) Cloudflare Gateway (https://5u35p8m9i7.cloudflare-gateway.com/dns-query)"
  echo "27) Geo Hide (https://dns.geohide.ru/dns-query)"
  echo "28) AstraCat (https://dns.astracat.network/dns-query)"
  echo "29) Bezmezhau (https://dns.bezmezhau.com/dns-query)"
  echo "30) DNS-AI (https://dns.dns-ai.ru/dns-query)"
  echo "31) Mafioznik (https://dns.mafioznik.xyz/dns-query)"
  echo "32) Shecan Free (https://free.shecan.ir/dns-query)"
  printf '%s\n' " ${YELLOW}--- Свой вариант ---${NC}"
  echo "33) Ввести вручную (произвольный URI)"
  echo " 0) Отмена"
  printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
  ask "Выберите варианты: "
  read -r raw_choices
  [ -z "$raw_choices" ] || [ "$raw_choices" = "0" ] && return

  ask "Привязать выбранные к домену? (пусто для всех): "
  read -r domain

  local added_any=0 choice line uri
  for choice in $(echo "$raw_choices" | tr ',' ' '); do
    if [ "$choice" = "33" ]; then
      ask "Введите URI DoH сервера: "; read -r manual_uri
      if [ -n "$manual_uri" ]; then
        apply_doh "$manual_uri" "$domain"
        added_any=1
      fi
      continue
    fi
    line=$(doh_servers_data | grep -E "^${choice}\|")
    [ -n "$line" ] || continue
    uri=$(echo "$line" | cut -d'|' -f3)
    apply_doh "$uri" "$domain"
    added_any=1
  done
  [ "$added_any" -eq 1 ] && dns_save_config
}

add_domain_menu() {
  echo
  printf '%s\n' "${BOLD}Быстрая привязка DNS к целевым доменам (можно несколько через запятую, напр. 1,3,5):${NC}"
  echo " 1) Яндекс DoT (77.88.8.8) ➔ .ru / .su / .рф"
  echo " 2) CleanBrowsing DoT (185.228.168.9 + SNI) ➔ instagram.com"
  echo " 3) CleanBrowsing DoH (doh.cleanbrowsing.org) ➔ instagram.com"
  echo " 4) CleanBrowsing DoT (185.228.168.9 + SNI) ➔ cdninstagram.com"
  echo " 5) CleanBrowsing DoH (doh.cleanbrowsing.org) ➔ cdninstagram.com"
  echo " 6) sw.ext.io DoT ➔ rutor.is & rutor.info"
  echo " 7) Malw Link DoH (dns.malw.link) ➔ ntc.party"
  echo " 8) Xbox-DNS DoT ➔ gql.twitch.tv & usher.ttvnw.net"
  echo " 9) Xbox-DNS DoH ➔ gql.twitch.tv & usher.ttvnw.net"
  echo "10) NullsProxy DoT ➔ Supercell (Brawl/CoC/CR)"
  echo "11) NullsProxy DoH ➔ Supercell (Brawl/CoC/CR)"
  echo "12) Ввести свой домен и выбрать сервер"
  echo " 0) Отмена"
  printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
  ask "Выберите варианты: "
  read -r raw_choices
  [ -z "$raw_choices" ] || [ "$raw_choices" = "0" ] && return

  local added_any=0 failed_any=0 choice zone yandex_failed
  for choice in $(echo "$raw_choices" | tr ',' ' '); do
    case $choice in
      1)
        # Яндекс DoT (базовый) для зон .ru, .su, .рф; .рф — в Punycode (xn--p1ai)
        yandex_failed=""
        for zone in ru su xn--p1ai; do
          if apply_dot "77.88.8.8" "common.dot.dns.yandex.net" "$zone" "853"; then
            added_any=1
          else
            yandex_failed="$yandex_failed $zone"
          fi
        done
        if [ -n "$yandex_failed" ]; then
          error "Яндекс DoT не привязан к зонам:$yandex_failed"
          failed_any=1
        else
          info "Яндекс DoT привязан к зонам .ru, .su, .рф"
        fi
        ;;
      2) apply_dot "185.228.168.9" "security-filter-dns.cleanbrowsing.org" "instagram.com" "853"; added_any=1 ;;
      3) apply_doh "https://doh.cleanbrowsing.org/doh/security-filter/" "instagram.com"; added_any=1 ;;
      4) apply_dot "185.228.168.9" "security-filter-dns.cleanbrowsing.org" "cdninstagram.com" "853"; added_any=1 ;;
      5) apply_doh "https://doh.cleanbrowsing.org/doh/security-filter/" "cdninstagram.com"; added_any=1 ;;
      6)
        apply_dot "sw.ext.io" "" "rutor.is"
        apply_dot "sw.ext.io" "" "rutor.info"
        added_any=1
        ;;
      7) apply_doh "https://dns.malw.link/dns-query" "ntc.party"; added_any=1 ;;
      8)
        apply_dot "xbox-dns.ru" "xbox-dns.ru" "gql.twitch.tv"
        apply_dot "xbox-dns.ru" "xbox-dns.ru" "usher.ttvnw.net"
        added_any=1
        ;;
      9)
        apply_doh "https://xbox-dns.ru/dns-query" "gql.twitch.tv"
        apply_doh "https://xbox-dns.ru/dns-query" "usher.ttvnw.net"
        added_any=1
        ;;
      10)
        # Supercell via NullsProxy DoT
        apply_dot "dns.nullsproxy.com" "dns.nullsproxy.com" "supercell.com"
        apply_dot "dns.nullsproxy.com" "dns.nullsproxy.com" "supercellid.com"
        apply_dot "dns.nullsproxy.com" "dns.nullsproxy.com" "brawlstarsgame.com"
        apply_dot "dns.nullsproxy.com" "dns.nullsproxy.com" "clashofclans.com"
        apply_dot "dns.nullsproxy.com" "dns.nullsproxy.com" "clashroyaleapp.com"
        added_any=1
        ;;
      11)
        # Supercell via NullsProxy DoH
        apply_doh "https://dns.nullsproxy.com/dns-query" "supercell.com"
        apply_doh "https://dns.nullsproxy.com/dns-query" "supercellid.com"
        apply_doh "https://dns.nullsproxy.com/dns-query" "brawlstarsgame.com"
        apply_doh "https://dns.nullsproxy.com/dns-query" "clashofclans.com"
        apply_doh "https://dns.nullsproxy.com/dns-query" "clashroyaleapp.com"
        added_any=1
        ;;
      12)
        ask "Введите домен (например: example.com): "; read -r dom
        [ -z "$dom" ] && continue
        echo "Тип протокола: 1) DoT  2) DoH"
        ask "Выберите [1-2]: "; read -r ptype
        if [ "$ptype" = "1" ]; then
          ask "Введите IP/Хост DoT: "; read -r dot_ip
          ask "Введите SNI (необязательно): "; read -r dot_sni
          ask "Введите порт (по умолчанию 853, Enter - пропустить): "; read -r dot_port
          [ -n "$dot_ip" ] && { apply_dot "$dot_ip" "$dot_sni" "$dom" "$dot_port"; added_any=1; }
        elif [ "$ptype" = "2" ]; then
          ask "Введите URI DoH: "; read -r doh_uri
          [ -n "$doh_uri" ] && { apply_doh "$doh_uri" "$dom"; added_any=1; }
        fi
        ;;
    esac
  done
  [ "$failed_any" -eq 1 ] && sleep 2
  [ "$added_any" -eq 1 ] && dns_save_config
}

remove_dns_menu() {
  local tmp_list="/tmp/dns_rem_list.txt"
  rm -f "$tmp_list"

  ndmc_cli "show dns-proxy" 2>/dev/null | awk '
    /server-tls:/ {
      if (in_dot && addr != "") {
        p = (port != "") ? port : "853"
        key = addr "|" p
        if (!(key in dot_order)) { dot_addrs[dot_cnt++] = key; dot_order[key] = 1 }
        if (domain != "") {
          dom_key = key "|" domain
          if (!(dom_key in dot_dom_seen)) {
            dot_dom_seen[dom_key] = 1
            dot_doms[key] = (dot_doms[key] != "") ? dot_doms[key] ", " domain : domain
          }
        }
      }
      in_dot=1; in_doh=0; addr=""; port=""; domain=""; next
    }
    in_dot && /address:/ { addr=$2 }
    in_dot && /port:/ { port=$2 }
    in_dot && /domain:/ { domain=$2 }
    /server-https:/ {
      if (in_dot && addr != "") {
        p = (port != "") ? port : "853"
        key = addr "|" p
        if (!(key in dot_order)) { dot_addrs[dot_cnt++] = key; dot_order[key] = 1 }
        if (domain != "") {
          dom_key = key "|" domain
          if (!(dom_key in dot_dom_seen)) {
            dot_dom_seen[dom_key] = 1
            dot_doms[key] = (dot_doms[key] != "") ? dot_doms[key] ", " domain : domain
          }
        }
      }
      if (in_doh && uri != "") {
        gsub(/[ \t\r\n]/, "", uri)
        if (!(uri in doh_order)) { doh_addrs[doh_cnt++] = uri; doh_order[uri] = 1 }
        if (domain != "") {
          dom_key = uri "|" domain
          if (!(dom_key in doh_dom_seen)) {
            doh_dom_seen[dom_key] = 1
            doh_doms[uri] = (doh_doms[uri] != "") ? doh_doms[uri] ", " domain : domain
          }
        }
      }
      in_doh=1; in_dot=0; addr=""; port=""; uri=""; domain=""; next
    }
    in_doh && /uri:/ { reading_uri=1; uri=$2; next }
    in_doh && reading_uri && (/format:/ || /spki:/ || /interface:/ || /domain:/) { reading_uri=0 }
    in_doh && reading_uri { uri=uri $1 }
    in_doh && /domain:/ { domain=$2 }
    END {
      if (in_dot && addr != "") {
        p = (port != "") ? port : "853"
        key = addr "|" p
        if (!(key in dot_order)) { dot_addrs[dot_cnt++] = key; dot_order[key] = 1 }
        if (domain != "") {
          dom_key = key "|" domain
          if (!(dom_key in dot_dom_seen)) {
            dot_dom_seen[dom_key] = 1
            dot_doms[key] = (dot_doms[key] != "") ? dot_doms[key] ", " domain : domain
          }
        }
      }
      if (in_doh && uri != "") {
        gsub(/[ \t\r\n]/, "", uri)
        if (!(uri in doh_order)) { doh_addrs[doh_cnt++] = uri; doh_order[uri] = 1 }
        if (domain != "") {
          dom_key = uri "|" domain
          if (!(dom_key in doh_dom_seen)) {
            doh_dom_seen[dom_key] = 1
            doh_doms[uri] = (doh_doms[uri] != "") ? doh_doms[uri] ", " domain : domain
          }
        }
      }
      idx = 1
      for (i = 0; i < dot_cnt; i++) {
        split(dot_addrs[i], parts, "|")
        print idx " | dot | " parts[1] " | " parts[2] " | " dot_doms[dot_addrs[i]]
        idx++
      }
      for (i = 0; i < doh_cnt; i++) {
        u = doh_addrs[i]
        print idx " | doh | " u " | | " doh_doms[u]
        idx++
      }
    }
  ' > "$tmp_list"

  if [ ! -s "$tmp_list" ]; then
    echo
    warn "Нет настроенных DNS серверов для удаления."
    sleep 1
    return
  fi

  echo
  printf '%s\n' "${BOLD}${RED}Список настроенных серверов для удаления:${NC}"
  while IFS='|' read -r num type target port doms; do
    num=$(echo "$num" | xargs)
    type=$(echo "$type" | xargs)
    target=$(echo "$target" | xargs)
    port=$(echo "$port" | xargs)
    doms=$(echo "$doms" | xargs)
    label_type=""
    [ "$type" = "dot" ] && label_type="${MAGENTA}[DoT]${NC}"
    [ "$type" = "doh" ] && label_type="${CYAN}[DoH]${NC}"
    dom_info=""
    [ -n "$doms" ] && dom_info=" ${YELLOW}(domains: $doms)${NC}"
    printf ' %s%s)%s %s %s%s\n' "$BOLD" "$num" "$NC" "$label_type" "$target" "$dom_info"
  done < "$tmp_list"

  echo " 0) Отмена"
  printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
  ask "Выберите номера для удаления (можно несколько через запятую): "
  read -r raw_choices
  [ -z "$raw_choices" ] || [ "$raw_choices" = "0" ] && { rm -f "$tmp_list"; return; }

  local removed_any=0 choice line type target port cmd
  for choice in $(echo "$raw_choices" | tr ',' ' '); do
    line=$(grep -E "^$choice \|" "$tmp_list")
    [ -n "$line" ] || continue
    type=$(echo "$line" | awk -F'|' '{print $2}' | xargs)
    target=$(echo "$line" | awk -F'|' '{print $3}' | xargs)
    port=$(echo "$line" | awk -F'|' '{print $4}' | xargs)
    if [ "$type" = "dot" ]; then
      if [ -n "$port" ] && [ "$port" != "853" ]; then
        cmd="no dns-proxy tls upstream $target $port"
      else
        cmd="no dns-proxy tls upstream $target"
      fi
    elif [ "$type" = "doh" ]; then
      cmd="no dns-proxy https upstream $target"
    else
      continue
    fi
    printf '%s\n' "${RED}Удаление:${NC} ndmc -c \"$cmd\""
    if ndmc_cli "$cmd" > /dev/null 2>&1; then
      removed_any=1
    else
      warn "ndmc не смог удалить: $target"
    fi
  done
  rm -f "$tmp_list"
  [ "$removed_any" -eq 1 ] && dns_save_config
}

menu_dns_manage() {
  if ! command -v ndmc >/dev/null 2>&1; then
    error "ndmc не найден. Управление DoT/DoH доступно только на Keenetic/Netcraze OS."
    return 1
  fi
  while true; do
    clear 2>/dev/null || true
    show_dns_servers
    echo
    printf '%s\n' " ${BOLD}1)${NC} Добавить DoT сервер(ы)"
    printf '%s\n' " ${BOLD}2)${NC} Добавить DoH сервер(ы)"
    printf '%s\n' " ${BOLD}3)${NC} ${YELLOW}Привязать домен к DNS (Пресеты)${NC}"
    printf '%s\n' " ${BOLD}4)${NC} ${RED}Удалить сервер(ы)${NC}"
    printf '%s\n' " ${BOLD}0)${NC} ${LBL_BACK_ITEM}"
    printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
    ask "${LBL_YOUR_CHOICE} [0]: "
    read -r choice
    case $choice in
      1) add_dot_menu ;;
      2) add_doh_menu ;;
      3) add_domain_menu ;;
      4) remove_dns_menu ;;
      0|"") return 0 ;;
      *) warn "Неверный ввод, попробуйте снова."; sleep 1 ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 8. Обновление hosts (статические записи ip host через ndmc)
# ---------------------------------------------------------------------------
# Проверка: IP всё ещё обслуживает DOMAIN по HTTPS+SNI (не сверка с DNS).
# Жива: HTTP 2xx/3xx/401/403/404. Мертва: timeout / TLS error / 000.
# $1=ip $2=domain → 0 жива, 1 мертва. Печатает код в HOSTS_PROBE_CODE.
hosts_probe_alive() {
  local ip="$1" domain="$2" code="000"
  HOSTS_PROBE_CODE="000"
  case "$ip" in
    ''|*:*) return 1 ;;
  esac
  [ -n "$domain" ] || return 1

  http_client_probe 2>/dev/null || true
  if [ "${HTTP_CLIENT:-}" = "curl" ] || { command -v curl >/dev/null 2>&1 && curl --version >/dev/null 2>&1; }; then
    code=$(curl -4 -sS -o /dev/null -w "%{http_code}" \
      --connect-timeout 3 --max-time 8 \
      --resolve "${domain}:443:${ip}" \
      "https://${domain}/" 2>/dev/null) || code="000"
    HOSTS_PROBE_CODE="$code"
    case "$code" in
      2??|3??|401|403|404) return 0 ;;
      *) return 1 ;;
    esac
  fi

  # Без curl — только TCP/443 (слабее)
  if command -v timeout >/dev/null 2>&1; then
    if timeout 3 sh -c "exec 3<>/dev/tcp/${ip}/443" 2>/dev/null; then
      HOSTS_PROBE_CODE="tcp"
      return 0
    fi
  fi
  return 1
}

# Список ip host с роутера: DOMAIN\tIP
hosts_router_list() {
  local out
  out=$(ndmc_cli "show running-config" 2>/dev/null) || out=""
  if [ -z "$out" ]; then
    out=$(ndmc_cli "show run" 2>/dev/null) || out=""
  fi
  [ -n "$out" ] || return 1
  printf '%s\n' "$out" | awk '
    $1 == "ip" && $2 == "host" && NF >= 4 {
      # ip host DOMAIN IP
      print $3 "\t" $4
    }
  '
}

# Проверить записи на роутере, удалить мёртвые (HTTPS+SNI).
hosts_cleanup_dead_router() {
  local list="/tmp/nfqws-hosts-rt-$$.txt"
  local dead="/tmp/nfqws-hosts-dead-$$.txt"
  : > "$list"
  : > "$dead"

  if ! hosts_router_list > "$list" 2>/dev/null || [ ! -s "$list" ]; then
    warn "На роутере нет записей ip host."
    rm -f "$list" "$dead"
    return 0
  fi

  echo
  info "Проверка текущих ip host (HTTPS + SNI, не DNS)..."
  local domain ip ok=0 bad=0
  while IFS="$(printf '\t')" read -r domain ip || [ -n "$domain" ]; do
    [ -z "$domain" ] || [ -z "$ip" ] && continue
    case "$ip" in *:*) continue ;; esac
    if hosts_probe_alive "$ip" "$domain"; then
      ok=$((ok + 1))
      printf '  %sOK%s  %-40s → %s  (%s)\n' "$GREEN" "$NC" "$domain" "$ip" "$HOSTS_PROBE_CODE"
    else
      bad=$((bad + 1))
      printf '  %sDEAD%s %-40s → %s  (%s)\n' "$RED" "$NC" "$domain" "$ip" "${HOSTS_PROBE_CODE:-000}"
      printf '%s\t%s\n' "$domain" "$ip" >> "$dead"
    fi
  done < "$list"

  info "Живых: $ok, мёртвых: $bad"
  if [ ! -s "$dead" ]; then
    info "Удалять нечего."
    rm -f "$list" "$dead"
    return 0
  fi

  if ! confirm_no "Удалить мёртвые записи ($bad шт.)?"; then
    rm -f "$list" "$dead"
    return 0
  fi

  local removed=0 failed=0 cmd
  while IFS="$(printf '\t')" read -r domain ip || [ -n "$domain" ]; do
    [ -z "$domain" ] && continue
    cmd="no ip host $domain"
    printf '%s\n' "${CYAN}  ndmc -c \"$cmd\"${NC}"
    if ndmc_cli "$cmd" > /dev/null 2>&1; then
      removed=$((removed + 1))
    else
      warn "  ошибка: $domain"
      failed=$((failed + 1))
    fi
  done < "$dead"

  info "Удалено: $removed, ошибок: $failed"
  if [ "$removed" -gt 0 ] || [ "$failed" -gt 0 ]; then
    dns_save_config
  fi
  rm -f "$list" "$dead"
  info "Готово."
  return 0
}

menu_update_hosts() {
  if ! command -v ndmc >/dev/null 2>&1; then
    error "ndmc не найден. Функция доступна только на Keenetic/Netcraze OS."
    return 1
  fi

  local hosts_url="${RAW_BASE}/hosts"
  local tmp="/tmp/nfqws-hosts-$$.txt"
  local sec_file="/tmp/nfqws-hosts-sec-$$.txt"

  info "Загрузка hosts..."
  if ! download_file "$hosts_url" "$tmp"; then
    error "Не удалось загрузить $hosts_url"
    rm -f "$tmp" "$sec_file"
    return 1
  fi

  # Секции = строки, начинающиеся с # (без пустых)
  # Секция = "#name" без пробелов (#github, #ntc.party).
  # Строки "# комментарий с пробелами" — не секции.
  awk '
    /^#[A-Za-z0-9._-]+[[:space:]]*$/ {
      name = $0
      sub(/^#+/, "", name)
      gsub(/[[:space:]\r]+$/, "", name)
      if (name != "") print name
    }
  ' "$tmp" > "$sec_file"

  if [ ! -s "$sec_file" ]; then
    error "В файле hosts нет секций (комментариев #...)"
    rm -f "$tmp" "$sec_file"
    return 1
  fi

  local n_sec
  n_sec=$(wc -l < "$sec_file" | tr -d ' ')

  echo
  printf '%s\n' "${BOLD}Какие записи добавить в hosts (можно несколько через запятую или все)?${NC}"
  local i=1
  while IFS= read -r sec || [ -n "$sec" ]; do
    printf ' %s) #%s\n' "$i" "$sec"
    i=$((i + 1))
  done < "$sec_file"
  local all_num=$i
  printf ' %s) Все\n' "$all_num"
  printf ' %s77) Проверить и удалить мёртвые на роутере%s\n' "$YELLOW" "$NC"
  printf ' %s88) Удалить записи%s\n' "$RED" "$NC"
  printf ' %s99) Просмотреть записи%s\n' "$YELLOW" "$NC"
  printf ' 0) Отмена\n'
  printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
  ask "Выберите варианты: "
  read -r raw_choices

  [ -z "$raw_choices" ] || [ "$raw_choices" = "0" ] && {
    rm -f "$tmp" "$sec_file"
    return 0
  }

  # 77 — проверка + удаление мёртвых ip host на роутере
  local want_clean=0
  for c in $(echo "$raw_choices" | tr ',;' '  '); do
    [ "$c" = "77" ] && want_clean=1 && break
  done
  if [ "$want_clean" -eq 1 ]; then
    rm -f "$tmp" "$sec_file"
    hosts_cleanup_dead_router
    return $?
  fi

  # 99 — просмотреть текущие записи ip host на роутере
  local want_view=0
  for c in $(echo "$raw_choices" | tr ',;' '  '); do
    [ "$c" = "99" ] && want_view=1 && break
  done
  if [ "$want_view" -eq 1 ]; then
    echo
    printf '%s\n' "${BOLD}${YELLOW}Текущие записи ip host на роутере:${NC}"
    printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
    local view_out view_cnt=0 line
    # Keenetic 4.2+: show running-config / show run содержат строки «ip host DOMAIN IP»
    view_out=$(ndmc_cli "show running-config" 2>/dev/null) || view_out=""
    if [ -z "$view_out" ]; then
      view_out=$(ndmc_cli "show run" 2>/dev/null) || view_out=""
    fi
    if [ -n "$view_out" ]; then
      view_cnt=$(printf '%s\n' "$view_out" | grep -cE '^[[:space:]]*ip host[[:space:]]' || true)
      printf '%s\n' "$view_out" | grep -E '^[[:space:]]*ip host[[:space:]]' | while IFS= read -r line || [ -n "$line" ]; do
        set -- $line
        if [ "$1" = "ip" ] && [ "$2" = "host" ] && [ -n "$3" ] && [ -n "$4" ]; then
          printf '  %s%-40s%s %s➔%s %s\n' "$CYAN" "$3" "$NC" "$DIM" "$NC" "$4"
        else
          printf '  %s\n' "$line"
        fi
      done
    fi
    if [ -z "$view_out" ] || [ "${view_cnt:-0}" -eq 0 ]; then
      printf '  %s— записей ip host нет —%s\n' "$DIM" "$NC"
    else
      printf '%s\n' "${DIM}────────────────────────────────────────────────────────${NC}"
      info "Всего: $view_cnt"
    fi
    rm -f "$tmp" "$sec_file"
    return 0
  fi

  # 88 — удалить все домены из hosts-файла
  local want_delete=0
  for c in $(echo "$raw_choices" | tr ',;' '  '); do
    [ "$c" = "88" ] && want_delete=1 && break
  done
  if [ "$want_delete" -eq 1 ]; then
    local domains="/tmp/nfqws-hosts-dom-$$.txt"
    awk '
      /^#/ { next }
      NF >= 2 {
        domain = $2
        if (domain == "" || domain == "." || domain ~ /^\.+$/) next
        if (!(domain in seen)) {
          seen[domain] = 1
          print domain
        }
      }
    ' "$tmp" > "$domains"

    if [ ! -s "$domains" ]; then
      warn "В файле hosts нет доменов для удаления."
      rm -f "$tmp" "$sec_file" "$domains"
      return 0
    fi

    if ! confirm_no "Удалить все домены из hosts ($(wc -l < "$domains" | tr -d ' ') шт.)?"; then
      rm -f "$tmp" "$sec_file" "$domains"
      return 0
    fi

    local removed=0 failed=0 domain cmd
    while IFS= read -r domain || [ -n "$domain" ]; do
      [ -z "$domain" ] && continue
      cmd="no ip host $domain"
      printf '%s\n' "${CYAN}  ndmc -c \"$cmd\"${NC}"
      if ndmc_cli "$cmd" > /dev/null 2>&1; then
        removed=$((removed + 1))
      else
        warn "  ошибка: $domain"
        failed=$((failed + 1))
      fi
    done < "$domains"

    info "Удалено: $removed, ошибок: $failed"
    if [ "$removed" -gt 0 ] || [ "$failed" -gt 0 ]; then
      dns_save_config
    fi
    rm -f "$tmp" "$sec_file" "$domains"
    info "Готово."
    return 0
  fi

  # Нормализуем выбор: запятые/пробелы → список номеров
  local choices selected_all=0
  choices=$(echo "$raw_choices" | tr ',;' '  ' | tr -s ' ')

  for c in $choices; do
    case "$c" in
      "$all_num"|all|все|ALL) selected_all=1; break ;;
    esac
  done

  # Список выбранных имён секций
  local selected_secs=""
  if [ "$selected_all" -eq 1 ]; then
    selected_secs=$(cat "$sec_file")
  else
    for c in $choices; do
      case "$c" in
        *[!0-9]*) continue ;;
      esac
      [ "$c" -ge 1 ] 2>/dev/null && [ "$c" -le "$n_sec" ] 2>/dev/null || continue
      local name
      name=$(sed -n "${c}p" "$sec_file")
      [ -n "$name" ] && selected_secs="$selected_secs
$name"
    done
  fi

  selected_secs=$(printf '%s\n' "$selected_secs" | sed '/^$/d')
  if [ -z "$selected_secs" ]; then
    warn "Ничего не выбрано."
    rm -f "$tmp" "$sec_file"
    return 0
  fi

  local pairs="/tmp/nfqws-hosts-pairs-$$.txt"
  : > "$pairs"

  # Собираем IP\tDOMAIN: только IPv4, валидный домен (Keenetic ip host ≈64 записей)
  # while read — имена секций могут содержать точки (ntc.party); не for $selected_secs
  local sec
  while IFS= read -r sec || [ -n "$sec" ]; do
    [ -z "$sec" ] && continue
    info "Секция: #$sec"
    awk -v sec="$sec" '
      BEGIN { insec=0 }
      # Только заголовки секций без пробелов; "# comment ..." не сбрасывает insec
      /^#[A-Za-z0-9._-]+[[:space:]]*$/ {
        name = $0
        sub(/^#+/, "", name)
        gsub(/[[:space:]\r]+$/, "", name)
        insec = (name == sec) ? 1 : 0
        next
      }
      /^#/ { next }
      insec && NF >= 2 {
        ip = $1
        domain = $2
        if (ip ~ /:/) next
        if (domain == "" || domain ~ /^\./ || domain ~ /\.\./ || domain !~ /\./) next
        print ip "\t" domain
      }
    ' "$tmp" >> "$pairs"
  done <<EOF
$selected_secs
EOF

  if [ ! -s "$pairs" ]; then
    warn "В выбранных секциях нет валидных записей IPv4 DOMAIN."
    rm -f "$tmp" "$sec_file" "$pairs"
    return 0
  fi

  # Проверка HTTPS+SNI до записи: мёртвые IP не попадают в ip host.
  # Несколько IP на домен — берём первый живой.
  local pairs_alive="/tmp/nfqws-hosts-alive-$$.txt"
  local pairs_uniq="/tmp/nfqws-hosts-uniq-$$.txt"
  : > "$pairs_alive"
  echo
  info "Проверка записей (HTTPS + SNI, не DNS)..."
  local ip domain alive_n=0 skip_n=0
  while IFS="$(printf '\t')" read -r ip domain || [ -n "$ip" ]; do
    [ -z "$ip" ] || [ -z "$domain" ] && continue
    if hosts_probe_alive "$ip" "$domain"; then
      alive_n=$((alive_n + 1))
      printf '  %sOK%s   %s → %s (%s)\n' "$GREEN" "$NC" "$domain" "$ip" "$HOSTS_PROBE_CODE"
      printf '%s\t%s\n' "$ip" "$domain" >> "$pairs_alive"
    else
      skip_n=$((skip_n + 1))
      printf '  %sSKIP%s %s → %s (%s)\n' "$DIM" "$NC" "$domain" "$ip" "${HOSTS_PROBE_CODE:-000}"
    fi
  done < "$pairs"

  if [ ! -s "$pairs_alive" ]; then
    warn "Нет живых записей для добавления (проверено, пропущено: $skip_n)."
    rm -f "$tmp" "$sec_file" "$pairs" "$pairs_alive" "$pairs_uniq"
    return 0
  fi

  # Один IP на домен (первый живой) — ip host хранит одну запись на имя
  awk -F '\t' '!seen[$2]++ { print $1 "\t" $2 }' "$pairs_alive" > "$pairs_uniq"

  local n_pairs
  n_pairs=$(wc -l < "$pairs_uniq" | tr -d ' ')
  info "К добавлению: $n_pairs (живых пар: $alive_n, пропущено: $skip_n)"
  if [ "$n_pairs" -gt 64 ]; then
    warn "Keenetic допускает до 64 записей ip host (сейчас $n_pairs). Часть может не добавиться."
  fi

  if ! confirm_yes "Добавить проверенные записи ($n_pairs)?"; then
    rm -f "$tmp" "$sec_file" "$pairs" "$pairs_alive" "$pairs_uniq"
    return 0
  fi

  local added=0 failed=0
  local cmd
  while IFS="$(printf '\t')" read -r ip domain || [ -n "$ip" ]; do
    [ -z "$ip" ] || [ -z "$domain" ] && continue
    cmd="ip host $domain $ip"
    printf '%s\n' "${CYAN}  ndmc -c \"$cmd\"${NC}"
    if ndmc_cli "$cmd" > /dev/null 2>&1; then
      added=$((added + 1))
    else
      warn "  ошибка: $domain → $ip"
      failed=$((failed + 1))
    fi
  done < "$pairs_uniq"

  info "Добавлено: $added, ошибок: $failed (уникальных доменов: $n_pairs)"
  if [ "$added" -gt 0 ] || [ "$failed" -gt 0 ]; then
    dns_save_config
  fi

  rm -f "$tmp" "$sec_file" "$pairs" "$pairs_alive" "$pairs_uniq"
  info "Готово."
}

# ---------------------------------------------------------------------------
# 99. Обновить скрипт
# ---------------------------------------------------------------------------
extract_script_version() {
  grep -E '^SCRIPT_VERSION=' "$1" 2>/dev/null | head -1 | \
    sed -n 's/^SCRIPT_VERSION="\([^"]*\)".*/\1/p'
}

update_self() {
  local dest="/opt/nfqws-menu.sh" tmp="/tmp/nfqws-menu-update-$$.sh"
  local remote_ver url

  info "Скачивание nfqws-menu.sh ..."
  rm -f "$tmp"
  url="${RAW_BASE}/nfqws-menu.sh"
  if ! download_file "$url" "$tmp" sh min=50000 connect=5 timeout=40; then
    error "Не удалось скачать целый скрипт ни с одного источника"
    return 1
  fi
  if ! grep -q 'SCRIPT_VERSION=' "$tmp" 2>/dev/null; then
    error "В файле нет SCRIPT_VERSION"
    rm -f "$tmp"
    return 1
  fi

  remote_ver=$(extract_script_version "$tmp")
  [ -z "$remote_ver" ] && remote_ver="?"
  if [ "$remote_ver" = "$SCRIPT_VERSION" ]; then
    info "Уже актуальная версия: v${SCRIPT_VERSION}"
    rm -f "$tmp"
    return 0
  fi

  info "Установка v${remote_ver} (было v${SCRIPT_VERSION}) → $dest"
  if ! cat "$tmp" > "$dest"; then
    error "Не удалось записать $dest"
    rm -f "$tmp"
    return 1
  fi
  chmod +x "$dest" 2>/dev/null || true
  rm -f "$tmp"
  rm -f "${CACHE_DIR}/updates.cache" 2>/dev/null || true
  unset SCRIPT_PATH
  export SCRIPT_PATH="$dest"
  info "Перезапуск меню..."
  # Фоновый upd_check_bg шлёт USR1 на MENU_PID. После exec PID тот же,
  # а trap ещё не стоит → ash печатает «User defined signal 1» и выходит.
  [ -n "${UPD_JOB:-}" ] && kill "$UPD_JOB" 2>/dev/null || true
  UPD_JOB=""
  trap - USR1 HUP TERM EXIT 2>/dev/null || true
  trap '' USR1
  rm -f "${MENU_PIDFILE:-/tmp/nfqws-menu.pid}" 2>/dev/null || true
  exec sh "$dest"
}

# ---------------------------------------------------------------------------
# 10–14. Утилиты
# ---------------------------------------------------------------------------
DPI_DETECTOR_INSTALL_URL="https://raw.githubusercontent.com/Runnin4ik/dpi-detector/rust/install.sh"
AWG_MANAGER_INSTALL_URL="https://raw.githubusercontent.com/rndnaame/awg-compressed/main/install-compressed.sh"
KEENKIT_INSTALL_URL="https://raw.githubusercontent.com/spatiumstas/KeenKit/main/install.sh"

cleanup_dpi_detector_dupes() {
  local primary="" f
  if [ -x /opt/bin/dpi-detector ]; then
    primary="/opt/bin/dpi-detector"
  elif command -v dpi-detector >/dev/null 2>&1; then
    primary=$(command -v dpi-detector)
  fi
  for f in /tmp/dpi-detector /opt/root/dpi-detector ${HOME:+$HOME/dpi-detector} /tmp/dpi-detector* /opt/root/dpi-detector*; do
    [ -f "$f" ] || continue
    [ -n "$primary" ] && [ "$f" = "$primary" ] && continue
    [ -n "$primary" ] && [ -f "$primary" ] && rm -f "$f" && info "  удалён дубликат: $f"
  done
  # путь основного бинарника не печатаем здесь — его уже показывает menu_dpi_detector
}

menu_dpi_detector() {
  if [ -x /opt/bin/dpi-detector ]; then
    echo
    info "Открываем: 10. dpi-detector"
    info "Локально: /opt/bin/dpi-detector"
    printf '%s\n' "================================================"
    cleanup_dpi_detector_dupes
    if [ -c /dev/tty ]; then
      /opt/bin/dpi-detector </dev/tty
    else
      /opt/bin/dpi-detector
    fi
    return 0
  fi
  # install.sh: DPI_UPX=1|force — сначала *-upx (mips/mipsel/armv7), иначе auto по свободному месту
  info "Установка dpi-detector: принудительно UPX-сборка (DPI_UPX=1)"
  DPI_UPX=1
  export DPI_UPX
  run_menu_remote_sh "10" "dpi-detector" "$DPI_DETECTOR_INSTALL_URL" || return 1
  echo
  info "Очистка дубликатов dpi-detector (/tmp, /opt/root)..."
  cleanup_dpi_detector_dupes
  if [ -x /opt/bin/dpi-detector ]; then
    info "Запуск /opt/bin/dpi-detector ..."
    if [ -c /dev/tty ]; then
      /opt/bin/dpi-detector </dev/tty
    else
      /opt/bin/dpi-detector
    fi
  else
    warn "Бинарник /opt/bin/dpi-detector не найден — запуск пропущен."
  fi
}

# Патч detect_arch в install-compressed.sh: opkg lock → пустой print-architecture;
# доп. разбор src/gz (mipselsf-k3.4) и conf arch.
_patch_awg_install_arch() {
  local f="$1" t
  [ -f "$f" ] || return 1
  # Уже патчили
  grep -q '__nfqws_arch_url_fallback' "$f" 2>/dev/null && return 0
  t="${f}.archfix"
  # Вставить fallback по src/gz сразу после блока «2) /opt/etc/opkg.conf»
  awk '
    { print }
    /# 3\) uname \/ cpuinfo \(mipsel vs mips\)/ && !done {
      print "  # __nfqws_arch_url_fallback: src/gz если opkg lock / нет arch-строк"
      print "  if [ -z \"$A\" ] && [ -f /opt/etc/opkg.conf ]; then"
      print "    _src=$(grep -E \"^src/gz[[:space:]]\" /opt/etc/opkg.conf 2>/dev/null | head -1)"
      print "    case \"$_src\" in"
      print "      *mipselsf*|*mipsel*) A=\"mipsel\" ;;"
      print "      *mipssf*|*/mips-k*|*mips-3*) A=\"mips\" ;;"
      print "      *aarch64*|*arm64*) A=\"aarch64\" ;;"
      print "    esac"
      print "  fi"
      done=1
    }
  ' "$f" > "$t" && mv "$t" "$f"
}


menu_awg_manager() {
  local url="$AWG_MANAGER_INSTALL_URL" tmp rc=0 min_bytes=8000
  echo
  info "Открываем: 11. awg-manager"
  info "Источник: $url"

  _kill_stale_remote_sh
  tmp="/tmp/nfqws-remote-$$.sh"
  trap 'rm -f /tmp/nfqws-remote-$$.sh 2>/dev/null; _run_remote_sh_restore_traps' EXIT INT TERM

  if ! download_sh_validated "$url" "$tmp" "$min_bytes"; then
    error "Не удалось скачать целый скрипт: $url"
    rm -f "$tmp"
    _run_remote_sh_restore_traps
    return 1
  fi

  opkg_kill_others 2>/dev/null || true
  export PATH="/opt/bin:/opt/sbin:/opt/usr/bin:/bin:/sbin:/usr/bin:/usr/sbin:$PATH"
  _patch_awg_install_arch "$tmp"

  if [ -c /dev/tty ]; then
    sh "$tmp" < /dev/tty > /dev/tty 2>&1 || rc=$?
  else
    sh "$tmp" || rc=$?
  fi
  rm -f "$tmp"
  _run_remote_sh_restore_traps
  drain_stdin
  return "$rc"
}

menu_keenkit() {
  if [ -f /opt/keenkit.sh ]; then
    echo
    info "Открываем: 12. KeenKit"
    info "Локально: /opt/keenkit.sh"
    printf '%s\n' "================================================"
    if [ -c /dev/tty ]; then
      sh /opt/keenkit.sh </dev/tty
    else
      sh /opt/keenkit.sh
    fi
    return 0
  fi
  # install.sh KeenKit — короткий bootstrap (~900 Б), скачивает keenkit.sh
  run_menu_remote_sh "12" "KeenKit" "$KEENKIT_INSTALL_URL" 500 || return 1
}
# ---------------------------------------------------------------------------
# 16. TG WS Proxy — Rust (valnesfjord) / Go (spatiumstas feedly)
# ---------------------------------------------------------------------------
TG_WS_PROXY_RS_BIN="/opt/bin/tg-ws-proxy-rs"
TG_WS_PROXY_RS_INIT="/opt/etc/init.d/S99tg-ws-proxy-rs"
TG_WS_PROXY_RS_CONF_DIR="/opt/etc/tg-ws-proxy-rs"
TGWS_RS_INSTALL_URL="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/installer_tgws_rs.sh"
TGWS_GO_INSTALL_URL="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/installer_tgws_go.sh"
TG_WS_PROXY_GO_BIN="/opt/bin/tg-ws-proxy"
TG_WS_PROXY_GO_INIT="/opt/etc/init.d/S99tg-ws-proxy"

is_tg_ws_proxy_rs_installed() { [ -x "$TG_WS_PROXY_RS_BIN" ]; }
is_tg_ws_proxy_go_installed() {
  [ -x "$TG_WS_PROXY_GO_BIN" ] || opkg list-installed 2>/dev/null | grep -q "^tg-ws-proxy "
}

tg_ws_proxy_rs_version() {
  [ -x "$TG_WS_PROXY_RS_BIN" ] || return 1
  "$TG_WS_PROXY_RS_BIN" --version 2>/dev/null | head -1 | \
    sed -n 's/.*[[:space:]]\([0-9][0-9.]*\)[[:space:]]*$/\1/p'
}

tg_ws_proxy_go_version() {
  if opkg list-installed 2>/dev/null | grep -q "^tg-ws-proxy "; then
    opkg list-installed 2>/dev/null | sed -n "s/^tg-ws-proxy - //p" | head -1
    return 0
  fi
  [ -x "$TG_WS_PROXY_GO_BIN" ] || return 1
  echo "installed"
}

menu_tg_ws_proxy() {
  local choice
  echo
  info "TG WS Proxy — выбор реализации"
  echo
  printf "  1) Go  (spatiumstas/feedly)  — рекомендуем: живой список CF с GitHub\n"
  printf "  2) Rust (valnesfjord)        — если CF/default-domains отвечают\n"
  printf "  0) Назад\n"
  echo
  if is_tg_ws_proxy_go_installed; then
    info "Сейчас Go: $(tg_ws_proxy_go_version 2>/dev/null || echo ok)"
  fi
  if is_tg_ws_proxy_rs_installed; then
    info "Сейчас Rust: $(tg_ws_proxy_rs_version 2>/dev/null || echo ok)"
  fi
  ask "Ваш выбор [1]: "
  read_menu choice || choice=1
  case "$choice" in
    ""|1|g|G|go|Go)
      if ! run_menu_remote_sh "16" "TG WS Proxy Go" "$TGWS_GO_INSTALL_URL" 2000; then
        error "Установщик tg-ws-proxy (Go) завершился с ошибкой."
        return 1
      fi
      ;;
    2|r|R|rs|rust|Rust)
      if ! run_menu_remote_sh "16" "TG WS Proxy Rust" "$TGWS_RS_INSTALL_URL" 8000; then
        error "Установщик tg-ws-proxy-rs завершился с ошибкой."
        return 1
      fi
      ;;
    0|q|Q) return 0 ;;
    *) warn "Неизвестный пункт."; return 1 ;;
  esac
}

# совместимость со старым именем
menu_tg_ws_proxy_rs() { menu_tg_ws_proxy; }

remove_tg_ws_proxy_rs() {
  is_tg_ws_proxy_rs_installed || { warn "tg-ws-proxy-rs не установлен."; return 0; }
  [ -x "$TG_WS_PROXY_RS_INIT" ] && "$TG_WS_PROXY_RS_INIT" stop 2>/dev/null
  rm -f "$TG_WS_PROXY_RS_INIT" "$TG_WS_PROXY_RS_BIN"
  info "tg-ws-proxy-rs удалён."
  if [ -d "$TG_WS_PROXY_RS_CONF_DIR" ]; then
    if confirm_no "Удалить конфиг и секрет ($TG_WS_PROXY_RS_CONF_DIR)?"; then
      rm -rf "$TG_WS_PROXY_RS_CONF_DIR"
      info "Каталог $TG_WS_PROXY_RS_CONF_DIR удалён."
    else
      info "Конфиг и секрет оставлены в $TG_WS_PROXY_RS_CONF_DIR."
    fi
  fi
  # install-* содержит копии бинаря — основной расход флеша
  if [ -d /opt/var/tg-ws-proxy-backups ]; then
    if confirm_yes "Удалить бэкапы установки (/opt/var/tg-ws-proxy-backups)?"; then
      rm -rf /opt/var/tg-ws-proxy-backups
      info "Бэкапы установки удалены."
    else
      # оставить только последний install-*
      # shellcheck disable=SC2012
      for old in $(ls -1d /opt/var/tg-ws-proxy-backups/install-* 2>/dev/null | sort -r | tail -n +2); do
        rm -rf "$old"
      done
    fi
  fi
  return 0
}

remove_tg_ws_proxy_go() {
  if ! is_tg_ws_proxy_go_installed; then
    warn "tg-ws-proxy (Go) не установлен."
    return 0
  fi
  [ -x "$TG_WS_PROXY_GO_INIT" ] && "$TG_WS_PROXY_GO_INIT" stop 2>/dev/null
  if opkg list-installed 2>/dev/null | grep -q "^tg-ws-proxy "; then
    opkg remove tg-ws-proxy 2>/dev/null || true
  fi
  rm -f "$TG_WS_PROXY_GO_BIN" "$TG_WS_PROXY_GO_INIT" 2>/dev/null
  info "tg-ws-proxy (Go) удалён."
  if [ -d /opt/etc/tg-ws-proxy ]; then
    if confirm_no "Удалить конфиг и секрет (/opt/etc/tg-ws-proxy)?"; then
      rm -rf /opt/etc/tg-ws-proxy
      info "Каталог /opt/etc/tg-ws-proxy удалён."
    else
      info "Конфиг оставлен в /opt/etc/tg-ws-proxy."
    fi
  fi
  return 0
}



# 13. usque-keenetic  (installer_usque.sh in this repo)
USQUE_INSTALL_URL="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/installer_usque.sh"

menu_usque_keenetic() {
  # min=2000: installer_usque.sh ~5 КБ
  if ! run_menu_remote_sh "13" "usque-keenetic" "$USQUE_INSTALL_URL" 2000; then
    error "Установщик usque-keenetic завершился с ошибкой."
    return 1
  fi
  refresh_opkg_cache 2>/dev/null || true
}

# 9. Discord: все пакеты в nfqws2 (nfqws2_fullsession.sh)
FULLSESSION_URL="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/nfqws2_fullsession.sh"
FULLSESSION_LOCAL="/opt/etc/nfqws2-fullsession/nfqws2-fullsession.sh"

menu_discord_fullsession() {
  if ! is_installed "nfqws2-keenetic"; then
    warn "Нужен nfqws2-keenetic (v2)."
    if confirm_yes "Перейти к установке?"; then
      menu_install_nfqws
    fi
    return 1
  fi
  if run_menu_remote_sh "9" "$LBL_DISCORD" "$FULLSESSION_URL" 2000; then
    return 0
  fi
  if [ -x "$FULLSESSION_LOCAL" ]; then
    warn "Свежую версию скачать не удалось — запускаем установленную копию."
    if [ -c /dev/tty ]; then
      sh "$FULLSESSION_LOCAL" < /dev/tty > /dev/tty 2>&1 || true
    else
      sh "$FULLSESSION_LOCAL" || true
    fi
    drain_stdin
    return 0
  fi
  error "Скрипт фикса Discord недоступен."
  return 1
}

# 17. firc — точечная маршрутизация по доменам (FakeIP)
# Установка только через installer_firc.sh (repo.hoaxisr.ru → opkg install firc)
FIRC_INSTALL_URL="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/installer_firc.sh"

menu_firc() {
  if ! run_menu_remote_sh "17" "firc" "$FIRC_INSTALL_URL" 2000; then
    error "Установщик firc завершился с ошибкой."
    return 1
  fi
  refresh_opkg_cache 2>/dev/null || true
}

# 18. warpscout — поиск эндпоинтов Cloudflare WARP (AmneziaWG)
WARPSCOUT_INSTALL_URL="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/installer_warpscout.sh"

menu_warpscout() {
  if ! run_menu_remote_sh "18" "warpscout" "$WARPSCOUT_INSTALL_URL" 2000; then
    error "Установщик warpscout завершился с ошибкой."
    return 1
  fi
}

# 19. Antiscan — блокировка сканеров портов (https://github.com/dimon27254/antiscan)
# Установка через installer_antiscan.sh (opkg-репозиторий Antiscan)
ANTISCAN_INSTALL_URL="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/installer_antiscan.sh"

menu_antiscan() {
  if ! run_menu_remote_sh "19" "Antiscan" "$ANTISCAN_INSTALL_URL" 2000; then
    error "Установщик Antiscan завершился с ошибкой."
    return 1
  fi
  refresh_opkg_cache 2>/dev/null || true
}

# 20. keenloom — менеджер TURN-туннелей MRTT/qWDTT (https://github.com/nikpsov/keenloom)
KEENLOOM_INSTALL_URL="${KEENLOOM_INSTALL_URL:-https://nikpsov.github.io/keenloom/install.sh}"

menu_keenloom() {
  echo
  printf '%s\n' "${BOLD}Менеджер TURN-туннелей${NC}"
  printf '%s\n' "(клиент и сервер MRTT 1.5 и qWDTT / WDTT)"
  printf '%s\n' "для роутеров Netcraze под Entware (KeeneticOS 5.x)"
  echo
  if ! confirm_yes "Продолжить установку"; then
    info "Отменено."
    return 0
  fi
  if ! run_menu_remote_sh "20" "keenloom" "$KEENLOOM_INSTALL_URL" 800; then
    error "Установщик keenloom завершился с ошибкой."
    return 1
  fi
  refresh_opkg_cache 2>/dev/null || true
}

XKEEN_INSTALL_URL="${XKEEN_INSTALL_URL:-https://raw.githubusercontent.com/jameszeroX/XKeen/main/install.sh}"

menu_xkeen() {
  local old_pwd
  echo
  printf '%s\n' "${BOLD}XKeen (jameszeroX)${NC}"
  printf '%s\n' "Менеджер прокси-ядер Xray / Mihomo для Keenetic / Netcraze (Entware)"
  echo
  if ! confirm_yes "Продолжить установку"; then
    info "Отменено."
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1; then
    info "Установка зависимостей (curl, tar)..."
    opkg update && opkg install curl tar || {
      error "Не удалось установить curl / tar."
      return 1
    }
  fi
  old_pwd=$(pwd 2>/dev/null || echo "/")
  cd /tmp 2>/dev/null || true
  if ! run_menu_remote_sh "21" "XKeen" "$XKEEN_INSTALL_URL" 500; then
    cd "$old_pwd" 2>/dev/null || true
    error "Установщик XKeen завершился с ошибкой."
    return 1
  fi
  cd "$old_pwd" 2>/dev/null || true
  refresh_opkg_cache 2>/dev/null || true
}

menu_magitrickle() {
  echo
  info "MagiTrickle"
  refresh_opkg_cache

  if is_installed "magitrickle"; then
    info "Пакет установлен — обновление..."
    opkg update
    opkg install magitrickle
    if [ -x /opt/etc/init.d/S99magitrickle ]; then
      /opt/etc/init.d/S99magitrickle restart
      info "Сервис перезапущен: /opt/etc/init.d/S99magitrickle restart"
    else
      warn "Init-скрипт /opt/etc/init.d/S99magitrickle не найден."
    fi
    info "Обновление завершено."
  else
    info "Пакет не установлен — установка..."
    confirm_yes "Добавить репозиторий MagiTrickle и установить пакет?" || { info "Отменено."; return 0; }
    info "Добавление репозитория..."
    if command -v wget >/dev/null 2>&1; then
      wget -qO- http://bin.magitrickle.dev/packages/add_repo.sh | sh || return 1
    elif command -v curl >/dev/null 2>&1; then
      curl -fsSL http://bin.magitrickle.dev/packages/add_repo.sh | sh || return 1
    else
      error "Нужны wget или curl."
      return 1
    fi
    opkg update
    opkg install magitrickle
    if [ -x /opt/etc/init.d/S99magitrickle ]; then
      /opt/etc/init.d/S99magitrickle start
      info "Сервис запущен: /opt/etc/init.d/S99magitrickle start"
    else
      warn "Init-скрипт /opt/etc/init.d/S99magitrickle не найден."
    fi
    info "Установка завершена."
  fi

  echo
  printf '%s\n' "${BOLD}Управление сервисом${NC}"
  cat << 'EOF'
/opt/etc/init.d/S99magitrickle (start | stop | restart | status)
EOF
}

# ---------------------------------------------------------------------------
# 15. telemt / telemt-panel — installer_telemt.sh
# ---------------------------------------------------------------------------
TELEMT_BUNDLE_URL="https://raw.githubusercontent.com/rndnaame/nfqws-menu/main/installer_telemt.sh"


is_telemt_installed() {
  [ -x /opt/usr/bin/telemt ] || [ -x /opt/etc/init.d/S99telemt ] || \
    [ -d /opt/etc/telemt ] || [ -x /opt/sbin/telemt-panel ] || \
    [ -x /opt/etc/init.d/S99telemt-panel ] || [ -d /opt/etc/telemt-panel ]
}

remove_telemt() {
  echo
  info "Удаление telemt / telemt-panel..."
  /opt/etc/init.d/S99telemt-panel stop 2>/dev/null || true
  /opt/etc/init.d/S99telemt stop 2>/dev/null || true
  rm -f /opt/etc/init.d/S99telemt /opt/etc/init.d/S99telemt-panel
  rm -f /opt/usr/bin/telemt /opt/sbin/telemt-panel
  rm -rf /opt/etc/telemt /opt/etc/telemt-panel
  rm -rf /opt/tmp/telemt_dl /opt/tmp/telemt-panel-install
  rm -rf /tmp/telemt_dl /tmp/telemt-panel-dl
  rm -f /tmp/log/telemt.log /tmp/cache/beobachten.txt
  info "telemt / telemt-panel удалены."
}

menu_telemt() {
  run_menu_remote_sh "15" "telemt / telemt-panel" "$TELEMT_BUNDLE_URL" 2000 || return 1
}


# ---------------------------------------------------------------------------
# 88. Удаление
# ---------------------------------------------------------------------------
remove_backups() {
  local dirs="/opt/etc/nfqws /opt/etc/nfqws2 /opt/etc/nfqws2/lists"
  local f count=0 found=""

  echo
  info "Поиск резервных копий (.bak.* , *.conf-opkg , *.list-opkg)..."
  for d in $dirs; do
    [ -d "$d" ] || continue
    for f in "$d"/*.bak.* "$d"/*.conf-opkg "$d"/*.list-opkg; do
      [ -f "$f" ] || continue
      found="$found $f"
    done
  done
  if [ -z "$found" ]; then
    info "Резервные копии не найдены."
    return 0
  fi
  for f in $found; do
    echo "  $f"
    count=$((count + 1))
  done
  echo
  if confirm_no "Удалить найденные файлы ($count шт.)?"; then
    for f in $found; do
      rm -f "$f" && info "  удалён: $f" || warn "  не удалось: $f"
    done
    info "Готово."
  else
    info "Отменено."
  fi
}

is_dpi_detector_installed() {
  [ -x /opt/bin/dpi-detector ] || command -v dpi-detector >/dev/null 2>&1
}

dpi_detector_version() {
  local bin
  if [ -x /opt/bin/dpi-detector ]; then
    bin="/opt/bin/dpi-detector"
  elif command -v dpi-detector >/dev/null 2>&1; then
    bin=$(command -v dpi-detector)
  else
    return 1
  fi
  "$bin" --version 2>/dev/null | head -1 | \
    sed -n 's/.*dpi-detector[[:space:]]\+\([^[:space:]]*\).*/\1/p'
}

remove_dpi_detector() {
  local paths="/opt/bin/dpi-detector /tmp/dpi-detector" f found=0
  [ -n "$HOME" ] && paths="$paths $HOME/dpi-detector"
  for f in $paths; do
    [ -f "$f" ] && rm -f "$f" && info "  удалён: $f" && found=1
  done
  f=$(command -v dpi-detector 2>/dev/null || true)
  [ -n "$f" ] && [ -f "$f" ] && rm -f "$f" && info "  удалён: $f" && found=1
  if [ "$found" -eq 0 ]; then
    warn "dpi-detector не найден."
  else
    info "dpi-detector удалён."
  fi
}

is_awg_manager_installed() {
  is_installed "awg-manager" || [ -d /opt/etc/awg-manager ]
}

# UPX/сжатая сборка awg-manager: размер заметно меньше «толстой» (~13–26M).
# На mipsel UPX бывает ~8–11M — порог 10M ошибочно считал 10.6M «не UPX» и
# пропускал шаг 4/6 в menu U. Порог 14M: ниже типичной full-сборки.
# (awg-compressed build_kind_label по-прежнему может писать просто «10.6M».)
AWG_UPX_SIZE_MAX=14680064

is_awg_manager_upx() {
  local bin b
  is_awg_manager_installed || return 1
  for bin in \
    /opt/sbin/awg-manager \
    /opt/bin/awg-manager \
    /opt/etc/awg-manager/awg-manager
  do
    [ -f "$bin" ] || continue
    b=$(wc -c < "$bin" 2>/dev/null | tr -d ' \t\n')
    case "$b" in ''|*[!0-9]*) continue ;; esac
    # валидный ELF/бинарь и меньше порога full
    [ "$b" -gt 100000 ] && [ "$b" -lt "$AWG_UPX_SIZE_MAX" ] && return 0
  done
  return 1
}

# Версия Development build (tag latest у hoaxisr/awg-manager), напр. 2.22.0+r2
awg_dev_remote_ver() {
  local json name ver url
  command -v curl >/dev/null 2>&1 || return 1
  for url in \
    "https://api.github.com/repos/hoaxisr/awg-manager/releases/tags/latest" \
    "https://ghproxy.net/https://api.github.com/repos/hoaxisr/awg-manager/releases/tags/latest"
  do
    json=$(curl -fsS -m 12 -H 'Accept: application/vnd.github+json' "$url" 2>/dev/null) || continue
    name=$(printf '%s' "$json" | grep -oE 'awg-manager_[^"_[:space:]]+_aarch64-3\.10-kn\.ipk' | head -1)
    [ -z "$name" ] && name=$(printf '%s' "$json" | grep -oE 'awg-manager_[^"_[:space:]]+\.ipk' | head -1)
    [ -n "$name" ] || continue
    ver=$(printf '%s' "$name" | sed -e 's/^awg-manager_//' -e 's/_aarch64-3\.10-kn\.ipk$//' -e 's/_mipsel-3\.4-kn\.ipk$//' -e 's/_mips-3\.4-kn\.ipk$//' -e 's/%2[Bb]/+/g')
    [ -n "$ver" ] || continue
    printf '%s' "$ver"
    return 0
  done
  return 1
}

# Сравнение версий awg с учётом +rN (2.22.0+r2 > 2.22.0+r1 > 2.22.0).
# ver_norm отрезает +r → для Dev-канала нельзя.
ver_gt_awg() {
  local a b ab bb ar br
  a="$1"; b="$2"
  [ -n "$a" ] && [ -n "$b" ] || return 1
  [ "$a" = "$b" ] && return 1
  ab=$(printf '%s' "$a" | sed 's/+.*//')
  bb=$(printf '%s' "$b" | sed 's/+.*//')
  if [ "$ab" != "$bb" ]; then
    ver_gt "$ab" "$bb"
    return $?
  fi
  ar=$(printf '%s' "$a" | sed -n 's/.*+[rR]*\([0-9][0-9]*\).*/\1/p')
  br=$(printf '%s' "$b" | sed -n 's/.*+[rR]*\([0-9][0-9]*\).*/\1/p')
  ar=${ar:-0}; br=${br:-0}
  [ "$ar" -gt "$br" ] 2>/dev/null
}

# Актуальная remote-версия для канала установленного awg-manager.
# stable → releases/latest (redirect + API fallback); Dev (+r) → tag latest.
awg_manager_remote_ver() {
  local cur rem json name ver url
  cur=$(pkg_version "awg-manager" 2>/dev/null || true)
  case "$cur" in
    *+*)
      awg_dev_remote_ver
      return $?
      ;;
  esac
  # 1) redirect /releases/latest (как upd_release_tag)
  rem=$(upd_release_tag "hoaxisr/awg-manager" 2>/dev/null) || rem=""
  if [ -n "$rem" ]; then
    printf '%s' "$rem"
    return 0
  fi
  # 2) API /releases/latest (часто живёт, когда redirect github.com режется)
  command -v curl >/dev/null 2>&1 || return 1
  for url in \
    "https://api.github.com/repos/hoaxisr/awg-manager/releases/latest" \
    "https://ghproxy.net/https://api.github.com/repos/hoaxisr/awg-manager/releases/latest"
  do
    json=$(curl -fsS -m 12 -H 'Accept: application/vnd.github+json' "$url" 2>/dev/null) || continue
    ver=$(printf '%s' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
    [ -n "$ver" ] || continue
    printf '%s' "$ver" | sed 's/^v//'
    return 0
  done
  return 1
}

# Нужно ли тянуть UPX awg-manager: remote новее local (по каналу stable/dev).
# Если live GitHub недоступен — берём версию из UPD_CACHE (тот же источник, что ⭡ в UI).
awg_manager_upx_needs_update() {
  local cur rem
  cur=$(pkg_version "awg-manager" 2>/dev/null || true)
  [ -n "$cur" ] || return 0
  rem=$(awg_manager_remote_ver 2>/dev/null || true)
  if [ -z "$rem" ]; then
    rem=$(upd_remote "awg-manager" 2>/dev/null || true)
  fi
  [ -n "$rem" ] || return 1
  [ "$cur" = "$rem" ] && return 1
  case "$cur" in
    *+*)
      case "$rem" in
        *+*) ver_gt_awg "$rem" "$cur" 2>/dev/null && return 0 ;;
        *) return 1 ;;
      esac
      ;;
    *)
      case "$rem" in
        *+*) return 1 ;;
        *) ver_gt "$rem" "$cur" 2>/dev/null && return 0 ;;
      esac
      ;;
  esac
  return 1
}

# sing-box (≤.40) или awgm-box (≥41, https://github.com/hoaxisr/awgm-box)
has_awg_singbox() {
  local d="/opt/etc/awg-manager/singbox"
  [ -x "$d/awgm-box" ] || [ -f "$d/awgm-box" ] ||     [ -x "$d/sing-box" ] || [ -f "$d/sing-box" ]
}

# Путь к бинарнику SB/awgm-box (первый существующий).
awg_singbox_bin() {
  local d="/opt/etc/awg-manager/singbox" b
  for b in awgm-box sing-box; do
    if [ -x "$d/$b" ] || [ -f "$d/$b" ]; then
      printf '%s\n' "$d/$b"
      return 0
    fi
  done
  return 1
}

singbox_local_version() {
  local d="/opt/etc/awg-manager/singbox" meta v="" bin
  for meta in "$d/awgm-box.meta.json" "$d/sing-box.meta.json"; do
    [ -f "$meta" ] || continue
    v=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$meta" 2>/dev/null | head -1)
    [ -n "$v" ] && break
  done
  if [ -z "$v" ]; then
    bin=$(awg_singbox_bin 2>/dev/null) || true
    if [ -n "$bin" ] && [ -x "$bin" ]; then
      v=$("$bin" version 2>/dev/null | head -1 | \
        sed -n 's/.*\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][^[:space:]]*\).*/\1/p')
      # awgm-box иногда только номер релиза (41)
      [ -z "$v" ] && v=$("$bin" version 2>/dev/null | head -1 | tr -d '\r' | awk '{print $NF}')
    fi
  fi
  [ -n "$v" ] && printf '%s\n' "$v"
}

# Прогон awg-compressed: awg новее ИЛИ есть sing-box (иначе SB не обновляется при актуальном awg).
awg_upx_auto_needed() {
  awg_manager_upx_needs_update && return 0
  has_awg_singbox && return 0
  return 1
}


# Тихое обновление UPX awg-manager (без меню / без вопросов на tty).
update_awg_manager_upx_auto() {
  local url="${AWG_MANAGER_INSTALL_URL:-https://raw.githubusercontent.com/rndnaame/awg-compressed/main/install-compressed.sh}"
  local tmp rc=0 min_bytes=8000 sb_env=0 log="/tmp/nfqws-awg-upx.$$.log"
  local ver_before ver_after

  ver_before=$(pkg_version "awg-manager" 2>/dev/null || true)
  _kill_stale_remote_sh 2>/dev/null || true
  tmp="/tmp/nfqws-remote-$$.sh"
  trap 'rm -f /tmp/nfqws-remote-$$.sh 2>/dev/null; _run_remote_sh_restore_traps' EXIT INT TERM

  if ! download_sh_validated "$url" "$tmp" "$min_bytes"; then
    error "Не удалось скачать install-compressed.sh"
    rm -f "$tmp"
    _run_remote_sh_restore_traps
    return 1
  fi

  opkg_kill_others 2>/dev/null || true
  export PATH="/opt/bin:/opt/sbin:/opt/usr/bin:/bin:/sbin:/usr/bin:/usr/sbin:$PATH"
  _patch_awg_install_arch "$tmp" 2>/dev/null || true

  # Жёстко: ask/yes_no без /dev/tty (default из 2-го аргумента)
  awk '
    BEGIN { skip = 0 }
    /^ask\(\) \{/ {
      print "ask() { answer=\"$2\"; [ -z \"$answer\" ] && answer=\"\"; echo \"$answer\"; }"
      skip = 1; next
    }
    /^yes_no\(\) \{/ {
      print "yes_no() {"
      print "  case \"$2\" in y|Y|yes|YES) echo 1 ;; *) echo 0 ;; esac"
      print "}"
      skip = 1; next
    }
    skip {
      if (/^\}/) skip = 0
      next
    }
    { print }
  ' "$tmp" > "${tmp}.ni" && mv "${tmp}.ni" "$tmp"

  # Есть sing-box / awgm-box → обновлять оба (INSTALL_SB=1)
  if has_awg_singbox; then
    sb_env=1
  fi

  # без tty: installer не должен спрашивать
  INSTALL_AWG=1 INSTALL_SB="$sb_env" sh "$tmp" </dev/null >"$log" 2>&1 || rc=$?

  refresh_opkg_cache 2>/dev/null || true
  ver_after=$(pkg_version "awg-manager" 2>/dev/null || true)

  # installer иногда exit 1 после успешного opkg install — смотрим версию и лог
  if [ -n "$ver_after" ] && [ -n "$ver_before" ] && [ "$ver_after" != "$ver_before" ]; then
    rc=0
  elif grep -qE 'Готово|installed successfully|→ .* \(upgrade\)|→ .* \(install\)' "$log" 2>/dev/null; then
    rc=0
  fi

  if [ "$rc" -ne 0 ]; then
    warn "awg-compressed: ошибка (код $rc), хвост лога:"
    tail -20 "$log" 2>/dev/null || true
  else
    [ -n "$ver_after" ] && [ "$ver_after" != "$ver_before" ] && \
      info "    awg-manager: ${ver_before:-?} → $ver_after"
    if grep -qE 'sing-box:.*\(upgrade\)|sing-box:.*\(install\)|sing-box:.*→|awgm-box' "$log" 2>/dev/null; then
      _sbl=$(grep -E 'sing-box:|awgm-box' "$log" 2>/dev/null | tail -1 | tr -d '\r')
      [ -n "$_sbl" ] && info "    $_sbl"
    fi
  fi

  rm -f "$tmp" "$log"
  _run_remote_sh_restore_traps
  drain_stdin 2>/dev/null || true
  return "$rc"
}


# opkg update/upgrade без простыни Downloading… (лог при ошибке).
_opkg_quiet() {
  local log="/tmp/nfqws-opkg-quiet.$$.log" rc=0
  "$@" >"$log" 2>&1
  rc=$?
  if [ "$rc" -eq 0 ]; then
    rm -f "$log"
    return 0
  fi
  warn "команда failed ($rc): $*"
  tail -25 "$log" 2>/dev/null || true
  rm -f "$log"
  return "$rc"
}

# opkg update: код ≠0 если хоть один feed упал. Для U достаточно,
# если основной list/entware обновился или в логе есть Updated list.
_opkg_update_soft() {
  local log="/tmp/nfqws-opkg-quiet.$$.log" rc=0
  opkg update >"$log" 2>&1
  rc=$?
  if [ "$rc" -eq 0 ]; then
    rm -f "$log"
    return 0
  fi
  if grep -q 'Updated list of available packages' "$log" 2>/dev/null; then
    # частичный успех (часто падает только bin.entware, keendev/nfqws ok)
    warn "opkg update: частичный сбой (код $rc), часть репозиториев обновлена"
    grep -E 'Failed|\*\*\*|Collected errors' "$log" 2>/dev/null | tail -8 || true
    rm -f "$log"
    return 0
  fi
  warn "opkg update failed ($rc)"
  tail -25 "$log" 2>/dev/null || true
  rm -f "$log"
  return "$rc"
}

# opkg upgrade с отчётом: какие пакеты обновились (без простыни Downloading).
# Печатает строки «  name  old → new»; код возврата — как у opkg.
_opkg_upgrade_report() {
  local log="/tmp/nfqws-opkg-upg.$$.log" rc=0 n=0 line pkg old new
  opkg upgrade >"$log" 2>&1
  rc=$?

  if [ "$rc" -ne 0 ]; then
    warn "opkg upgrade failed ($rc)"
    tail -30 "$log" 2>/dev/null || true
    rm -f "$log"
    return "$rc"
  fi

  # Типичная строка Entware/OpenWrt:
  #   Upgrading curl on root from 8.5.0-1 to 8.11.0-1...
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      Upgrading\ *)
        pkg=$(printf '%s\n' "$line" | awk '{print $2}')
        old=$(printf '%s\n' "$line" | sed -n 's/.* from \([^ ]*\) to .*/\1/p')
        new=$(printf '%s\n' "$line" | sed -n 's/.* to \([^ ]*\).*/\1/p' | sed 's/\.\.\.$//')
        if [ -n "$pkg" ]; then
          if [ -n "$old" ] && [ -n "$new" ]; then
            printf '      %s  %s → %s\n' "$pkg" "$old" "$new"
          else
            printf '      %s\n' "$pkg"
          fi
          n=$((n + 1))
        fi
        ;;
      Installing\ *)
        # новая зависимость при upgrade
        pkg=$(printf '%s\n' "$line" | awk '{print $2}')
        [ -n "$pkg" ] && printf '      %s  (install)\n' "$pkg" && n=$((n + 1))
        ;;
    esac
  done < "$log"

  if [ "$n" -eq 0 ]; then
    info "    пакеты не менялись (уже актуальны)"
  else
    info "    обновлено пакетов: $n"
  fi
  rm -f "$log"
  return 0
}



remove_awg_manager() {
  if is_installed "awg-manager"; then
    opkg remove awg-manager 2>/dev/null || opkg remove --autoremove awg-manager 2>/dev/null || true
  fi
  [ -d /opt/etc/awg-manager ] && rm -rf /opt/etc/awg-manager && info "  удалён каталог: /opt/etc/awg-manager"
  info "awg-manager удалён."
}

remove_usque_keenetic() {
  if is_installed "usque-keenetic"; then
    opkg remove --autoremove usque-keenetic 2>/dev/null || true
    info "usque-keenetic удалён."
  else
    warn "usque-keenetic не установлен."
  fi
  [ -f /opt/etc/opkg/usque-keenetic.conf ] && rm -f /opt/etc/opkg/usque-keenetic.conf && info "  удалён: /opt/etc/opkg/usque-keenetic.conf"
}

remove_firc() {
  if is_installed "firc"; then
    [ -x /opt/etc/init.d/S99firc ] && /opt/etc/init.d/S99firc stop 2>/dev/null || true
    opkg remove --autoremove firc 2>/dev/null || opkg remove firc 2>/dev/null || true
    info "firc удалён."
  else
    warn "firc не установлен."
  fi
  # /opt/etc/opkg/awg_manager.conf общий с awg-manager — не трогаем
}

remove_keenloom() {
  if is_installed "keenloom"; then
    [ -x /opt/etc/init.d/S99keenloom ] && /opt/etc/init.d/S99keenloom stop 2>/dev/null || true
    opkg remove --autoremove keenloom 2>/dev/null || opkg remove keenloom 2>/dev/null || true
    info "keenloom удалён (конфиги /opt/etc/keenloom сохранены)."
    if confirm_no "Удалить также настройки, ядра и feed opkg?"; then
      rm -rf /opt/etc/keenloom /opt/lib/keenloom /opt/etc/opkg/keenloom.conf 2>/dev/null || true
      info "  полное удаление выполнено."
    fi
  else
    warn "keenloom не установлен."
  fi
}


remove_keenkit() {
  if [ -f /opt/keenkit.sh ]; then
    rm -f /opt/keenkit.sh && info "  удалён: /opt/keenkit.sh"
    info "KeenKit удалён."
  else
    warn "KeenKit не найден (/opt/keenkit.sh)."
  fi
}

remove_magitrickle() {
  if is_installed "magitrickle"; then
    [ -x /opt/etc/init.d/S99magitrickle ] && /opt/etc/init.d/S99magitrickle stop 2>/dev/null || true
    opkg remove magitrickle 2>/dev/null || opkg remove --autoremove magitrickle 2>/dev/null || true
    info "magitrickle удалён."
  else
    warn "magitrickle не установлен."
  fi
  if [ -f /opt/etc/opkg/magitrickle.conf ]; then
    echo
    if confirm_no "Удалить репозиторий MagiTrickle (/opt/etc/opkg/magitrickle.conf)?"; then
      rm -f /opt/etc/opkg/magitrickle.conf && info "  удалён: /opt/etc/opkg/magitrickle.conf"
    else
      info "Репозиторий MagiTrickle оставлен."
    fi
  fi
}

remove_opera_proxy() {
  if is_installed "opera-proxy"; then
    [ -x /opt/etc/init.d/S99opera-proxy ] && /opt/etc/init.d/S99opera-proxy stop 2>/dev/null || true
    [ -x /opt/etc/init.d/S80opera-proxy ] && /opt/etc/init.d/S80opera-proxy stop 2>/dev/null || true
    opkg remove opera-proxy 2>/dev/null || opkg remove --autoremove opera-proxy 2>/dev/null || true
    info "opera-proxy удалён."
  else
    warn "opera-proxy не установлен."
  fi
  if [ -f /opt/etc/opkg/sw.ext.io.conf ]; then
    echo
    if confirm_no "Удалить репозиторий opera-proxy (/opt/etc/opkg/sw.ext.io.conf)?"; then
      rm -f /opt/etc/opkg/sw.ext.io.conf && info "  удалён: /opt/etc/opkg/sw.ext.io.conf"
    else
      info "Репозиторий opera-proxy оставлен."
    fi
  fi
}

# ---------------------------------------------------------------------------
# 7. Смена активных fake:blob
# ---------------------------------------------------------------------------
nfqws_blobs_dir() {
  case "$1" in
    1) echo "/opt/etc/nfqws" ;;
    2) echo "/opt/etc/nfqws2/blobs" ;;
  esac
}

# map_file: name|basename
# list_file: idx|section|name|basename
# Один проход awk: секции + --blob= + fake:blob= (без grep/fork на каждую строку)
parse_fake_blobs() {
  local conf="$1"
  local map_file="$2"
  local list_file="$3"

  : > "$map_file"
  : > "$list_file"
  [ -f "$conf" ] || return 1

  # BusyBox/mawk-совместимый однопроходный разбор
  awk -v mapf="$map_file" -v listf="$list_file" '
  function basename(p,   n, a) {
    gsub(/["\047]/, "", p)
    if (p ~ /^0[xX]*/) return "(hex)"
    n = split(p, a, "/")
    return (n > 0 && a[n] != "") ? a[n] : p
  }
  BEGIN {
    cur = "?"
    idx = 0
  }
  {
    line = $0

    # Секции NFQWS_*ARGS*
    if (match(line, /^(NFQWS_BASE_ARGS|NFQWS_ARGS_QUIC|NFQWS_ARGS_UDP|NFQWS_ARGS_CUSTOM|NFQWS_EXTRA_ARGS|NFQWS_ARGS)=/)) {
      cur = substr(line, 1, RLENGTH - 1)
    }

    # Токены --blob=name:path (пробелы/табы как разделители)
    n = split(line, tok, /[ \t]+/)
    for (i = 1; i <= n; i++) {
      if (tok[i] ~ /^--blob=/) {
        rest = substr(tok[i], 8)   # после --blob=
        colon = index(rest, ":")
        if (colon < 1) continue
        name = substr(rest, 1, colon - 1)
        path = substr(rest, colon + 1)
        sub(/^@/, "", path)
        gsub(/["\047]/, "", path)
        if (name == "") continue
        base = basename(path)
        if (!(name in blobmap)) {
          blobmap[name] = base
          # порядок map не важен — пишем в END
        }
      }
    }

    # fake:blob=NAME (не hex) — basename резолвим в END (после всего map)
    if (index(line, "fake:blob=") == 0) next
    tmp = line
    while (match(tmp, /fake:blob=[^: \t"]+/)) {
      fb = substr(tmp, RSTART, RLENGTH)
      name = substr(fb, 11)   # после fake:blob=
      tmp = substr(tmp, RSTART + RLENGTH)
      if (name == "" || name ~ /^0[xX]/) continue
      if (name in seen) continue
      seen[name] = 1
      idx++
      order[idx] = name
      sec[name] = cur
    }
  }
  END {
    for (name in blobmap)
      print name "|" blobmap[name] > mapf
    close(mapf)
    for (i = 1; i <= idx; i++) {
      name = order[i]
      base = (name in blobmap) ? blobmap[name] : "(нет --blob= / встроенный)"
      print i "|" sec[name] "|" name "|" base > listf
    }
    close(listf)
    exit (idx > 0 ? 0 : 1)
  }
  ' "$conf"
}

list_repo_blobs() {
  # 1) strategies/blobs/SHA256SUMS  2) GitHub API  3) встроенный fallback
  local cache="/tmp/nfqws-repo-blobs.list"
  local now age=999999 list

  now=$(date +%s 2>/dev/null || echo 0)
  if [ -f "$cache" ]; then
    age=$((now - $(stat -c %Y "$cache" 2>/dev/null || echo 0)))
  fi
  if [ -f "$cache" ] && [ "$age" -lt 3600 ] && [ -s "$cache" ]; then
    cat "$cache"
    return 0
  fi

  if ensure_blobs_sha256sums; then
    list=$(awk 'NF >= 2 {
      n = $2
      sub(/.*\//, "", n)
      if (n ~ /\.bin$/) print n
    }' "$BLOBS_SHA256SUMS_CACHE" 2>/dev/null | sort -u)
    if [ -n "$list" ]; then
      printf '%s\n' "$list" > "$cache"
      cat "$cache"
      return 0
    fi
  fi

  if fetch_url "${STRATEGIES_API}/blobs" 2>/dev/null | \
      grep -oE '"name":[[:space:]]*"[^"]+\.bin"' | \
      sed 's/.*"\([^"]*\.bin\)".*/\1/' | sort -u > "$cache" && [ -s "$cache" ]; then
    cat "$cache"
    return 0
  fi

  printf '%s\n' \
    quic_initial_steamcommunity_com.bin quic_initial_4pda_to.bin \
    quic_initial_4pda_to.bin quic_initial_5ka_ru.bin quic_initial_rutube_ru.bin \
    quic_initial_steamcommunity_com.bin quic_initial_tencent_com.bin \
    quic_initial_www_google_com.bin \
    stun.bin stun2.bin \
    tls_clienthello_4pda_to.bin tls_clienthello_5ka_ru.bin \
    tls_clienthello_max_ru.bin tls_clienthello_sochi_park.bin \
    tls_clienthello_www_google_com.bin
}


menu_change_fake_blob() {
  need_nfqws_installed || return 0
  pick_nfqws_ver 0 || { warn "Отменено."; return 0; }

  local conf blobs_dir map_file list_file
  conf=$(nfqws_conf_path "$NFQWS_VER")
  blobs_dir=$(nfqws_blobs_dir "$NFQWS_VER")
  if [ ! -f "$conf" ]; then
    error "Конфиг $conf не найден."
    return 0
  fi

  map_file="/tmp/nfqws-fakeblob-map-$$"
  list_file="/tmp/nfqws-fakeblob-list-$$"

  echo
  info "Анализ конфига: $conf"
  if ! parse_fake_blobs "$conf" "$map_file" "$list_file"; then
    warn "В конфиге не найдено использований fake:blob=NAME: (кроме hex)."
    rm -f "$map_file" "$list_file"
    return 0
  fi

  echo
  printf '%s\n' "${BOLD}Сейчас в конфиге найдены следующие fake:blob:${NC}"
  local last_sec="" idx sec name base
  while IFS='|' read -r idx sec name base; do
    if [ "$sec" != "$last_sec" ]; then
      echo
      printf '%s\n' "${CYAN}${sec}${NC}"
      last_sec=$sec
    fi
    printf '  [%s] %s (%s)\n' "$idx" "$name" "$base"
  done < "$list_file"
  echo

  ask "Какой из найденных fake:blob требуется заменить? (номер / Enter = отмена): "
  read -r choice
  case "$choice" in
    ''|0|q|Q|н|Н) info "Отменено."; rm -f "$map_file" "$list_file"; return 0 ;;
  esac
  if ! echo "$choice" | grep -qE '^[0-9]+$'; then
    warn "Нужен номер."
    rm -f "$map_file" "$list_file"
    return 0
  fi

  local sel_line sel_name sel_base sel_sec
  sel_line=$(grep -E "^${choice}\|" "$list_file" | head -1)
  if [ -z "$sel_line" ]; then
    warn "Номер $choice не найден в списке."
    rm -f "$map_file" "$list_file"
    return 0
  fi
  sel_sec=$(echo "$sel_line" | cut -d'|' -f2)
  sel_name=$(echo "$sel_line" | cut -d'|' -f3)
  sel_base=$(echo "$sel_line" | cut -d'|' -f4)

  info "Выбрано: [$choice] $sel_name ($sel_base) в $sel_sec"

  echo
  printf '%s\n' "${BOLD}Доступные blob-файлы для замены (--blob=${sel_name}:...):${NC}"
  echo

  local i=1 b cand_file="/tmp/nfqws-blob-cands-$$"
  : > "$cand_file"

  if [ -d "$blobs_dir" ]; then
    for b in "$blobs_dir"/*.bin; do
      [ -f "$b" ] || continue
      printf '%s\n' "$(basename "$b")"
    done
  fi | sort -u > "/tmp/nfqws-local-blobs-$$"

  list_repo_blobs > "/tmp/nfqws-repo-blobs-$$"

  {
    cat "/tmp/nfqws-local-blobs-$$" 2>/dev/null
    cat "/tmp/nfqws-repo-blobs-$$" 2>/dev/null
  } | awk '!a[$0]++' > "$cand_file"

  i=1
  while IFS= read -r b; do
    [ -z "$b" ] && continue
    if [ -f "${blobs_dir}/${b}" ]; then
      printf '  [%2d] %s  (локально)\n' "$i" "$b"
    else
      printf '  [%2d] %s  (из репозитория)\n' "$i" "$b"
    fi
    i=$((i + 1))
  done < "$cand_file"
  local max_cand=$((i - 1))

  if [ "$max_cand" -lt 1 ]; then
    warn "Нет доступных .bin файлов."
    rm -f "$map_file" "$list_file" "$cand_file" /tmp/nfqws-local-blobs-$$ /tmp/nfqws-repo-blobs-$$
    return 0
  fi
  echo
  ask "${LBL_YOUR_CHOICE} [0]: "
  read -r bchoice
  case "$bchoice" in
    ''|0|q|Q) info "Отменено."; rm -f "$map_file" "$list_file" "$cand_file" /tmp/nfqws-local-blobs-$$ /tmp/nfqws-repo-blobs-$$; return 0 ;;
  esac
  if ! echo "$bchoice" | grep -qE '^[0-9]+$' || [ "$bchoice" -lt 1 ] || [ "$bchoice" -gt "$max_cand" ]; then
    warn "Неверный номер."
    rm -f "$map_file" "$list_file" "$cand_file" /tmp/nfqws-local-blobs-$$ /tmp/nfqws-repo-blobs-$$
    return 0
  fi

  local new_bin new_path
  new_bin=$(sed -n "${bchoice}p" "$cand_file")
  new_path="${blobs_dir}/${new_bin}"

  if [ ! -f "$new_path" ]; then
    info "Скачивание $new_bin → $new_path ..."
    mkdir -p "$blobs_dir"
    if ! download_file "${RAW_BASE}/strategies/blobs/${new_bin}" "$new_path"; then
      error "Не удалось скачать $new_bin"
      rm -f "$map_file" "$list_file" "$cand_file" /tmp/nfqws-local-blobs-$$ /tmp/nfqws-repo-blobs-$$
      return 1
    fi
    info "Скачано."
  fi

  backup_file "$conf"

  local tmp="/tmp/nfqws-fakeblob-edit-$$.conf"
  if grep -qE -- "--blob=${sel_name}:" "$conf"; then
    sed -E "s|--blob=${sel_name}:[^[:space:]\"]*|--blob=${sel_name}:@${new_path}|g" "$conf" > "$tmp"
  else
    warn "В конфиге нет --blob=${sel_name}:... — добавляю в NFQWS_BASE_ARGS."
    local inserted=0
    : > "$tmp"
    while IFS= read -r line || [ -n "$line" ]; do
      if [ "$inserted" -eq 0 ]; then
        case "$line" in
          NFQWS_BASE_ARGS=\"*)
            printf '%s\n' "$line" >> "$tmp"
            case "$line" in
              *\")
                # однострочный — добавим после через sed-подобную вставку на следующей итерации сложно;
                # вставим отдельную строку с дописыванием после открытия, если multi-line
                ;;
              *)
                printf '                 --blob=%s:@%s\n' "$sel_name" "$new_path" >> "$tmp"
                inserted=1
                ;;
            esac
            continue
            ;;
          NFQWS_BASE_ARGS=\")
            printf '%s\n' "$line" >> "$tmp"
            printf '                 --blob=%s:@%s\n' "$sel_name" "$new_path" >> "$tmp"
            inserted=1
            continue
            ;;
        esac
      fi
      printf '%s\n' "$line" >> "$tmp"
    done < "$conf"
    if [ "$inserted" -eq 0 ]; then
      printf '\n# added by nfqws-menu\nNFQWS_BASE_ARGS="${NFQWS_BASE_ARGS} --blob=%s:@%s"\n' \
        "$sel_name" "$new_path" >> "$tmp"
    fi
  fi

  if [ ! -s "$tmp" ]; then
    error "Ошибка формирования нового конфига."
    rm -f "$tmp" "$map_file" "$list_file" "$cand_file" /tmp/nfqws-local-blobs-$$ /tmp/nfqws-repo-blobs-$$
    return 1
  fi

  mv "$tmp" "$conf"
  info "Готово: --blob=${sel_name}:@${new_path}"
  info "  (было: $sel_base → стало: $new_bin)"

  echo
  if confirm_yes "Перезапустить сервис nfqws${NFQWS_VER}?"; then
    service_restart "$(nfqws_init_path "$NFQWS_VER")"
    info "Сервис перезапущен."
  else
    info "Перезапуск пропущен — примените вручную."
  fi

  rm -f "$map_file" "$list_file" "$cand_file" /tmp/nfqws-local-blobs-$$ /tmp/nfqws-repo-blobs-$$
  return 0
}



# Принудительная остановка nfqws/nfqws2 перед remove/reinstall.
# init is_running() ломается на пустом pidfile (bad number / kill without pid),
# из-за чего процесс остаётся висеть после opkg remove.
stop_nfqws2_hard() {
  [ -x /opt/etc/init.d/S51nfqws2 ] && /opt/etc/init.d/S51nfqws2 stop 2>/dev/null || true
  killall nfqws2 2>/dev/null || true
  # на всякий случай по полному пути
  killall /opt/usr/bin/nfqws2 2>/dev/null || true
  rm -f /opt/var/run/nfqws2.pid
}

stop_nfqws1_hard() {
  [ -x /opt/etc/init.d/S51nfqws ] && /opt/etc/init.d/S51nfqws stop 2>/dev/null || true
  killall nfqws 2>/dev/null || true
  killall /opt/usr/bin/nfqws 2>/dev/null || true
  rm -f /opt/var/run/nfqws.pid
}

# Удаление пакета nfqws* с предварительным kill
remove_nfqws_pkg() {
  local pkg="$1"
  case "$pkg" in
    nfqws2-keenetic)
      info "Остановка nfqws2 перед удалением..."
      stop_nfqws2_hard
      ;;
    nfqws-keenetic)
      info "Остановка nfqws перед удалением..."
      stop_nfqws1_hard
      ;;
  esac
  opkg remove "$pkg"
  # хвосты после remove
  case "$pkg" in
    nfqws2-keenetic) stop_nfqws2_hard ;;
    nfqws-keenetic)  stop_nfqws1_hard ;;
  esac
}


# Остановка Entware lighttpd (nfqws-keenetic-web / иногда ui).
# Иначе после remove процесс остаётся и после reboot занимает :80/:443 → 403 на веб Keenetic.
stop_lighttpd_hard() {
  [ -x /opt/etc/init.d/S80lighttpd ] && /opt/etc/init.d/S80lighttpd stop 2>/dev/null || true
  killall lighttpd 2>/dev/null || true
  killall /opt/sbin/lighttpd 2>/dev/null || true
  # pidfile, если есть
  rm -f /opt/var/run/lighttpd.pid 2>/dev/null || true
}

# Удаление nfqws-keenetic-web + хвосты lighttpd, чтобы не перехватывать порт веб-UI роутера.
remove_nfqws_web() {
  info "Удаление nfqws-keenetic-web..."
  stop_lighttpd_hard

  if is_installed "nfqws-keenetic-web"; then
    opkg remove nfqws-keenetic-web 2>/dev/null || opkg remove --force-depends nfqws-keenetic-web 2>/dev/null || true
  fi

  # конфиг пакета (opkg иногда оставляет conf.d)
  rm -f /opt/etc/lighttpd/conf.d/80-nfqws.conf 2>/dev/null || true
  if [ -f /opt/etc/nfqws_web.conf ]; then
    if confirm_no "Удалить /opt/etc/nfqws_web.conf?"; then
      rm -f /opt/etc/nfqws_web.conf && info "  удалён nfqws_web.conf" || true
    fi
  fi
  # статика UI (не conf)
  if [ -d /opt/share/www/nfqws ]; then
    rm -rf /opt/share/www/nfqws 2>/dev/null || true
    info "  удалён /opt/share/www/nfqws"
  fi

  stop_lighttpd_hard

  # lighttpd тянется как Depends web; без remove после reboot снова слушает :80
  if is_installed "lighttpd"; then
    if is_installed "nfqws2-ui"; then
      warn "nfqws2-ui ещё установлен — пакет lighttpd не трогаем."
      warn "При конфликте с веб-UI роутера: /opt/etc/init.d/S80lighttpd stop"
    else
      echo
      warn "lighttpd остался (зависимость web). После reboot он может занять :80/:443"
      warn "и веб Keenetic начнёт отдавать 403 Forbidden."
      if confirm_yes "Удалить lighttpd вместе с модулями (рекомендуется)?"; then
        # reverse deps: mod-cgi/setenv/redirect/rewrite → lighttpd
        opkg remove --force-removal-of-dependent-packages lighttpd 2>/dev/null \
          || opkg remove --force-depends lighttpd lighttpd-mod-cgi lighttpd-mod-setenv \
               lighttpd-mod-redirect lighttpd-mod-rewrite 2>/dev/null \
          || true
        stop_lighttpd_hard
        info "lighttpd удалён."
        # php8-cgi ставится под web — предложить, если больше не нужен
        if is_installed "php8-cgi" || is_installed "php8-mod-session" || is_installed "php8-mod-curl"; then
          if confirm_no "Также удалить php8-cgi / php8-mod-* (ставились для web)?"; then
            opkg remove --autoremove php8-cgi php8-mod-session php8-mod-curl 2>/dev/null || true
            opkg remove php8-cgi php8-mod-session php8-mod-curl 2>/dev/null || true
          fi
        fi
      else
        # хотя бы не автозапуск
        if [ -x /opt/etc/init.d/S80lighttpd ]; then
          if confirm_yes "Отключить автозапуск S80lighttpd (chmod -x)?"; then
            chmod -x /opt/etc/init.d/S80lighttpd 2>/dev/null || true
            info "Автозапуск lighttpd отключён."
          fi
        fi
        warn "lighttpd оставлен. При 403 на 192.168.1.1: opkg remove --force-removal-of-dependent-packages lighttpd"
      fi
    fi
  fi

  info "nfqws-keenetic-web удалён."
}

# Хвосты nfqws2-ui после opkg remove (настройки / снимки / история)
remove_nfqws2_ui_leftovers() {
  local paths="/opt/etc/nfqws-ui /opt/etc/nfqws2/.snapshots /opt/etc/nfqws2/.history"
  local p found=0
  for p in $paths; do
    [ -e "$p" ] && found=1 && break
  done
  [ "$found" -eq 1 ] || return 0

  warn "Остались данные nfqws2-ui:"
  for p in $paths; do
    [ -e "$p" ] && printf '  %s\n' "$p"
  done
  if confirm_no "Удалить эти хвосты (настройки, снимки, история)?"; then
    for p in $paths; do
      if [ -e "$p" ]; then
        rm -rf "$p" && info "  удалён: $p" || warn "  не удалось удалить: $p"
      fi
    done
  else
    info "Хвосты оставлены."
  fi
}

remove_nfqws2_ui() {
  opkg remove nfqws2-ui
  info "nfqws2-ui удалён."
  remove_nfqws2_ui_leftovers
}

menu_remove() {
  echo
  printf '%s\n' "${BOLD}Что удалить?${NC}"
  echo

  refresh_opkg_cache

  local items="" p i=1 target idx
  is_installed "nfqws-keenetic"     && items="$items nfqws-keenetic"
  is_installed "nfqws2-keenetic"    && items="$items nfqws2-keenetic"
  is_installed "nfqws-keenetic-web" && items="$items nfqws-keenetic-web"
  is_installed "nfqws2-ui"          && items="$items nfqws2-ui"
  is_dpi_detector_installed         && items="$items dpi-detector"
  is_awg_manager_installed          && items="$items awg-manager"
  is_tg_ws_proxy_rs_installed       && items="$items tg-ws-proxy-rs"
  is_tg_ws_proxy_go_installed       && items="$items tg-ws-proxy"
  is_installed "usque-keenetic"     && items="$items usque-keenetic"
  is_installed "firc"               && items="$items firc"
  is_installed "keenloom"           && items="$items keenloom"
  is_installed "magitrickle"        && items="$items magitrickle"
  is_installed "opera-proxy"        && items="$items opera-proxy"
  [ -f /opt/keenkit.sh ]            && items="$items KeenKit"
  is_telemt_installed               && items="$items telemt"

  if [ -n "$items" ]; then
    for p in $items; do
      printf "  [%d] %s\n" "$i" "$p"
      i=$((i + 1))
    done
  else
    warn "Установленных пакетов не найдено."
  fi
  echo "  [a] Удалить все пакеты NFQWS"
  echo "  [b] Удалить резервные копии (.bak.* / *-opkg)"
  echo "  [0] ${LBL_BACK_ITEM}"
  echo
  ask "${LBL_YOUR_CHOICE} [0]: "
  read -r choice

  case "$choice" in
    0|"") return ;;
    b|B|б|Б) remove_backups ;;
    a|A|а|А)
      if confirm_no "Точно удалить все пакеты NFQWS (и dpi-detector, если есть)?"; then
        stop_nfqws2_hard
        stop_nfqws1_hard
        if is_installed "nfqws2-ui"; then
          opkg remove nfqws2-ui 2>/dev/null || true
          remove_nfqws2_ui_leftovers
        fi
        if is_installed "nfqws-keenetic-web"; then
          remove_nfqws_web || true
        else
          stop_lighttpd_hard
        fi
        opkg remove nfqws2-keenetic nfqws-keenetic 2>/dev/null || true
        stop_nfqws2_hard
        stop_nfqws1_hard
        remove_dpi_detector
        info "Удаление завершено."
      fi
      ;;
    *)
      idx=1; target=""
      for p in $items; do
        [ "$idx" = "$choice" ] && { target="$p"; break; }
        idx=$((idx + 1))
      done
      [ -z "$target" ] && { warn "Неверный выбор"; return; }
      confirm_no "Удалить $target?" || return
      case "$target" in
        dpi-detector)  remove_dpi_detector ;;
        awg-manager)   remove_awg_manager ;;
        tg-ws-proxy-rs) remove_tg_ws_proxy_rs ;;
        tg-ws-proxy) remove_tg_ws_proxy_go ;;
        usque-keenetic) remove_usque_keenetic ;;
        firc)          remove_firc ;;
        keenloom)      remove_keenloom ;;
        magitrickle)   remove_magitrickle ;;
        opera-proxy)   remove_opera_proxy ;;
        KeenKit)       remove_keenkit ;;
        telemt)        remove_telemt ;;
        nfqws2-ui)
          remove_nfqws2_ui
          ;;
        nfqws-keenetic|nfqws2-keenetic)
          remove_nfqws_pkg "$target" || true
          info "$target удалён."
          ;;
        nfqws-keenetic-web)
          remove_nfqws_web || true
          ;;
        *)
          opkg remove "$target"
          info "$target удалён."
          ;;
      esac
      ;;
  esac
}

# ---------------------------------------------------------------------------
# Сервисные утилиты (S / U)
# ---------------------------------------------------------------------------
opkg_upgrade_all() {
  # 1) bin.entware.net  2) update  3) busybox/poorbox  4) AdGuard
  # 5) awg UPX auto+hold  6) upgrade  7) dpi — UI: 1/6…6/6
  local conf="/opt/etc/opkg.conf"
  local arch_path="" has_keendev=0 cur_base="" line name url main_base bak
  local awg_ver="" dpi_loc="" dpi_rem=""

  echo
  info "$LBL_U"
  warn "Обновление Entware — на свой страх и риск. Сделайте резервную копию."
  warn "Нужен основной репозиторий: bin.entware.net (не зеркало)."
  if ! confirm_yes "Продолжить?"; then
    info "Отменено."
    return 0
  fi

  opkg_kill_others 2>/dev/null || true
  _opkg_tmp_cleanup 2>/dev/null || true
  refresh_opkg_cache 2>/dev/null || true

  if [ -f "$conf" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        src/gz\ *)
          name=$(printf '%s\n' "$line" | awk '{print $2}')
          url=$(printf '%s\n' "$line" | awk '{print $3}')
          [ -n "$url" ] || continue
          case "$name" in
            keendev)
              has_keendev=1
              if ! _opkg_arch_path_ok "$arch_path"; then
                arch_path=$(_opkg_arch_path_from_url "$url")
              fi
              ;;
            entware)
              cur_base=$(_opkg_base_from_url "$url")
              if ! _opkg_arch_path_ok "$arch_path"; then
                arch_path=$(_opkg_arch_path_from_url "$url")
              fi
              ;;
          esac
          ;;
      esac
    done < "$conf"
    if ! _opkg_arch_path_ok "$arch_path"; then
      arch_path=$(_opkg_arch_path_fallback)
    fi
    case "$cur_base" in
      *bin.entware.net*)
        info "Репозиторий: bin.entware.net ($arch_path)"
        ;;
      *)
        if _opkg_arch_path_ok "$arch_path"; then
          if _opkg_has_https 2>/dev/null; then
            main_base="https://bin.entware.net"
          else
            main_base="http://bin.entware.net"
          fi
          warn "Зеркало ${cur_base:-?} → $main_base"
          bak="${conf}.bak.$(date +%Y%m%d%H%M%S 2>/dev/null || echo bak)"
          cp "$conf" "$bak" 2>/dev/null || true
          if ! _opkg_rewrite_conf "$conf" "$main_base" "$arch_path" "$has_keendev"; then
            error "Не удалось переписать $conf"
            return 1
          fi
        else
          warn "Arch-path неизвестен — conf не меняем."
        fi
        ;;
    esac
  fi

  info "1/6  opkg update ..."
  if ! _opkg_update_soft; then
    _opkg_tmp_cleanup 2>/dev/null || true
    error "opkg update не удался."
    return 1
  fi
  _opkg_tmp_cleanup 2>/dev/null || true
  info "    ok"

  info "2/6  busybox / poorbox ..."
  _opkg_quiet opkg upgrade busybox poorbox || {
    _opkg_quiet opkg upgrade busybox || true
    _opkg_quiet opkg upgrade poorbox || true
  }
  info "    ok"

  if is_installed "adguardhome-go" || is_installed "adguardhome"; then
    info "3/6  AdGuard Home ..."
    is_installed "adguardhome-go" && _opkg_quiet opkg upgrade adguardhome-go || true
    is_installed "adguardhome" && _opkg_quiet opkg upgrade adguardhome || true
    if [ -x /opt/etc/init.d/S99adguardhome ]; then
      /opt/etc/init.d/S99adguardhome restart >/dev/null 2>&1 || true
    elif [ -x /opt/etc/init.d/S99adguardhome-go ]; then
      /opt/etc/init.d/S99adguardhome-go restart >/dev/null 2>&1 || true
    fi
    info "    ok"
  else
    info "3/6  AdGuard Home — нет"
  fi

  if is_awg_manager_installed; then
    awg_ver=$(pkg_version "awg-manager" 2>/dev/null || echo "?")
    if is_awg_manager_upx; then
      if awg_upx_auto_needed; then
        _rem=$(awg_manager_remote_ver 2>/dev/null || upd_remote "awg-manager" 2>/dev/null || echo "?")
        if has_awg_singbox; then
          _sbv=$(singbox_local_version 2>/dev/null || echo "?")
          info "4/6  awg-manager UPX $awg_ver → ${_rem} + SB/awgm-box ${_sbv} ..."
        else
          info "4/6  awg-manager UPX $awg_ver → ${_rem} ..."
        fi
        if update_awg_manager_upx_auto; then
          info "    ok"
        else
          warn "    авто-обновление не удалось"
        fi
      else
        info "4/6  awg-manager UPX $awg_ver — актуален"
      fi
      opkg flag hold awg-manager >/dev/null 2>&1 || true
    else
      # full/opkg-сборка — обновление через шаг 5 (opkg upgrade)
      if awg_manager_upx_needs_update; then
        _rem=$(awg_manager_remote_ver 2>/dev/null || echo "?")
        info "4/6  awg-manager $awg_ver (full) — на GitHub ${_rem}; обновится через opkg (5/6) или п.11"
      else
        info "4/6  awg-manager $awg_ver (full) — актуален / opkg"
      fi
    fi
  else
    info "4/6  awg-manager — нет"
  fi

  info "5/6  opkg upgrade ..."
  if ! _opkg_update_soft; then
    _opkg_tmp_cleanup 2>/dev/null || true
    error "Повторный opkg update не удался."
    return 1
  fi
  if ! _opkg_upgrade_report; then
    _opkg_tmp_cleanup 2>/dev/null || true
    error "opkg upgrade не удался."
    return 1
  fi
  _opkg_tmp_cleanup 2>/dev/null || true
  refresh_opkg_cache

  if [ -x /opt/bin/dpi-detector ]; then
    dpi_loc=$(dpi_detector_version 2>/dev/null || true)
    dpi_rem=$(upd_release_tag_any "Runnin4ik/dpi-detector" 2>/dev/null || true)
    if [ -n "$dpi_rem" ] && [ -n "$dpi_loc" ] && ver_gt "$dpi_rem" "$dpi_loc" 2>/dev/null; then
      info "6/6  dpi-detector $dpi_loc → $dpi_rem ..."
      if run_remote_sh "${DPI_DETECTOR_INSTALL_URL:-https://raw.githubusercontent.com/Runnin4ik/dpi-detector/rust/install.sh}" \
           >/tmp/nfqws-dpi-upd.$$.log 2>&1; then
        info "    ok"
      else
        warn "    не удалось (см. /tmp/nfqws-dpi-upd.$$.log)"
      fi
      rm -f /tmp/nfqws-dpi-upd.$$.log 2>/dev/null || true
    else
      info "6/6  dpi-detector ${dpi_loc:-ok} — актуален"
    fi
  else
    info "6/6  dpi-detector — нет"
  fi

  opkg_kill_others 2>/dev/null || true
  _menu_tmp_cleanup 2>/dev/null || true
  info "Готово."
}

service_upx_compress() {
  local log="/tmp/upx-menu-$$.log" n_err=0
  echo
  info "$LBL_S1"
  warn "UPX сожмёт исполняемые файлы в /opt/bin /opt/sbin /opt/usr/bin /opt/libexec."
  warn "Уже сжатые бинарники UPX обычно пропускает; сбой на одном файле не критичен."
  if ! confirm_yes "Продолжить?"; then
    info "Отменено."
    return 0
  fi
  if ! command -v upx >/dev/null 2>&1; then
    info "Установка upx..."
    opkg update 2>/dev/null || true
    if ! opkg install upx; then
      error "Не удалось установить upx."
      return 1
    fi
  fi
  info "Сжатие (может занять несколько минут)..."
  # stdout+stderr в лог и на экран: иначе «N errors» без имён файлов
  : > "$log"
  find /opt/bin /opt/sbin /opt/usr/bin /opt/libexec \
    -type f -executable 2>/dev/null \
    -exec upx --lzma --best {} + 2>&1 | tee "$log" || true

  # Итог по ошибкам: строки UPX с exception / Failed / error
  n_err=$(grep -cE 'Exception|FAILED|error:|NotCompressible|CantPack|UnknownExecutable|IOException' "$log" 2>/dev/null || echo 0)
  n_err=$(printf '%s' "$n_err" | tr -d ' \n')
  if [ -n "$n_err" ] && [ "$n_err" -gt 0 ] 2>/dev/null; then
    echo
    warn "Файлы с ошибками UPX ($n_err):"
    # контекст: имя файла + сообщение (UPX печатает path: Exception: ...)
    grep -E 'Exception|FAILED|error:|NotCompressible|CantPack|UnknownExecutable|IOException' "$log" 2>/dev/null | \
      sed 's/^/  /' || true
    info "Полный лог: $log"
  else
    rm -f "$log" 2>/dev/null || true
  fi
  info "Готово."
}

# dropbear_fix (логика sw.ext.io): правки conf/init + restart Entware dropbear.
# Важно: stop убивает текущую SSH-сессию. Обычный фон (…&) получает SIGHUP и
# часто не доходит до start. Делаем conf-правки сейчас, restart — через nohup/trap HUP.
service_dropbear_fix() {
  local conf="/opt/etc/config/dropbear.conf"
  local init="/opt/etc/init.d/S51dropbear"
  local log="/tmp/dropbear_fix.log"
  local reset=0 port="" bin=""

  echo
  info "$LBL_S2"
  echo "  1) Без сброса пароля"
  echo "  2) Со сбросом пароля (root → keenetic)"
  echo "  0) ${LBL_BACK_ITEM}"
  echo
  ask "${LBL_YOUR_CHOICE} [0]: "
  read_menu dchoice
  case "$dchoice" in
    1) reset=0 ;;
    2)
      if ! confirm_no "Сбросить пароль root Entware на keenetic?"; then
        info "Отменено."
        return 0
      fi
      reset=1
      ;;
    0|"") return 0 ;;
    *) warn "Неверный выбор."; return 0 ;;
  esac

  if [ ! -x "$init" ] && [ ! -f "$init" ]; then
    error "Не найден $init — Entware dropbear не установлен?"
    return 1
  fi
  if [ ! -f "$conf" ]; then
    error "Не найден $conf"
    return 1
  fi

  # --- правки конфига, пока SSH ещё жив ---
  if grep -q '^PORT=22$' "$conf" 2>/dev/null; then
    sed -i 's/^PORT=22$/PORT=222/' "$conf"
    info "PORT: 22 → 222"
  fi
  if grep -q 'PIDFILE="/opt/var/run/dropbear.pid"' "$init" 2>/dev/null; then
    sed -i 's|PIDFILE="/opt/var/run/dropbear.pid"|PIDFILE="/var/run/dropbear.pid"|g' "$init"
    info "PIDFILE → /var/run/dropbear.pid"
  fi
  if [ "$reset" = "1" ] && [ -f /opt/etc/passwd ]; then
    # стандартный hash keenetic (как в sw.ext.io dropbear_fix)
    sed -i 's#^\(root:\)[^:]*#\1$1$6vKOV7zs$d2EqNYGvlBWEYoFD7FFkr0#' /opt/etc/passwd
    info "Пароль root Entware сброшен на: keenetic"
  fi

  port=$(grep -E '^PORT=' "$conf" 2>/dev/null | head -1 | cut -d= -f2)
  [ -z "$port" ] && port="?"
  bin="/opt/sbin/dropbear"
  [ -x "$bin" ] || bin="dropbear"

  echo
  warn "Сейчас будет перезапуск Entware dropbear — SSH-сессия оборвётся."
  warn "Подключайтесь через 5–10 сек:"
  warn "  ssh -p $port root@<IP-роутера>"
  [ "$reset" = "1" ] && warn "  пароль: keenetic"
  echo
  info "Планирую restart в фоне (лог: $log)..."

  # Полная отвязка от SSH-сессии (SIGHUP не должен убить restart)
  rm -f "$log"
  if command -v nohup >/dev/null 2>&1; then
    nohup sh -c "
      trap '' HUP
      sleep 2
      echo \"[\$(date)] stop\" >>'$log'
      '$init' stop >>'$log' 2>&1 || true
      killall -9 dropbear >>'$log' 2>&1 || true
      killall -9 /opt/sbin/dropbear >>'$log' 2>&1 || true
      rm -f /opt/var/run/dropbear.pid /var/run/dropbear.pid
      sleep 1
      echo \"[\$(date)] start\" >>'$log'
      '$init' start >>'$log' 2>&1 || '$bin' -p '$port' >>'$log' 2>&1 || true
      sleep 1
      echo \"[\$(date)] status\" >>'$log'
      '$init' status >>'$log' 2>&1 || true
      busybox ps 2>/dev/null | grep dropbear | grep -v grep >>'$log' || ps w 2>/dev/null | grep dropbear | grep -v grep >>'$log' || true
      echo \"[\$(date)] done port=$port\" >>'$log'
    " </dev/null >>"$log" 2>&1 &
  else
    (
      trap '' HUP
      sleep 2
      "$init" stop 2>/dev/null || true
      killall -9 dropbear 2>/dev/null || true
      rm -f /opt/var/run/dropbear.pid /var/run/dropbear.pid
      sleep 1
      "$init" start 2>/dev/null || "$bin" -p "$port" 2>/dev/null || true
    ) </dev/null >>"$log" 2>&1 &
  fi

  info "PID $!. Ждите обрыва сессии, затем: ssh -p $port root@IP"
  # Держим процесс меню пару секунд, чтобы nohup успел отцепиться
  sleep 3
  return 0
}

# ---------------------------------------------------------------------------
# 3. Починить OPKG
# ---------------------------------------------------------------------------
# Пороги: основной Packages.gz ~370К; keendev ~5К; DPI-обрыв HTTPS ~16К.
OPKG_MIN_MAIN=50000
OPKG_MIN_KD=1000

# Есть ли клиент с HTTPS? curl / /opt/bin/wget (wget-ssl). PATH busybox wget — нет.
_opkg_has_https() {
  if [ -x /opt/bin/curl ] || command -v curl >/dev/null 2>&1; then
    return 0
  fi
  if [ -x /opt/bin/wget ]; then
    t=$(readlink /opt/bin/wget 2>/dev/null || true)
    case "$t" in *busybox*|busybox) ;;
      *)
        # wget-ssl: binary не symlink на busybox
        return 0
        ;;
    esac
    /opt/bin/wget --version 2>&1 | grep -qi 'https\|ssl\|openssl\|gnutls' && return 0
    /opt/bin/wget --help 2>&1 | grep -qi https && return 0
  fi
  return 1
}

# Выбор wget: /opt/bin/wget (wget-ssl) раньше PATH (/opt/usr/bin/wget→busybox).
_opkg_pick_wget() {
  local c t
  if [ -x /opt/bin/wget ]; then
    t=$(readlink /opt/bin/wget 2>/dev/null || true)
    case "$t" in
      *busybox*|busybox) ;;
      *)
        printf '%s\n' /opt/bin/wget
        return 0
        ;;
    esac
  fi
  if command -v wget >/dev/null 2>&1; then
    c=$(command -v wget)
    t=$(readlink "$c" 2>/dev/null || true)
    case "$t" in
      *busybox*|busybox) ;;
      *)
        printf '%s\n' "$c"
        return 0
        ;;
    esac
  fi
  for c in /bin/wget /usr/bin/wget /opt/usr/bin/wget; do
    [ -x "$c" ] || continue
    printf '%s\n' "$c"
    return 0
  done
  if command -v busybox >/dev/null 2>&1 && busybox wget --help >/dev/null 2>&1; then
    printf '%s\n' "busybox wget"
    return 0
  fi
  return 1
}

# HTTP GET с жёстким лимитом: фоновый wget/curl + kill -9 по таймеру.
# $1=url $2=dest $3=connect $4=max_time
_opkg_http_get() {
  local url="$1" dest="$2" conn="${3:-5}" maxt="${4:-25}"
  local curl_bin="" wget_bin="" pid="" i=0
  rm -f "$dest"
  case "$maxt" in ''|*[!0-9]*) maxt=25 ;; esac
  case "$conn" in ''|*[!0-9]*) conn=5 ;; esac
  [ "$maxt" -lt 2 ] && maxt=2

  if [ -x /opt/bin/curl ] && /opt/bin/curl --version >/dev/null 2>&1; then
    curl_bin=/opt/bin/curl
  elif command -v curl >/dev/null 2>&1; then
    curl_bin=$(command -v curl)
  fi
  wget_bin=$(_opkg_pick_wget 2>/dev/null) || wget_bin=""

  if [ -n "$curl_bin" ]; then
    "$curl_bin" -fsSL -4 --connect-timeout "$conn" --max-time "$maxt" \
      --retry 0 -o "$dest" "$url" 2>/dev/null &
    pid=$!
  elif [ -n "$wget_bin" ]; then
    # GNU wget-ssl: -4 (IPv4) + -T; busybox: без -T/-4 (segfault / нет флага)
    # shellcheck disable=SC2086
    if _opkg_wget_is_busybox "$wget_bin"; then
      $wget_bin -O "$dest" "$url" 2>/dev/null &
    else
      $wget_bin -q -4 -T "$maxt" -O "$dest" "$url" 2>/dev/null &
    fi
    pid=$!
  else
    return 1
  fi

  i=0
  while [ "$i" -lt "$maxt" ]; do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid" 2>/dev/null || true
      [ -f "$dest" ] && [ -s "$dest" ]
      return $?
    fi
    sleep 1
    i=$((i + 1))
  done
  kill -9 "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  [ -f "$dest" ] && [ -s "$dest" ]
}

# Полная загрузка Packages.gz. $1=url $2=min $3=max_time $4=connect
# → OPKG_PROBE_SZ; 0=ok, 1=fail
_opkg_repo_probe() {
  local url="$1" min="${2:-$OPKG_MIN_MAIN}" maxt="${3:-25}" conn="${4:-5}"
  local tmp="/tmp/opkg-probe-$$.gz" sz=0
  OPKG_PROBE_SZ=0
  case "$min" in ''|*[!0-9]*) min=$OPKG_MIN_MAIN ;; esac
  _opkg_http_get "$url" "$tmp" "$conn" "$maxt" || return 1
  sz=$(wc -c < "$tmp" 2>/dev/null | tr -d ' \n')
  rm -f "$tmp"
  case "$sz" in ''|*[!0-9]*) return 1 ;; esac
  OPKG_PROBE_SZ=$sz
  [ "$sz" -gt "$min" ]
}

_opkg_fmt_sz() {
  local n="$1"
  case "$n" in ''|*[!0-9]*) echo "?"; return ;; esac
  if [ "$n" -ge 1048576 ]; then echo "$((n / 1048576))M"
  elif [ "$n" -ge 1024 ]; then echo "$((n / 1024))K"
  else echo "${n}B"; fi
}

# ok (368K) / обрыв (16K) / нет
_opkg_print_probe() {
  local ok="$1" min="${2:-$OPKG_MIN_MAIN}"
  if [ "$ok" = "1" ]; then
    printf '%s (%s)' "${GREEN}ok${NC}" "$(_opkg_fmt_sz "$OPKG_PROBE_SZ")"
  elif [ "${OPKG_PROBE_SZ:-0}" -gt 0 ] 2>/dev/null; then
    printf '%s (%s)' "${YELLOW}обрыв${NC}" "$(_opkg_fmt_sz "$OPKG_PROBE_SZ")"
  else
    printf '%s' "${RED}нет${NC}"
  fi
}

# Из URL вернуть только валидный arch-path (aarch64-k3.10 / mipselsf-k3.4 …).
# «…/entware» или «…/keenetic» без arch → пусто (не «entware»!).
_opkg_arch_path_from_url() {
  local u="${1%/}" last
  last="${u##*/}"
  if [ "$last" = "keenetic" ]; then
    u="${u%/*}"
    last="${u##*/}"
  fi
  case "$last" in
    aarch64-k3.10|mipselsf-k3.4|mipssf-k3.4|x64-k3.2|x86-k2.6|armv7sf-k3.2)
      printf '%s\n' "$last"
      ;;
    aarch64*|arm64*)
      printf '%s\n' "aarch64-k3.10"
      ;;
    mipselsf*|mipsel*)
      printf '%s\n' "mipselsf-k3.4"
      ;;
    mipssf*|mips-k*|mips3*)
      printf '%s\n' "mipssf-k3.4"
      ;;
  esac
}

# База зеркала без arch: …/aarch64-k3.10 → … ; …/entware → …/entware
_opkg_base_from_url() {
  local u="${1%/}" last
  last="${u##*/}"
  if [ "$last" = "keenetic" ]; then
    u="${u%/*}"
    last="${u##*/}"
  fi
  case "$last" in
    aarch64-k3.10|mipselsf-k3.4|mipssf-k3.4|x64-k3.2|x86-k2.6|armv7sf-k3.2|aarch64*|mipsel*|mipssf*|mips-k*)
      printf '%s\n' "${u%/*}"
      ;;
    *)
      printf '%s\n' "$u"
      ;;
  esac
}

_opkg_arch_path_ok() {
  case "$1" in
    aarch64-k3.10|mipselsf-k3.4|mipssf-k3.4|x64-k3.2|x86-k2.6|armv7sf-k3.2) return 0 ;;
  esac
  return 1
}

_opkg_arch_path_fallback() {
  need_arch 2>/dev/null || true
  case "$ARCH" in
    mipsel)  echo "mipselsf-k3.4" ;;
    mips)    echo "mipssf-k3.4" ;;
    aarch64) echo "aarch64-k3.10" ;;
    x86_64)  echo "x64-k3.2" ;;
    x86)     echo "x86-k2.6" ;;
    *)       echo "" ;;
  esac
}

# Установка .ipk строго с диска. --nodeps: не тянуть libc/curl с feed
# (битый wget → «wget returned 255» на зависимостях).
_opkg_install_local_ipk() {
  local file="$1" dir base
  [ -f "$file" ] && [ -s "$file" ] || return 1
  dir=$(dirname "$file")
  base=$(basename "$file")
  _opkg_prepare_env 2>/dev/null || true
  # shellcheck disable=SC2086
  ( cd "$dir" && opkg install --nodeps "./$base" )
}

# /opt/usr/bin/wget -> busybox: флаг -T даёт Segmentation fault на Keenetic.
_opkg_wget_is_busybox() {
  local w="$1" t
  case "$w" in *busybox*) return 0 ;; esac
  t=$(readlink "$w" 2>/dev/null || true)
  case "$t" in *busybox*|busybox) return 0 ;; esac
  return 1
}

# Синхронный wget как вручную: wget -O dest url (без -T для busybox).
# $1=url $2=dest $3=max_time [$4=extra]
_opkg_wget_fg() {
  local url="$1" dest="$2" maxt="${3:-25}" extra="${4:-}"
  local wbin err="/tmp/opkg-wget-$$.err" rc=0
  rm -f "$dest" "$err"
  wbin=$(_opkg_pick_wget 2>/dev/null) || return 1
  case "$maxt" in ''|*[!0-9]*) maxt=25 ;; esac

  # shellcheck disable=SC2086
  if _opkg_wget_is_busybox "$wbin"; then
    if [ -n "$extra" ]; then
      $wbin $extra -O "$dest" "$url" >"$err" 2>&1 || rc=$?
    else
      $wbin -O "$dest" "$url" >"$err" 2>&1 || rc=$?
    fi
  else
    if [ -n "$extra" ]; then
      $wbin -T "$maxt" $extra -O "$dest" "$url" >"$err" 2>&1 || rc=$?
    else
      $wbin -T "$maxt" -O "$dest" "$url" >"$err" 2>&1 || rc=$?
    fi
  fi

  if [ -f "$dest" ] && [ -s "$dest" ]; then
    rm -f "$err"
    return 0
  fi
  if [ -s "$err" ]; then
    printf '%s' " ($(head -c 100 "$err" | tr '\n' ' '))"
  elif [ "$rc" -eq 139 ] 2>/dev/null || [ "$rc" -ge 128 ] 2>/dev/null; then
    printf '%s' " (crash rc=$rc)"
  fi
  rm -f "$err" "$dest"
  return 1
}

# GET с 3 попытками (DNS: bad address с 1-го раза — у вас так и было).
_opkg_http_get_retry() {
  local url="$1" dest="$2" _c="${3:-5}" maxt="${4:-25}" tries="${5:-3}" n=1
  while [ "$n" -le "$tries" ]; do
    if _opkg_wget_fg "$url" "$dest" "$maxt"; then
      return 0
    fi
    rm -f "$dest"
    [ "$n" -lt "$tries" ] && sleep 2
    n=$((n + 1))
  done
  return 1
}

# IP-fallback sw.ext.io + Host (без Host — пустой ответ).
_opkg_http_get_sw_ip() {
  local path="$1" dest="$2" maxt="${3:-25}"
  local url="http://109.122.198.249${path}"
  _opkg_wget_fg "$url" "$dest" "$maxt" "--header=Host:sw.ext.io"
}

# Нет curl/wget-ssl: качаем wget-ssl + curl + ca-certificates по HTTP с зеркала
# (http://sw.ext.io/entware отдаёт 200), ставим локально → дальше HTTPS доступен.
_opkg_bootstrap_ssl_via_http() {
  local ap="$1"
  local base gz txt fn dest sz pkg
  # Только HTTP. DNS часто сбоит → retry + IP sw.ext.io.
  local bases="http://sw.ext.io/entware http://mirrors.bfsu.edu.cn/entware \
http://mirrors.nju.edu.cn/entware http://entware.diversion.ch http://bin.entware.net"
  local ok_base="" use_ip=0

  info "Bootstrap HTTPS-клиента по HTTP (wget-ssl + curl + ca-certificates)…"
  _opkg_tmp_cleanup
  wget_bin=$(_opkg_pick_wget 2>/dev/null) || true
  if [ -n "$wget_bin" ]; then
    info "  wget: $wget_bin"
  else
    warn "  рабочий wget не найден (проверьте /bin/wget)"
  fi

  gz="" txt="/tmp/opkg-boot-$$.txt"
  for base in $bases; do
    gz="/tmp/opkg-boot-$$.gz"
    printf '  Packages.gz: %s/%s … ' "$base" "$ap"
    if _opkg_http_get_retry "${base}/${ap}/Packages.gz" "$gz" 5 25 3; then
      sz=$(wc -c < "$gz" 2>/dev/null | tr -d ' \n')
      case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
      if [ "$sz" -gt 50000 ]; then
        printf '%s (%s)\n' "${GREEN}ok${NC}" "$(_opkg_fmt_sz "$sz")"
        ok_base="$base"
        break
      fi
      printf '%s (%s)\n' "${YELLOW}мало${NC}" "$(_opkg_fmt_sz "$sz")"
    else
      printf '%s\n' "${RED}нет${NC}"
    fi
    rm -f "$gz"
    gz=""
  done

  # DNS bad address: прямой IP sw.ext.io + Host
  if [ -z "$ok_base" ]; then
    gz="/tmp/opkg-boot-$$.gz"
    printf '  Packages.gz: http://109.122.198.249/entware/%s (IP sw.ext.io) … ' "$ap"
    if _opkg_http_get_sw_ip "/entware/${ap}/Packages.gz" "$gz" 25; then
      sz=$(wc -c < "$gz" 2>/dev/null | tr -d ' \n')
      case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
      if [ "$sz" -gt 50000 ]; then
        printf '%s (%s)\n' "${GREEN}ok${NC}" "$(_opkg_fmt_sz "$sz")"
        ok_base="http://sw.ext.io/entware"
        use_ip=1
      else
        printf '%s (%s)\n' "${YELLOW}мало${NC}" "$(_opkg_fmt_sz "$sz")"
        rm -f "$gz"; gz=""
      fi
    else
      printf '%s\n' "${RED}нет${NC}"
      rm -f "$gz"; gz=""
    fi
  fi

  base="$ok_base"
  if [ -z "$gz" ] || [ -z "$base" ]; then
    error "HTTP Packages.gz недоступен со всех зеркал (часто DNS: bad address)."
    error "Повторите или: wget -O /tmp/p.gz http://sw.ext.io/entware/${ap}/Packages.gz"
    _opkg_tmp_cleanup
    return 1
  fi

  if command -v zcat >/dev/null 2>&1; then
    zcat "$gz" > "$txt" 2>/dev/null
  elif command -v gzip >/dev/null 2>&1; then
    gzip -dc "$gz" > "$txt" 2>/dev/null
  else
    gunzip -c "$gz" > "$txt" 2>/dev/null || true
  fi
  rm -f "$gz"
  if [ ! -s "$txt" ]; then
    error "Не распаковать Packages.gz"; _opkg_tmp_cleanup; return 1
  fi

  for pkg in wget-ssl curl ca-certificates; do
    fn=$(awk -v p="$pkg" '
      $1=="Package:" && $2==p {hit=1; next}
      $1=="Package:" {hit=0}
      hit && $1=="Filename:" {print $2; exit}
    ' "$txt")
    if [ -z "$fn" ]; then
      if [ "$pkg" = "curl" ]; then
        warn "В Packages нет curl — пропуск"
        continue
      fi
      error "В Packages нет $pkg"; _opkg_tmp_cleanup; return 1
    fi
    dest="/tmp/opkg-boot-$$-$fn"
    info "  download $fn …"
    if [ "$use_ip" = "1" ]; then
      if ! _opkg_http_get_sw_ip "/entware/${ap}/${fn}" "$dest" 60; then
        error "  не скачать $fn (IP)"; _opkg_tmp_cleanup; return 1
      fi
    elif ! _opkg_http_get_retry "${base}/${ap}/${fn}" "$dest" 5 60 3; then
      error "  не скачать $fn"; _opkg_tmp_cleanup; return 1
    fi
    sz=$(wc -c < "$dest" 2>/dev/null | tr -d ' \n')
    case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
    if [ "$sz" -lt 5000 ]; then
      error "  $fn слишком мал ($sz Б)"; _opkg_tmp_cleanup; return 1
    fi
    info "  opkg install ./$fn ($(_opkg_fmt_sz "$sz"))…"
    if ! _opkg_install_local_ipk "$dest"; then
      warn "  opkg install $fn не удался"
    fi
    rm -f "$dest"
    refresh_opkg_cache 2>/dev/null || true
  done
  rm -f "$txt"
  opkg remove wget-nossl 2>/dev/null || true
  _opkg_tmp_cleanup
  # wget-ssl → /opt/bin/wget; PATH часто раньше даёт /opt/usr/bin/wget→busybox
  export PATH="/opt/bin:/opt/sbin:/opt/usr/bin:$PATH"

  if _opkg_has_https; then
    info "HTTPS-клиент готов ($(_opkg_pick_wget 2>/dev/null || echo wget-ssl))."
    return 0
  fi
  warn "После установки HTTPS всё ещё недоступен."
  return 1
}

# Удалить хвосты bootstrap/probe в /tmp (в т.ч. от прошлых запусков)
# ---------------------------------------------------------------------------
# Очистка хвостов /tmp и /opt/tmp (обрывы SSH, Ctrl+C, opkg)
# ---------------------------------------------------------------------------
# opkg.lock не трогаем — снимает opkg_kill_others.
_opkg_tmp_cleanup() {
  rm -f /tmp/opkg-boot-* /tmp/opkg-probe-* /tmp/opkg-wget-* \
        /tmp/opkg-status-* /tmp/opkg-reach-* \
        /tmp/nfqws-opkg-quiet.*.log /tmp/nfqws-opkg-upg.*.log 2>/dev/null || true
  rm -f /tmp/opkg-upd-$$.log /tmp/opkg-upd-last.log 2>/dev/null || true
  rm -rf /tmp/opkg-par-* 2>/dev/null || true

  if [ -d /opt/tmp ]; then
    for d in /opt/tmp/opkg-*; do
      [ -e "$d" ] || continue
      case "$d" in
        */opkg.lock) continue ;;
        *) rm -rf "$d" 2>/dev/null || true ;;
      esac
    done
  fi

  for d in /tmp/opkg-*; do
    [ -e "$d" ] || continue
    case "$d" in
      */opkg.lock) continue ;;
      *) rm -rf "$d" 2>/dev/null || true ;;
    esac
  done
}

# Все рабочие tmp меню (кроме pidfile и SHA256-кэшей на сессию).
_menu_tmp_cleanup() {
  # remote installers / логи шагов
  rm -f /tmp/nfqws-remote-*.sh \
        /tmp/nfqws-dpi-upd-*.log /tmp/nfqws-awg-upx.*.log \
        /tmp/nfqws-menu-update-*.sh /tmp/nfqws-menu-upd-* 2>/dev/null || true

  # strategies / lists / rkn / mode
  rm -f /tmp/nfqws-strategy-*.conf /tmp/nfqws-list-* \
        /tmp/nfqws-ipset-*.txt /tmp/nfqws-mode-*.conf \
        /tmp/nfqws-rkn-*.txt /tmp/nfqws-rkn-ex-*.conf \
        /tmp/nfqws-conf-dot-*.tmp 2>/dev/null || true

  # hosts
  rm -f /tmp/nfqws-hosts-*.txt /tmp/nfqws-hosts-sec-*.txt \
        /tmp/nfqws-hosts-dom-*.txt /tmp/nfqws-hosts-pairs-*.txt \
        /tmp/nfqws-hosts-uniq-*.txt 2>/dev/null || true

  # fake:blob
  rm -f /tmp/nfqws-fakeblob-* /tmp/nfqws-blob-cands-* \
        /tmp/nfqws-local-blobs-* /tmp/nfqws-repo-blobs-* 2>/dev/null || true

  # dns / ipk / прочее
  rm -f /tmp/dns_rem_list.txt /tmp/ipk-ex-* /tmp/dns_filter_nfqws* 2>/dev/null || true

  _opkg_tmp_cleanup
}

# Bootstrap: wget-ssl первым (без него https:// в opkg = «not an http or ftp url»),
# затем ca-certificates. Оба .ipk — curl с ok_base, install локально.
_opkg_bootstrap_https_deps() {
  local base="$1" ap="$2"
  local gz="/tmp/opkg-boot-$$.gz" txt="/tmp/opkg-boot-$$.txt"
  local fn dest sz pkg

  info "Bootstrap: wget-ssl → curl → ca-certificates (local opkg install)…"
  _opkg_tmp_cleanup
  if ! _opkg_http_get "${base}/${ap}/Packages.gz" "$gz" 5 30; then
    error "Не скачать Packages.gz"; _opkg_tmp_cleanup; return 1
  fi
  if command -v zcat >/dev/null 2>&1; then
    zcat "$gz" > "$txt" 2>/dev/null
  elif command -v gzip >/dev/null 2>&1; then
    gzip -dc "$gz" > "$txt" 2>/dev/null
  else
    gunzip -c "$gz" > "$txt" 2>/dev/null || true
  fi
  rm -f "$gz"
  if [ ! -s "$txt" ]; then
    error "Не распаковать Packages.gz"; _opkg_tmp_cleanup; return 1
  fi

  # wget-ssl → curl → ca-certificates (HTTPS для probe/opkg)
  for pkg in wget-ssl curl ca-certificates; do
    fn=$(awk -v p="$pkg" '
      $1=="Package:" && $2==p {hit=1; next}
      $1=="Package:" {hit=0}
      hit && $1=="Filename:" {print $2; exit}
    ' "$txt")
    if [ -z "$fn" ]; then
      if [ "$pkg" = "curl" ]; then
        warn "В Packages нет curl — пропуск"
        continue
      fi
      error "В Packages нет $pkg"; _opkg_tmp_cleanup; return 1
    fi
    dest="/tmp/opkg-boot-$$-$fn"
    info "  download $fn …"
    if ! _opkg_http_get "${base}/${ap}/${fn}" "$dest" 5 60; then
      error "  не скачать $fn"; _opkg_tmp_cleanup; return 1
    fi
    sz=$(wc -c < "$dest" 2>/dev/null | tr -d ' \n')
    case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
    if [ "$sz" -lt 5000 ]; then
      error "  $fn слишком мал ($sz Б)"; _opkg_tmp_cleanup; return 1
    fi
    info "  opkg install ./$fn ($(_opkg_fmt_sz "$sz"))…"
    if ! _opkg_install_local_ipk "$dest"; then
      if [ "$pkg" = "ca-certificates" ] && is_installed "wget-ssl" 2>/dev/null; then
        info "  fallback: opkg install ca-certificates (feed)…"
        opkg install ca-certificates 2>/dev/null || warn "  ca-certificates не встал"
      else
        warn "  opkg install $fn не удался"
      fi
    fi
    rm -f "$dest"
    refresh_opkg_cache 2>/dev/null || true
  done
  _opkg_tmp_cleanup
  opkg remove wget-nossl 2>/dev/null || true
  return 0
}

# Параллельный probe: первый полный Packages.gz (+keendev) → OPKG_PROBE_WINNER.
# НЕ через $(…): subshell при выходе ждёт фоновые curl → длинная пауза после «← выбран».
_opkg_probe_mirrors_parallel() {
  local ap="$1" has_kd="$2" skip="$3"
  local dir="/tmp/opkg-par-$$" pids="" base i=0 winner="" sz ksz line
  local can_https=0
  # HTTP sw.ext.io первым: без SSL, полный Packages.gz, часто единственный живой за DPI
  local bases="http://sw.ext.io/entware https://sw.ext.io/entware \
http://bin.entware.net https://bin.entware.net \
https://mirrors.bfsu.edu.cn/entware https://mirrors.nju.edu.cn/entware \
https://mirrors.cqupt.edu.cn/entware https://entware.diversion.ch"

  OPKG_PROBE_WINNER=""
  mkdir -p "$dir" || return 1
  _opkg_has_https && can_https=1

  for base in $bases; do
    [ -n "$skip" ] && [ "$base" = "$skip" ] && continue
    # без curl/wget-ssl https:// бесполезен (wget: not an http or ftp url)
    case "$base" in
      https://*)
        [ "$can_https" = "1" ] || continue
        ;;
    esac
    i=$((i + 1))
    (
      _b="$base"; _ap="$ap"; _kd="$has_kd"; _d="$dir"; _i="$i"
      _dest="${_d}/${_i}.bin"; _meta="${_d}/${_i}.meta"
      if ! _opkg_http_get "${_b}/${_ap}/Packages.gz" "$_dest" 4 15; then
        echo "fail" > "$_meta"; exit 0
      fi
      _sz=$(wc -c < "$_dest" 2>/dev/null | tr -d ' \n')
      case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
      rm -f "$_dest"
      if [ "$_sz" -le "$OPKG_MIN_MAIN" ]; then
        echo "trunc $_sz" > "$_meta"; exit 0
      fi
      _ksz=0
      if [ "$_kd" = "1" ]; then
        if _opkg_http_get "${_b}/${_ap}/keenetic/Packages.gz" "$_dest" 3 10; then
          _ksz=$(wc -c < "$_dest" 2>/dev/null | tr -d ' \n')
          case "$_ksz" in ''|*[!0-9]*) _ksz=0 ;; esac
          rm -f "$_dest"
        fi
        if [ "$_ksz" -le "$OPKG_MIN_KD" ]; then
          echo "nokd" > "$_meta"; exit 0
        fi
      fi
      echo "ok ${_b} ${_sz} ${_ksz}" > "$_meta"
    ) &
    pids="$pids $!"
  done

  _w=0
  while [ "$_w" -lt 30 ]; do
    for meta in "$dir"/*.meta; do
      [ -f "$meta" ] || continue
      line=$(cat "$meta" 2>/dev/null)
      case "$line" in
        ok\ *)
          winner=$(printf '%s\n' "$line" | awk '{print $2}')
          sz=$(printf '%s\n' "$line" | awk '{print $3}')
          ksz=$(printf '%s\n' "$line" | awk '{print $4}')
          break
          ;;
      esac
    done
    [ -n "$winner" ] && break
    _alive=0
    for pid in $pids; do
      kill -0 "$pid" 2>/dev/null && _alive=1 && break
    done
    [ "$_alive" = "0" ] && break
    sleep 1
    _w=$((_w + 1))
  done

  if [ -n "$winner" ]; then
    printf '  %s/%s … %s (%s)' "$winner" "$ap" "${GREEN}ok${NC}" "$(_opkg_fmt_sz "$sz")"
    [ "${ksz:-0}" -gt 0 ] 2>/dev/null && \
      printf ' + keendev %s (%s)' "${GREEN}ok${NC}" "$(_opkg_fmt_sz "$ksz")"
    printf ' %s\n' "${GREEN}← выбран${NC}"
    OPKG_PROBE_WINNER="$winner"
  fi

  for pid in $pids; do
    kill -9 "$pid" 2>/dev/null || true
  done
  # rm в фоне — не блокироваться на открытых файлах curl
  rm -rf "$dir" 2>/dev/null &

  [ -n "$OPKG_PROBE_WINNER" ]
}


# Починить /opt/lib/opkg/status: NUL и склеенные записи → segfault list/update.
# Детект NUL через tr -cd (busybox grep $'\0' даёт ложные срабатывания).
_opkg_repair_status() {
  local st="/opt/lib/opkg/status" bak tmp fixed n0 n1 nuls
  [ -f "$st" ] || return 0
  nuls=$(tr -cd '\000' < "$st" 2>/dev/null | wc -c | tr -d ' \n')
  case "$nuls" in ''|*[!0-9]*) nuls=0 ;; esac
  [ "$nuls" -gt 0 ] || return 0
  warn "Повреждён /opt/lib/opkg/status ($nuls NUL) — чиню…"
  bak="${st}.bak.corrupt.$(date +%Y%m%d%H%M%S)"
  cp -a "$st" "$bak" 2>/dev/null || true
  info "  бэкап: $bak"
  tmp="/tmp/opkg-status-$$.nonul"
  fixed="/tmp/opkg-status-$$.fixed"
  tr -d '\000' < "$st" > "$tmp" 2>/dev/null || cp "$st" "$tmp"
  awk 'BEGIN{RS="";ORS="\n\n"} /^Package: / && /Status: / {print}' "$tmp" > "$fixed"
  n0=$(grep -c '^Package:' "$st" 2>/dev/null || echo 0)
  n1=$(grep -c '^Package:' "$fixed" 2>/dev/null || echo 0)
  if [ ! -s "$fixed" ]; then
    error "  не удалось восстановить status"
    rm -f "$tmp" "$fixed"
    return 1
  fi
  cp "$fixed" "$st"
  info "  status: записей ~$n0 → $n1 (без NUL)"
  rm -f "$tmp" "$fixed"
  return 0
}

# PATH для opkg: /opt/bin (wget-ssl) раньше /opt/usr/bin (busybox wget → segfault).
_opkg_prepare_env() {
  export PATH="/opt/bin:/opt/sbin:/opt/usr/bin:/bin:/usr/bin:$PATH"
  # busybox-symlink в /opt/usr/bin/wget ломает HTTPS-загрузки opkg
  if [ -x /opt/bin/wget ]; then
    t=$(readlink /opt/bin/wget 2>/dev/null || true)
    case "$t" in
      *busybox*|busybox) ;;
      *)
        if [ -L /opt/usr/bin/wget ]; then
          rt=$(readlink /opt/usr/bin/wget 2>/dev/null || true)
          case "$rt" in
            *busybox*|busybox)
              if [ ! -e /opt/usr/bin/wget.busybox-bak ]; then
                mv /opt/usr/bin/wget /opt/usr/bin/wget.busybox-bak 2>/dev/null || true
                ln -sf /opt/bin/wget /opt/usr/bin/wget 2>/dev/null || true
                info "wget: /opt/usr/bin/wget → /opt/bin/wget (wget-ssl)"
              fi
              ;;
          esac
        fi
        ;;
    esac
  fi
  # opkg→wget часто висит на AAAA (github.io). IPv4-only для GNU wget.
  if [ -x /opt/bin/wget ] || [ -x /opt/libexec/wget-ssl ]; then
    if [ ! -f /opt/etc/wgetrc ] || ! grep -q 'prefer-family' /opt/etc/wgetrc 2>/dev/null; then
      mkdir -p /opt/etc
      {
        echo "prefer-family = IPv4"
        echo "timeout = 20"
      } >> /opt/etc/wgetrc 2>/dev/null || true
    fi
  fi
}

# opkg update с жёстким лимитом (сек). Без него зависает на github.io / DPI.
# $1 = max секунд (по умолчанию 60). 0 = успех; 124 = timeout; иначе код opkg.
_opkg_do_update() {
  local maxt="${1:-60}" log="/tmp/opkg-upd-$$.log" rc=0 pid i=0 c
  case "$maxt" in ''|*[!0-9]*) maxt=60 ;; esac
  [ "$maxt" -lt 15 ] && maxt=15
  _opkg_prepare_env
  opkg_kill_others 2>/dev/null || true
  rm -f "$log"
  : > "$log"
  opkg update >>"$log" 2>&1 &
  pid=$!
  while [ "$i" -lt "$maxt" ]; do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid" 2>/dev/null
      rc=$?
      break
    fi
    sleep 1
    i=$((i + 1))
  done
  if kill -0 "$pid" 2>/dev/null; then
    warn "opkg update: таймаут ${maxt}с — обрыв (часто nfqws.github.io / DPI)."
    # дети wget opkg
    for c in $(pgrep -P "$pid" 2>/dev/null || true); do
      kill -9 "$c" 2>/dev/null || true
    done
    kill -9 "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    opkg_kill_others 2>/dev/null || true
    printf '\n[timeout after %ss]\n' "$maxt" >>"$log"
    rc=124
  fi
  cat "$log" 2>/dev/null || true
  rm -f /tmp/opkg-upd-last.log
  mv "$log" /tmp/opkg-upd-last.log 2>/dev/null || true
  if [ "$rc" -eq 139 ] || [ "$rc" -eq 11 ]; then
    error "opkg update: Segmentation fault (rc=$rc)"
    warn "Частая причина: busybox wget вместо wget-ssl."
  fi
  return "$rc"
}

# Подобрать URL зеркала sw.ext.io для name/url (пусто = не nfqws*).
_opkg_sw_mirror_for() {
  local name="$1" url="$2" sw
  sw=$(_opkg_github_io_to_sw "$url" 2>/dev/null || true)
  if [ -z "$sw" ]; then
    case "$name" in
      nfqws2-keenetic|nfqws2) sw=$(_opkg_nfqws_sw_base nfqws2 "${ARCH:-all}") ;;
      nfqws-keenetic-web|nfqws-web) sw=$(_opkg_nfqws_sw_base web all) ;;
      nfqws-keenetic|nfqws) sw=$(_opkg_nfqws_sw_base nfqws "${ARCH:-all}") ;;
    esac
  fi
  # уже на sw — HTTP-вариант
  case "$url" in
    https://sw.ext.io/nfqws*) sw=$(printf '%s\n' "$url" | sed 's|^https://|http://|') ;;
  esac
  [ -n "$sw" ] && [ "$sw" != "$url" ] && printf '%s\n' "$sw"
}

# Probe sw (https, затем http) и переписать conf. 0 = ок.
_opkg_apply_sw_mirror() {
  local f="$1" name="$2" sw="$3" sw_http
  [ -n "$sw" ] || return 1
  printf '    зеркало … '
  if _opkg_repo_reachable "$sw" 2 8; then
    _opkg_print_probe 1 200
    printf ' → %s\n' "$sw"
    _opkg_rewrite_repo_url "$f" "$name" "$sw"
    return 0
  fi
  sw_http=$(printf '%s\n' "$sw" | sed 's|^https://|http://|')
  if [ "$sw_http" != "$sw" ]; then
    printf 'нет\n    зеркало HTTP … '
    if _opkg_repo_reachable "$sw_http" 2 8; then
      _opkg_print_probe 1 200
      printf ' → %s\n' "$sw_http"
      _opkg_rewrite_repo_url "$f" "$name" "$sw_http"
      return 0
    fi
  fi
  _opkg_print_probe 0 200
  printf '\n'
  return 1
}

# После hang opkg: github.io в conf → sw (probe мог быть ok).
_opkg_force_nfqws_sw_on_hang() {
  local f line name url sw n=0 log="/tmp/opkg-upd-last.log"
  if [ -f "$log" ]; then
    grep -qE 'github\.io|timeout after' "$log" 2>/dev/null || return 1
  else
    return 1
  fi
  for f in /opt/etc/opkg/*.conf; do
    [ -f "$f" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        src/gz\ *)
          name=$(printf '%s\n' "$line" | awk '{print $2}')
          url=$(printf '%s\n' "$line" | awk '{print $3}')
          case "$url" in *nfqws.github.io*|*github.io/nfqws*) ;; *) continue ;; esac
          sw=$(_opkg_sw_mirror_for "$name" "$url") || continue
          printf '  %s (hang) …\n' "$name"
          _opkg_apply_sw_mirror "$f" "$name" "$sw" && n=$((n + 1))
          ;;
      esac
    done < "$f"
  done
  [ "$n" -gt 0 ]
}

# Packages.gz доступен? $1=base_url (без /Packages.gz)
# $2=connect $3=max — короткие для доп.репо (github.io не должен висеть).
# OPKG_PROBE_SZ — размер ответа (для вывода).
_opkg_repo_reachable() {
  local base="$1" conn="${2:-3}" maxt="${3:-12}" tmp="/tmp/opkg-reach-$$.gz" sz=0
  OPKG_PROBE_SZ=0
  rm -f "$tmp"
  if ! _opkg_http_get "${base}/Packages.gz" "$tmp" "$conn" "$maxt"; then
    rm -f "$tmp"
    return 1
  fi
  sz=$(wc -c < "$tmp" 2>/dev/null | tr -d ' \n')
  rm -f "$tmp"
  case "$sz" in ''|*[!0-9]*) return 1 ;; esac
  OPKG_PROBE_SZ=$sz
  [ "$sz" -gt 200 ]
}

# Убрать дубли src/gz entware|keendev из /opt/etc/opkg/*.conf
_opkg_dedupe_entware() {
  local f n=0
  for f in /opt/etc/opkg/*.conf; do
    [ -f "$f" ] || continue
    if grep -qE '^[[:space:]]*src/gz[[:space:]]+(entware|keendev)[[:space:]]' "$f" 2>/dev/null; then
      warn "Дубликат entware/keendev в $f — удаляю строки"
      grep -E '^[[:space:]]*src/gz[[:space:]]+(entware|keendev)[[:space:]]' "$f" 2>/dev/null | while IFS= read -r L; do
        info "  − $L"
      done
      sed -i -e '/^[[:space:]]*src\/gz[[:space:]]*entware[[:space:]]/d' \
             -e '/^[[:space:]]*src\/gz[[:space:]]*keendev[[:space:]]/d' "$f" 2>/dev/null || true
      if ! grep -qE '^[[:space:]]*src/gz[[:space:]]' "$f" 2>/dev/null; then
        rm -f "$f" && info "  удалён пустой $f"
      fi
      n=$((n + 1))
    fi
  done
  [ "$n" -gt 0 ]
}

# Отключить один репо: /opt/etc/opkg/foo.conf → .disabled; в opkg.conf — комментарий.
_opkg_disable_repo() {
  local f="$1" name="$2"
  if [ "$f" = "/opt/etc/opkg.conf" ]; then
    sed -i "s|^src/gz ${name} |# src/gz ${name} |" "$f" 2>/dev/null || true
    info "  закомментирован: $name в opkg.conf"
  else
    mv "$f" "${f}.disabled" 2>/dev/null || rm -f "$f"
    info "  отключён: ${f}.disabled"
  fi
}

# github.io → sw.ext.io зеркало (opkg feed).
# nfqws.github.io/nfqws2-keenetic/aarch64 → https://sw.ext.io/nfqws2/aarch64
_opkg_github_io_to_sw() {
  local url="$1" path arch=""
  case "$url" in
    *nfqws.github.io/nfqws2-keenetic/*|*sw.ext.io/nfqws2/*)
      path="${url##*nfqws2-keenetic/}"
      case "$url" in *sw.ext.io/nfqws2/*) path="${url##*nfqws2/}" ;; esac
      path="${path%/}"
      case "$path" in
        aarch64*|arm64*) arch=aarch64 ;;
        mipsel*) arch=mipsel ;;
        mips*) arch=mips ;;
        all*|*) arch=all ;;
      esac
      case "$path" in aarch64|mipsel|mips|all) arch="$path" ;; esac
      printf 'https://sw.ext.io/nfqws2/%s\n' "$arch"
      ;;
    *nfqws.github.io/nfqws-keenetic-web*|*sw.ext.io/nfqws-web*)
      printf 'https://sw.ext.io/nfqws-web/all\n'
      ;;
    *nfqws.github.io/nfqws-keenetic/*|*sw.ext.io/nfqws/*)
      path="${url##*nfqws-keenetic/}"
      case "$url" in *sw.ext.io/nfqws/*) path="${url##*nfqws/}" ;; esac
      path="${path%/}"
      case "$path" in
        aarch64*|arm64*) arch=aarch64 ;;
        mipsel*) arch=mipsel ;;
        mips*) arch=mips ;;
        all*|*) arch=all ;;
      esac
      case "$path" in aarch64|mipsel|mips|all) arch="$path" ;; esac
      printf 'https://sw.ext.io/nfqws/%s\n' "$arch"
      ;;
  esac
}

# Официальный feed: nfqws.github.io (приоритет).
_opkg_nfqws_gh_base() {
  local kind="$1" a="$2" arch
  case "$a" in
    aarch64|arm64) arch=aarch64 ;;
    mipsel) arch=mipsel ;;
    mips) arch=mips ;;
    *) arch=all ;;
  esac
  case "$kind" in
    nfqws2|nfqws2-keenetic) printf 'https://nfqws.github.io/nfqws2-keenetic/%s\n' "$arch" ;;
    web|nfqws-keenetic-web|nfqws-web) printf 'https://nfqws.github.io/nfqws-keenetic-web/all\n' ;;
    nfqws|nfqws-keenetic|*) printf 'https://nfqws.github.io/nfqws-keenetic/%s\n' "$arch" ;;
  esac
}

# Зеркало sw.ext.io (fallback, если github.io недоступен).
_opkg_nfqws_sw_base() {
  local kind="$1" a="$2" arch
  case "$a" in
    aarch64|arm64) arch=aarch64 ;;
    mipsel) arch=mipsel ;;
    mips) arch=mips ;;
    *) arch=all ;;
  esac
  case "$kind" in
    nfqws2|nfqws2-keenetic) printf 'https://sw.ext.io/nfqws2/%s\n' "$arch" ;;
    web|nfqws-keenetic-web|nfqws-web) printf 'https://sw.ext.io/nfqws-web/all\n' ;;
    nfqws|nfqws-keenetic|*) printf 'https://sw.ext.io/nfqws/%s\n' "$arch" ;;
  esac
}

# Выбрать рабочий base: сначала github.io, иначе sw.ext.io.
_opkg_nfqws_pick_base() {
  local kind="$1" a="$2" gh sw
  gh=$(_opkg_nfqws_gh_base "$kind" "$a")
  sw=$(_opkg_nfqws_sw_base "$kind" "$a")
  if _opkg_repo_reachable "$gh" 3 12 2>/dev/null; then
    info "Источник пакетов (официальный): $gh" >&2
    printf '%s\n' "$gh"
    return 0
  fi
  warn "nfqws.github.io недоступен — пробуем зеркало sw.ext.io ..." >&2
  if _opkg_repo_reachable "$sw" 3 12 2>/dev/null; then
    info "Источник пакетов (зеркало): $sw" >&2
    printf '%s\n' "$sw"
    return 0
  fi
  # HTTP-вариант зеркала
  sw=$(printf '%s\n' "$sw" | sed 's|^https://|http://|')
  if _opkg_repo_reachable "$sw" 3 12 2>/dev/null; then
    info "Источник пакетов (зеркало HTTP): $sw" >&2
    printf '%s\n' "$sw"
    return 0
  fi
  warn "Оба источника недоступны — оставляем официальный URL: $gh" >&2
  printf '%s\n' "$gh"
}

# Переписать src/gz name url в файле conf.
_opkg_rewrite_repo_url() {
  local f="$1" name="$2" newurl="$3"
  if [ "$f" = "/opt/etc/opkg.conf" ]; then
    sed -i "s|^src/gz ${name} .*|src/gz ${name} ${newurl}|" "$f" 2>/dev/null || true
  else
    printf 'src/gz %s %s\n' "$name" "$newurl" > "$f"
  fi
}

# Доп. репо: probe URL → при fail зеркало sw (nfqws*) → иначе спросить отключить.
_opkg_heal_extra_repos() {
  local f line name url fail="/tmp/opkg-fail-$$.txt" nfail=0 removed=0 fixed=0 ncheck=0
  local dir="/opt/etc/opkg" log="/tmp/opkg-upd-last.log" sw

  _opkg_dedupe_entware || true

  if [ -f "$log" ] && grep -q 'wget returned 255' "$log" 2>/dev/null; then
    if grep -qE 'Failed to download.*(entware|bin\.entware|sw\.ext\.io/entware)' "$log" 2>/dev/null; then
      error "opkg/wget не качает даже основной feed (wget returned 255)."
      warn "Сначала wget-ssl / PATH=/opt/bin:\$PATH"
      return 1
    fi
  fi

  rm -f "$fail"
  : > "$fail"

  for f in "$dir"/*.conf /opt/etc/opkg.conf; do
    [ -f "$f" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        src/gz\ *|src\ *)
          name=$(printf '%s\n' "$line" | awk '{print $2}')
          url=$(printf '%s\n' "$line" | awk '{print $3}')
          [ -n "$url" ] || continue
          case "$name" in entware|keendev) continue ;; esac

          ncheck=$((ncheck + 1))
          printf '  %s\n' "$name"
          printf '    %s … ' "$url"
          if _opkg_repo_reachable "$url" 2 8; then
            _opkg_print_probe 1 200
            printf '\n'
            continue
          fi
          _opkg_print_probe 0 200
          printf '\n'

          # Приоритет: если текущий URL — sw и мёртв → официальный github.io;
          # если github.io мёртв → зеркало sw.ext.io.
          case "$url" in
            *sw.ext.io/nfqws*|*sw.ext.io/nfqws2*|*sw.ext.io/nfqws-web*)
              gh=""
              case "$name" in
                nfqws2-keenetic|nfqws2) gh=$(_opkg_nfqws_gh_base nfqws2 "${ARCH:-all}") ;;
                nfqws-keenetic-web|nfqws-web) gh=$(_opkg_nfqws_gh_base web all) ;;
                nfqws-keenetic|nfqws) gh=$(_opkg_nfqws_gh_base nfqws "${ARCH:-all}") ;;
              esac
              if [ -n "$gh" ]; then
                printf '    официальный … '
                if _opkg_repo_reachable "$gh" 2 8; then
                  _opkg_print_probe 1 200
                  printf ' → %s\n' "$gh"
                  _opkg_rewrite_repo_url "$f" "$name" "$gh"
                  fixed=$((fixed + 1))
                  continue
                fi
                _opkg_print_probe 0 200
                printf '\n'
              fi
              ;;
            *nfqws.github.io*|*github.io/nfqws*)
              sw=$(_opkg_sw_mirror_for "$name" "$url") || sw=""
              if [ -n "$sw" ] && _opkg_apply_sw_mirror "$f" "$name" "$sw"; then
                fixed=$((fixed + 1))
                continue
              fi
              ;;
            *)
              sw=$(_opkg_sw_mirror_for "$name" "$url") || sw=""
              if [ -n "$sw" ] && _opkg_apply_sw_mirror "$f" "$name" "$sw"; then
                fixed=$((fixed + 1))
                continue
              fi
              ;;
          esac
          printf '%s|%s|%s\n' "$f" "$name" "$url" >> "$fail"
          nfail=$((nfail + 1))
          ;;
      esac
    done < "$f"
  done

  if [ "$ncheck" -eq 0 ]; then
    info "  (доп. репозиториев нет)"
    rm -f "$fail"
    return 1
  fi
  if [ "$nfail" -eq 0 ]; then
    rm -f "$fail"
    [ "$fixed" -gt 0 ]
    return $?
  fi

  echo
  printf '%s%s%s\n' "$RED" "Не прошли проверку:" "$NC"
  while IFS='|' read -r f name url; do
    printf '  %s%s — %s%s\n' "$RED" "$name" "$url" "$NC"
  done < "$fail"
  echo

  drain_stdin 2>/dev/null || true
  ans=''
  printf '%s' "${YELLOW}Отключить и проверить без них? [Y/n]: ${NC}"
  if [ -c /dev/tty ]; then
    read -r ans < /dev/tty || true
  else
    read -r ans || true
  fi
  case "$ans" in n|N|н|Н)
    info "Оставляем как есть."
    rm -f "$fail"
    [ "$fixed" -gt 0 ]
    return $?
    ;;
  esac

  while IFS='|' read -r f name url; do
    _opkg_disable_repo "$f" "$name"
    removed=$((removed + 1))
  done < "$fail"
  rm -f "$fail"
  [ "$removed" -gt 0 ] || [ "$fixed" -gt 0 ]
}

# Перезаписать src/gz entware (+keendev) в conf.
_opkg_rewrite_conf() {
  local conf="$1" base="$2" ap="$3" kd="$4" tmp
  tmp="${conf}.new.$$"
  awk -v base="$base" -v ap="$ap" -v kd="$kd" '
    BEGIN { e=0; k=0 }
    $1=="src/gz" && $2=="entware" {
      print "src/gz entware " base "/" ap; e=1; next
    }
    $1=="src/gz" && $2=="keendev" {
      if (kd==1) { print "src/gz keendev " base "/" ap "/keenetic"; k=1 }
      next
    }
    { print }
    END {
      if (!e) print "src/gz entware " base "/" ap
      if (kd==1 && !k) print "src/gz keendev " base "/" ap "/keenetic"
    }
  ' "$conf" > "$tmp" || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$conf"
}

service_opkg_fix() {
  local conf="/opt/etc/opkg.conf"
  local arch_path="" has_keendev=0 ok_base="" cur_base="" conf_matches=0
  local pkg_url line url name bak need_ca need_wssl upd_rc=1

  echo
  info "$LBL_S3"
  opkg_kill_others
  _opkg_tmp_cleanup
  _opkg_prepare_env 2>/dev/null || true

  if [ ! -f "$conf" ]; then
    error "Не найден $conf — Entware не установлен?"
    return 1
  fi

  _opkg_dedupe_entware 2>/dev/null || true
  _opkg_repair_status 2>/dev/null || true

  echo
  info "Текущие репозитории:"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      src/gz\ *)
        printf '  %s\n' "$line"
        name=$(printf '%s\n' "$line" | awk '{print $2}')
        url=$(printf '%s\n' "$line" | awk '{print $3}')
        [ -n "$url" ] || continue
        if ! _opkg_arch_path_ok "$arch_path"; then
          arch_path=$(_opkg_arch_path_from_url "$url")
        fi
        case "$name" in
          keendev)
            has_keendev=1
            if ! _opkg_arch_path_ok "$arch_path"; then
              arch_path=$(_opkg_arch_path_from_url "$url")
            fi
            ;;
          entware)
            cur_base=$(_opkg_base_from_url "$url")
            if ! _opkg_arch_path_ok "$arch_path"; then
              arch_path=$(_opkg_arch_path_from_url "$url")
            fi
            ;;
        esac
        ;;
    esac
  done < "$conf"

  if ! _opkg_arch_path_ok "$arch_path"; then
    arch_path=$(_opkg_arch_path_fallback)
  fi
  if ! _opkg_arch_path_ok "$arch_path"; then
    error "Не удалось определить arch-путь (сейчас: «${arch_path:-пусто}»)."
    return 1
  fi
  info "Arch-path: $arch_path"

  echo
  if ! _opkg_has_https; then
    warn "Нет HTTPS (curl / wget-ssl) — bootstrap по HTTP…"
    if _opkg_bootstrap_ssl_via_http "$arch_path"; then
      info "HTTPS-клиент готов."
    else
      warn "Bootstrap не удался — только http:// зеркала."
    fi
    echo
  fi

  info "Проверка Packages.gz (entware)…"
  if [ -n "$cur_base" ]; then
    pkg_url="${cur_base}/${arch_path}/Packages.gz"
    printf '  [текущий] %s … ' "$pkg_url"
    if _opkg_repo_probe "$pkg_url" "$OPKG_MIN_MAIN" 8 3; then
      _opkg_print_probe 1 "$OPKG_MIN_MAIN"
      if [ "$has_keendev" = "1" ]; then
        printf ' + keendev … '
        if _opkg_repo_probe "${cur_base}/${arch_path}/keenetic/Packages.gz" "$OPKG_MIN_KD" 6 3; then
          _opkg_print_probe 1 "$OPKG_MIN_KD"
          printf '\n'
          ok_base="$cur_base"
        else
          _opkg_print_probe 0 "$OPKG_MIN_KD"
          printf ' — ищем другое…\n'
        fi
      else
        printf '\n'
        ok_base="$cur_base"
      fi
    else
      _opkg_print_probe 0 "$OPKG_MIN_MAIN"
      printf '\n'
    fi
  fi

  if [ -z "$ok_base" ]; then
    info "Параллельный подбор зеркала…"
    OPKG_PROBE_WINNER=""
    _opkg_probe_mirrors_parallel "$arch_path" "$has_keendev" "$cur_base" || true
    ok_base="$OPKG_PROBE_WINNER"
  fi
  if [ -z "$ok_base" ]; then
    error "Ни один репозиторий не ответил."
    return 1
  fi

  if grep -qE "^[[:space:]]*src/gz[[:space:]]+entware[[:space:]]+${ok_base}/${arch_path}[[:space:]]*$" "$conf" 2>/dev/null; then
    if [ "$has_keendev" != "1" ] || \
       grep -qE "^[[:space:]]*src/gz[[:space:]]+keendev[[:space:]]+${ok_base}/${arch_path}/keenetic[[:space:]]*$" "$conf" 2>/dev/null; then
      conf_matches=1
    fi
  fi

  bak=""
  if [ "$conf_matches" != "1" ]; then
    bak="${conf}.bak.$(date +%Y%m%d%H%M%S 2>/dev/null || echo bak)"
    cp "$conf" "$bak" 2>/dev/null && info "Бэкап: $bak" || true
    if ! _opkg_rewrite_conf "$conf" "$ok_base" "$arch_path" "$has_keendev"; then
      error "Не удалось записать $conf"
      return 1
    fi
    info "Записано: entware $ok_base/$arch_path"
    [ "$has_keendev" = "1" ] && info "         keendev $ok_base/$arch_path/keenetic"
  fi

  case "$ok_base" in
    https://*)
      need_ca=1; need_wssl=1
      is_installed "ca-certificates" && need_ca=0
      is_installed "wget-ssl" && need_wssl=0
      if [ "$need_ca" = "1" ] || [ "$need_wssl" = "1" ]; then
        info "HTTPS: ca-certificates / wget-ssl…"
        _opkg_bootstrap_https_deps "$ok_base" "$arch_path" || true
        if ! is_installed "ca-certificates" || ! is_installed "wget-ssl"; then
          warn "ca-certificates / wget-ssl не установлены — HTTPS может упасть."
        fi
      fi
      if is_installed "wget-nossl"; then
        opkg remove wget-nossl 2>/dev/null || true
      fi
      ;;
  esac

  echo
  info "Проверка доп. репозиториев…"
  _opkg_heal_extra_repos && info "Доп. репо обновлены." || true

  echo
  info "opkg update ($ok_base)…"
  if _opkg_do_update 60; then
    [ "$conf_matches" = "1" ] && info "OPKG в порядке." || info "OPKG исправлен ($ok_base)."
    _opkg_tmp_cleanup
    return 0
  fi

  # hang: probe github.io ok, но opkg висит → sw; повтор heal + update
  warn "opkg update не завершился — чиним доп. репо…"
  _opkg_force_nfqws_sw_on_hang && info "nfqws* → sw.ext.io (после hang)." || true
  _opkg_heal_extra_repos || true
  info "Повтор opkg update…"
  if _opkg_do_update 60; then
    info "OPKG исправлен ($ok_base)."
    _opkg_tmp_cleanup
    return 0
  fi

  if [ -s /opt/var/opkg-lists/entware ]; then
    warn "entware обновлён, доп. репо с ошибками."
    info "OPKG частично исправлен ($ok_base)."
    _opkg_tmp_cleanup
    return 0
  fi

  if [ "$conf_matches" = "1" ]; then
    warn "Источник отвечает, но opkg update упал."
  else
    error "opkg update не удался."
    [ -n "$bak" ] && [ -f "$bak" ] && { warn "Откат: $bak"; cp "$bak" "$conf" 2>/dev/null || true; }
  fi
  _opkg_tmp_cleanup
  return 1
}


menu_service() {
  while true; do
    echo
    printf '%s\n' "${BOLD}${CYAN}[::]  SERVICE [S]${NC}"
    echo "      1. $LBL_S1"
    echo "      2. $LBL_S2"
    echo "      3. $LBL_S3"
    echo "      U. $LBL_U"
    echo "      0. ${LBL_BACK_ITEM}"
    echo
    ask "${LBL_YOUR_CHOICE} [0]: "
    read -r schoice
    case "$schoice" in
      1) service_upx_compress || true ;;
      2) service_dropbear_fix || true ;;
      3) service_opkg_fix || true ;;
      U|u) opkg_upgrade_all || true ;;
      0|"") return 0 ;;
      *) warn "${LBL_INVALID:-Invalid menu option}" ;;
    esac
  done
}

# Скрытый пункт o/O — menu-opera (не показывать в меню, не документировать)
MENU_OPERA_PATH="/opt/menu-opera.sh"
MENU_OPERA_URL="https://raw.githubusercontent.com/rndnaame/opera-proxy/main/menu-opera.sh"

menu_opera_hidden() {
  local dest="$MENU_OPERA_PATH"
  if [ ! -f "$dest" ]; then
    info "Скачивание menu-opera.sh..."
    mkdir -p "$(dirname "$dest")" 2>/dev/null || true
    if ! download_file "$MENU_OPERA_URL" "$dest" sh min=2000; then
      error "Не удалось скачать: $MENU_OPERA_URL"
      return 1
    fi
    chmod +x "$dest" 2>/dev/null || true
    info "Сохранено: $dest"
  fi
  if [ ! -f "$dest" ]; then
    error "Файл не найден: $dest"
    return 1
  fi
  if [ -c /dev/tty ]; then
    sh "$dest" < /dev/tty > /dev/tty 2>&1 || true
  else
    sh "$dest" || true
  fi
  drain_stdin
}

# ---------------------------------------------------------------------------
# Проверка новых версий: в фоне, чтобы меню открывалось сразу
# ---------------------------------------------------------------------------
# Меню не ждёт сеть: версии с сервера тянет отдельный процесс, он кладёт их в
# кэш и будит меню сигналом USR1, по которому цикл перерисовывает экран. Метки
# появляются сами через секунду-другую после открытия, а сам экран рисуется
# мгновенно — в том числе когда GitHub недоступен.
#
# В кэше лежат только версии с сервера, без сравнения: сравнение с
# установленными делается при отрисовке, поэтому после обновления метка
# исчезает сразу и перепроверка для этого не нужна.
UPD_CACHE="${CACHE_DIR}/updates.cache"

# Версия скрипта меню: первые 2 КБ файла через зеркала — 200 КБ тянуть незачем.
upd_menu_version() {
  local url alt tmp ver
  command -v curl >/dev/null 2>&1 || return 1
  url="${RAW_BASE}/nfqws-menu.sh"
  tmp="/tmp/nfqws-menu-upd-$$"
  for alt in $(github_alt_urls "$url"); do
    curl -fsS -m 8 -r 0-2047 "$alt" -o "$tmp" 2>/dev/null || continue
    ver=$(extract_script_version "$tmp") || ver=""
    if [ -n "$ver" ]; then
      rm -f "$tmp"
      printf '%s' "$ver"
      return 0
    fi
  done
  rm -f "$tmp"
  return 1
}

# Тег последнего стабильного релиза из редиректа releases/latest (без pre-release).
upd_release_tag() {   # $1 = owner/repo
  local url alt loc
  command -v curl >/dev/null 2>&1 || return 1
  url="https://github.com/$1/releases/latest"
  for alt in $(github_alt_urls "$url"); do
    loc=$(curl -sS -m 8 -o /dev/null -w '%{redirect_url}' "$alt" 2>/dev/null) || continue
    case "$loc" in
      */releases/tag/*)
        printf '%s' "${loc##*/releases/tag/}" | sed 's/^v//'
        return 0
        ;;
    esac
  done
  return 1
}

# Новейший релиз включая pre-release (API releases?per_page=1).
# Нужен для dpi-detector: все теги — prerelease, /releases/latest пустой.
upd_release_tag_any() {   # $1 = owner/repo
  local repo="$1" url json tag
  command -v curl >/dev/null 2>&1 || return 1
  for url in \
    "https://api.github.com/repos/${repo}/releases?per_page=1" \
    "https://ghproxy.net/https://api.github.com/repos/${repo}/releases?per_page=1"
  do
    json=$(curl -fsS -m 10 -H 'Accept: application/vnd.github+json' "$url" 2>/dev/null) || continue
    tag=$(printf '%s' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
    [ -n "$tag" ] || continue
    printf '%s' "$tag" | sed 's/^v//'
    return 0
  done
  return 1
}

# Версии с сервера в кэш (работает в фоне). Проверяются только установленные
# пакеты: у остальных сравнивать не с чем.
upd_check_bg() {
  local tmp="${UPD_CACHE}.tmp.$$" ver pair
  mkdir -p "$CACHE_DIR" 2>/dev/null || true
  : > "$tmp" || return 1
  ver=$(upd_menu_version 2>/dev/null) || ver=""
  [ -n "$ver" ] && printf 'menu %s\n' "$ver" >> "$tmp"
  for pair in \
    nfqws-keenetic:nfqws/nfqws-keenetic \
    nfqws2-keenetic:nfqws/nfqws2-keenetic \
    nfqws-keenetic-web:nfqws/nfqws-keenetic-web
  do
    is_installed "${pair%%:*}" || continue
    ver=$(fetch_pkg_version_file "${pair#*:}" 2>/dev/null) || ver=""
    [ -n "$ver" ] && printf '%s %s\n' "${pair%%:*}" "$ver" >> "$tmp"
  done
  if is_tg_ws_proxy_rs_installed; then
    ver=$(upd_release_tag "valnesfjord/tg-ws-proxy-rs" 2>/dev/null) || ver=""
    [ -n "$ver" ] && printf 'tg-ws-proxy-rs %s\n' "$ver" >> "$tmp"
  fi
  if is_dpi_detector_installed; then
    # все релизы dpi-detector — pre-release; /releases/latest их не видит
    ver=$(upd_release_tag_any "Runnin4ik/dpi-detector" 2>/dev/null) || ver=""
    [ -n "$ver" ] && printf 'dpi-detector %s\n' "$ver" >> "$tmp"
  fi
  if is_awg_manager_installed; then
    # канал: stable → /releases/latest; Dev (+r) → tag latest (Development)
    ver=$(awg_manager_remote_ver 2>/dev/null) || ver=""
    [ -n "$ver" ] && printf 'awg-manager %s\n' "$ver" >> "$tmp"
  fi
  # Время проверки пишется всегда: иначе неудачный прогон повторялся бы на
  # каждом входе в меню.
  printf 'checked %s\n' "$(date +%s)" >> "$tmp"
  mv "$tmp" "$UPD_CACHE" 2>/dev/null || { rm -f "$tmp"; return 1; }
  # USR1 только если есть реальные метки — иначе лишний clear меню
  if ! upd_has_pending; then
    return 0
  fi
  if _menu_is_menu_pid "$MENU_PID"; then
    kill -USR1 "$MENU_PID" 2>/dev/null || true
  fi
  return 0
}

# Кэш моложе TTL — сеть не нужна.
upd_cache_fresh() {
  local checked now
  [ -f "$UPD_CACHE" ] || return 1
  checked=$(sed -n 's/^checked //p' "$UPD_CACHE" 2>/dev/null | head -1)
  case "$checked" in
    ''|*[!0-9]*) return 1 ;;
  esac
  now=$(date +%s)
  [ $((now - checked)) -lt "$UPD_TTL" ]
}

upd_cleanup() {
  [ -n "${UPD_JOB:-}" ] && kill "$UPD_JOB" 2>/dev/null
  UPD_JOB=""
  rm -f "${UPD_CACHE}.tmp.$$" 2>/dev/null
  rm -f "${MENU_PIDFILE:-/tmp/nfqws-menu.pid}" 2>/dev/null
  _menu_tmp_cleanup 2>/dev/null || true
  return 0
}

# PID-файл + завершение чужих/осиротевших экземпляров меню.
# После обрыва SSH старый процесс часто крутит read -t вхолостую (100% CPU).
MENU_PIDFILE="/tmp/nfqws-menu.pid"

_menu_is_menu_pid() {
  local p="$1" c
  [ -n "$p" ] && [ -r "/proc/$p/cmdline" ] || return 1
  c=$(tr -d '\0' < "/proc/$p/cmdline" 2>/dev/null)
  case "$c" in
    *nfqws-menu.sh*|*'/opt/bin/menu'*|*/opt/nfqws-menu.sh*) return 0 ;;
  esac
  return 1
}

_menu_kill_pid() {
  local p="$1"
  [ -n "$p" ] && [ "$p" != "$$" ] || return 0
  kill -TERM "$p" 2>/dev/null || true
  sleep 1
  kill -KILL "$p" 2>/dev/null || true
}

# Убить другие копии меню (в т.ч. после обрыва сессии).
ensure_single_instance() {
  local old p
  old=$(cat "$MENU_PIDFILE" 2>/dev/null | tr -d ' \t\r\n')
  if [ -n "$old" ] && [ "$old" != "$$" ] && kill -0 "$old" 2>/dev/null; then
    if _menu_is_menu_pid "$old"; then
      warn "Предыдущее меню (PID $old) — завершаем..."
      _menu_kill_pid "$old"
    fi
  fi
  # Доп. проход: любые nfqws-menu /opt/bin/menu кроме нас
  for p in /proc/[0-9]*; do
    [ -r "$p/cmdline" ] || continue
    p=${p#/proc/}
    [ "$p" = "$$" ] && continue
    _menu_is_menu_pid "$p" || continue
    warn "Лишний процесс меню (PID $p) — завершаем..."
    _menu_kill_pid "$p"
  done
  # хвосты прошлого сеанса (SSH drop / Ctrl+Z)
  _menu_tmp_cleanup 2>/dev/null || true
  mkdir -p "$(dirname "$MENU_PIDFILE")" 2>/dev/null || true
  printf '%s\n' "$$" > "$MENU_PIDFILE"
  return 0
}

# Один раз при входе в меню: подписка на сигнал и, если кэш устарел, фоновый
# процесс. Кэш свежий — метки рисуются сразу, без единого запроса.
upd_start() {
  MENU_PID=$$
  trap 'UPD_REDRAW=1' USR1
  trap 'upd_cleanup' EXIT
  # обрыв SSH / kill — сразу выходим, не оставляем зомби с 100% CPU
  trap 'upd_cleanup; exit 129' HUP
  trap 'upd_cleanup; exit 143' TERM
  # NFQWS_MENU_UPDATE_BG=0 — без фоновой проверки (без второго кадра)
  case "${NFQWS_MENU_UPDATE_BG:-1}" in
    0|false|FALSE|no|NO) return 0 ;;
  esac
  upd_cache_fresh && return 0
  ( upd_check_bg ) </dev/null >/dev/null 2>&1 &
  UPD_JOB=$!
  return 0
}

# Версия с сервера для ключа (пусто — данных нет).
upd_remote() {
  [ -f "$UPD_CACHE" ] || return 0
  sed -n "s/^$1 //p" "$UPD_CACHE" 2>/dev/null | head -1
}

# Установленная версия для ключа.
upd_local() {
  case "$1" in
    menu)           printf '%s' "$SCRIPT_VERSION" ;;
    tg-ws-proxy-rs) tg_ws_proxy_rs_version 2>/dev/null ;;
    dpi-detector)   dpi_detector_version 2>/dev/null ;;
    awg-manager)    pkg_version "awg-manager" 2>/dev/null ;;
    *)              pkg_version "$1" 2>/dev/null ;;
  esac
  return 0
}

# Нормализация для сравнения: v1.2.3+r3 → 1.2.3; 1.2.3-1 → 1.2.3
# (build +r3 / opkg -N не считаются «новее upstream»).
ver_norm() {
  printf '%s' "$1" | sed -e 's/^[vV]//' -e 's/+.*//' -e 's/-[0-9][0-9]*$//'
}

# Сравнение версий a > b (semver-подобно: 1.2.10 > 1.2.9). 0 = да.
ver_gt() {
  local a b ia ib n=1
  a=$(ver_norm "$1")
  b=$(ver_norm "$2")
  [ -n "$a" ] && [ -n "$b" ] || return 1
  [ "$a" = "$b" ] && return 1
  while [ $n -le 8 ]; do
    ia="${a%%.*}"; ib="${b%%.*}"
    case "$ia" in ''|*[!0-9]*) ia=0 ;; esac
    case "$ib" in ''|*[!0-9]*) ib=0 ;; esac
    [ "$ia" -gt "$ib" ] 2>/dev/null && return 0
    [ "$ia" -lt "$ib" ] 2>/dev/null && return 1
    [ "$a" = "$ia" ] && a=0 || a="${a#*.}"
    [ "$b" = "$ib" ] && b=0 || b="${b#*.}"
    [ "$a" = "0" ] && [ "$b" = "0" ] && [ $n -gt 1 ] && return 1
    n=$((n + 1))
  done
  return 1
}

# Есть ли хоть одна метка обновления по текущему кэшу.
upd_has_pending() {
  local key rest
  [ -f "$UPD_CACHE" ] || return 1
  while read -r key rest; do
    case "$key" in ''|checked) continue ;; esac
    [ -n "$(upd_mark "$key")" ] && return 0
  done < "$UPD_CACHE"
  return 1
}

# Метка: только если на сервере НОВЕЕ, чем установлено. « ⭡1.2.7».
upd_mark() {
  local remote installed
  remote=$(upd_remote "$1")
  [ -n "$remote" ] || return 0
  installed=$(upd_local "$1")
  [ -n "$installed" ] || return 0
  [ "$remote" = "$installed" ] && return 0
  # awg-manager: учитывать +rN (ver_norm их срезает)
  if [ "$1" = "awg-manager" ]; then
    ver_gt_awg "$remote" "$installed" 2>/dev/null || return 0
  else
    ver_gt "$remote" "$installed" || return 0
  fi
  # стрелка + версия на сервере зелёным
  printf '%s%s%s%s' "$UPD_MARK" "$GREEN" "$remote" "$NC"
}


# Подпись к меткам — только если есть обновления; перечисляет пакеты.
upd_legend() {
  local key rest remote has=0
  [ -f "$UPD_CACHE" ] || return 0
  while read -r key rest; do
    case "$key" in ''|checked) continue ;; esac
    [ -n "$(upd_mark "$key")" ] || continue
    if [ "$has" -eq 0 ]; then
      printf '  %s%s%s\n' "$DIM" "$LBL_UPD_LEGEND" "$NC"
      has=1
    fi
    remote=$(upd_remote "$key")
    printf '  %s  %s → %s%s%s\n' "$DIM" "$key" "$GREEN" "$remote" "$NC"
  done < "$UPD_CACHE"
  return 0
}

# Чтение выбора с оглядкой на фоновую проверку. READ_RC: 0 — ввод получен,
# 1 — перерисовать (пришла проверка), 2 — stdin закрыт (меню завершается).
# На BusyBox/ash USR1 часто НЕ прерывает блокирующий read — поэтому на TTY
# крутим read -t 1 и сами смотрим UPD_REDRAW (перерисовка без Enter).
# Важно: после обрыва SSH [ -t 0 ] становится ложью или read падает сразу —
# без проверки это busy-loop на 100% CPU.
read_choice() {
  local _var="$1"
  READ_RC=0
  if [ -t 0 ]; then
    while true; do
      if [ "$UPD_REDRAW" = 1 ]; then
        UPD_REDRAW=0
        READ_RC=1
        return 1
      fi
      # сессия умерла (SSH drop) — не крутить CPU
      if [ ! -t 0 ]; then
        READ_RC=2
        return 1
      fi
      # timeout 1 с: 0 = строка введена; иначе таймаут/сигнал → снова цикл
      if read -r -t 1 "$_var" 2>/dev/null; then
        return 0
      fi
      if [ ! -t 0 ]; then
        READ_RC=2
        return 1
      fi
      if [ "$UPD_REDRAW" = 1 ]; then
        UPD_REDRAW=0
        READ_RC=1
        return 1
      fi
    done
  fi
  # не TTY (pipe/скрипт): обычный блокирующий read
  if read_menu "$_var"; then
    return 0
  fi
  if [ "$UPD_REDRAW" = 1 ]; then
    UPD_REDRAW=0
    READ_RC=1
    return 1
  fi
  READ_RC=2
  return 1
}

# ---------------------------------------------------------------------------
# Главное меню
# ---------------------------------------------------------------------------
# Выполнить пункт главного меню ($1 = 1..19|S|U|77|88|99|o…).
# return: 0 ок, 2 выход (0/00), 1 неизвестный пункт.
run_menu_choice() {
  local choice="$1"
  case "$choice" in
      1)  menu_install_nfqws || true ;;
      2)  menu_strategy || true ;;
      3)  update_ipset_list || true ;;
      4)  update_rkn_list || true ;;
      5)  menu_dot_doh || true ;;
      6)  menu_change_fake_blob || true ;;
      7)  menu_update_hosts || true ;;
      8)  menu_dns_manage || true ;;
      9)  menu_discord_fullsession || true ;;
      10) menu_dpi_detector || true ;;
      11) menu_awg_manager || true ;;
      12) menu_keenkit || true ;;
      13) menu_usque_keenetic || true ;;
      14) menu_magitrickle || true ;;
      15) menu_telemt || true ;;
      16) menu_tg_ws_proxy_rs || true ;;
      17) menu_firc || true ;;
      18) menu_warpscout || true ;;
      19) menu_antiscan || true ;;
      20) menu_keenloom || true ;;
      21) menu_xkeen || true ;;
      S|s) menu_service || true ;;
      U|u) opkg_upgrade_all || true ;;
      o|O) menu_opera_hidden || true ;;
      77) menu_change_language || true ;;
      88) menu_remove || true ;;
      99) update_self || true ;;
      00|0|"")
        info "$LBL_00."
        return 2
        ;;
      *) warn "${LBL_INVALID:-Invalid menu option}"; return 0 ;;
  esac
  return 0
}

main_menu() {
  ensure_single_instance
  # Разово: битый curl (libnghttp2 / symbol lookup) → warn + wget
  http_client_probe 2>/dev/null || true
  upd_start
  while true; do
    clear 2>/dev/null || true
    echo
    printf '%s\n' "${CYAN}========================================${NC}"
    printf '%s\n' "${CYAN}${BOLD}    NFQWS-MENU (Entware)  v${SCRIPT_VERSION}$(upd_mark menu)${NC}"
    printf '%s\n' "${CYAN}========================================${NC}"
    detect_arch
    show_installed
    upd_legend
    printf '%s\n' "${CYAN}${BOLD}[::]  ${LBL_COMPONENTS}${NC}"
    echo "      1.  $LBL_1"
    echo
    printf '%s\n' "${CYAN}${BOLD}[::]  ${LBL_STRATEGIES}${NC}"
    echo "      2.  $LBL_3"
    echo "      3.  $LBL_4"
    echo "      4.  $LBL_5"
    echo "      5.  $LBL_6"
    echo "      6.  $LBL_7"
    echo "      7.  $LBL_8"
    echo "      8.  $LBL_9"
    echo "      9.  $LBL_DISCORD"
    echo
    printf '%s\n' "${CYAN}${BOLD}[::]  ${LBL_UTILS}${NC}"
    echo "      10. dpi-detector"
    echo "      11. awg-manager"
    echo "      12. KeenKit"
    echo "      13. usque-keenetic"
    echo "      14. MagiTrickle"
    echo "      15. telemt / telemt-panel"
    echo "      16. TG WS Proxy (Go/Rust)"
    echo "      17. firc"
    echo "      18. warpscout"
    echo "      19. Antiscan"
    echo "      20. keenloom"
    echo "      21. XKeen"
    echo
    printf '%s\n' "${CYAN}${BOLD}[::]  ${LBL_REMOVE} [${GREEN}S${CYAN}${BOLD}]  |  ${LBL_LANG} [${GREEN}77${CYAN}${BOLD}]${NC}"
    echo "      88. $LBL_88"
    echo "      99. $LBL_99"
    echo "      00. $LBL_00"
    echo
    ask "$LBL_PROMPT"
    if read_choice choice; then
      :   # обычный путь: выбор разбирается ниже
    elif [ "$READ_RC" = 1 ]; then
      continue    # пришла фоновая проверка версий — перерисуем с метками
    else
      exit 0      # stdin закрыт — тихий выход (не ✗ в промпте)
    fi

    # set -e: ненулевой return иначе завершает скрипт с тем же кодом
    # (выход return 2 → промпт ✗ вместо ✓). Ловим через ||.
    rc=0
    run_menu_choice "$choice" || rc=$?
    if [ "$rc" -eq 2 ]; then
      exit 0
    fi
    [ "$choice" = "77" ] && continue


    # После внешних установщиков stdin часто «грязный» — чистим перед паузой
    drain_stdin
    echo
    ask "$LBL_BACK"
    if read_choice _; then
      :
    elif [ "$READ_RC" = 1 ]; then
      continue
    else
      exit 1
    fi
  done
}

# ---------------------------------------------------------------------------
# Точка входа
# ---------------------------------------------------------------------------
case "$0" in
  /*) SCRIPT_PATH="$0" ;;
  *)  SCRIPT_PATH="$(pwd)/$0" ;;
esac
if [ ! -f "$SCRIPT_PATH" ]; then
  for a in "$0" "$@"; do
    case "$a" in
      *.sh)
        if [ -f "$a" ]; then
          case "$a" in /*) SCRIPT_PATH="$a" ;; *) SCRIPT_PATH="$(pwd)/$a" ;; esac
          break
        fi
        ;;
    esac
  done
fi
export SCRIPT_PATH

ensure_menu_symlink() {
  local target="/opt/nfqws-menu.sh" link="/opt/bin/menu" cur
  if [ ! -f "$target" ] && [ -n "$SCRIPT_PATH" ] && [ -f "$SCRIPT_PATH" ]; then
    case "$SCRIPT_PATH" in /opt/*) target="$SCRIPT_PATH" ;; esac
  fi
  [ -f "$target" ] || return 0
  # curl -o сбрасывает +x — всегда восстанавливаем, иначе menu → Permission denied
  chmod +x "$target" 2>/dev/null || true
  [ -d /opt/bin ] || mkdir -p /opt/bin 2>/dev/null || return 0
  if [ -L "$link" ]; then
    cur=$(readlink "$link" 2>/dev/null || true)
    [ "$cur" = "$target" ] && return 0
  fi
  [ -e "$link" ] && [ ! -L "$link" ] && return 0
  ln -sf "$target" "$link" 2>/dev/null || true
}

ensure_menu_symlink

if ! command -v opkg >/dev/null 2>&1; then
  error "opkg не найден. Скрипт предназначен для Entware (Keenetic/Netcraze)."
  exit 1
fi

# Алиасы CLI → код пункта меню (в нижнем регистре).
# Пустой вывод = help; «-» = неизвестно.
resolve_menu_arg() {
  local a
  a=$(printf '%s' "$1" | tr 'A-Z' 'a-z')
  case "$a" in
    -h|--help|help|h) printf '%s\n' "" ;;
    1|nfqws|install) printf '%s\n' "1" ;;
    2|strategy|strategies) printf '%s\n' "2" ;;
    3|ipset) printf '%s\n' "3" ;;
    4|rkn) printf '%s\n' "4" ;;
    5|dot|doh|dotdoh) printf '%s\n' "5" ;;
    6|blob|fake|fakeblob) printf '%s\n' "6" ;;
    7|hosts) printf '%s\n' "7" ;;
    8|dns) printf '%s\n' "8" ;;
    9|discord) printf '%s\n' "9" ;;
    10|dpi|dpi-detector|dpidetector) printf '%s\n' "10" ;;
    11|awg|awgm|awg-manager|awgmanager) printf '%s\n' "11" ;;
    12|keenkit|kit) printf '%s\n' "12" ;;
    13|usque|usque-keenetic) printf '%s\n' "13" ;;
    14|magitrickle|magi) printf '%s\n' "14" ;;
    15|telemt|telemt-panel) printf '%s\n' "15" ;;
    16|tgws|tg-ws|tgwsrs|tg-ws-proxy|tg-ws-proxy-rs|tgwsgo) printf '%s\n' "16" ;;
    17|firc) printf '%s\n' "17" ;;
    18|warp|warpscout|warps) printf '%s\n' "18" ;;
    19|antiscan|ascn) printf '%s\n' "19" ;;
    20|keenloom|loom) printf '%s\n' "20" ;;
    21|xkeen) printf '%s\n' "21" ;;
    s|service) printf '%s\n' "S" ;;
    u|upgrade|opkg-upgrade) printf '%s\n' "U" ;;
    o|opera|opera-proxy) printf '%s\n' "o" ;;
    77|lang|language) printf '%s\n' "77" ;;
    88|remove|uninstall) printf '%s\n' "88" ;;
    99|self|update|self-update) printf '%s\n' "99" ;;
    0|00|exit|quit) printf '%s\n' "0" ;;
    *) printf '%s\n' "-" ;;
  esac
}

menu_cli_help() {
  echo "Usage: menu [item|alias]"
  echo "  menu                 interactive menu"
  echo "  menu help | menu -h  this help"
  echo
  echo "Items (number or alias):"
  echo "  1  nfqws|install          install NFQWS/NFQWS2"
  echo "  2  strategy               choose strategy"
  echo "  3  ipset                  update IPSet list"
  echo "  4  rkn                    load rkn.list"
  echo "  5  dot|doh                DoT/DoH bypass"
  echo "  6  blob|fake              change fake:blob"
  echo "  7  hosts                  update hosts"
  echo "  8  dns                    manage DoT/DoH"
  echo "  9  discord                Discord fullsession"
  echo "  10 dpi|dpi-detector"
  echo "  11 awg|awgm|awg-manager"
  echo "  12 keenkit|kit"
  echo "  13 usque"
  echo "  14 magitrickle|magi"
  echo "  15 telemt"
  echo "  16 tgws|tg-ws-proxy-rs"
  echo "  17 firc"
  echo "  18 warp|warpscout"
  echo "  19 antiscan|ascn"
  echo "  20 keenloom|loom"
  echo "  21 xkeen"
  echo "  S  service                service tools"
  echo "  U  u|upgrade              upgrade all packages"
  echo "  77 lang                   interface language"
  echo "  88 remove                 remove packages"
  echo "  99 update|self            update this script"
}

# Быстрый запуск: menu 18 | menu warpscout | menu u | menu firc …
if [ -n "${1:-}" ]; then
  _arg=$(resolve_menu_arg "$1")
  case "$_arg" in
    "")
      menu_cli_help
      exit 0
      ;;
    -)
      warn "Unknown item: $1"
      echo "Try: menu help"
      exit 1
      ;;
  esac
  ensure_single_instance
  echo
  printf '%s\n' "${CYAN}${BOLD}NFQWS-MENU v${SCRIPT_VERSION}${NC} → $1 ($_arg)"
  echo
  detect_arch 2>/dev/null || true
  rc=0
  run_menu_choice "$_arg" || rc=$?
  [ "$rc" -eq 2 ] && exit 0
  [ "$rc" -eq 1 ] && exit 1
  exit 0
fi

main_menu
