#!/usr/bin/env bash
# ==============================================================================
# SCRIPT:  url_connectivity_linux.sh
# CONTEXT: URL_CURL_CONNECTIVITY_TESTER_LINUX
# VERSION: V1
# UPDATED: 2026-10-28 00:00:00
# ==============================================================================
# Linux (bash) version of "url connectivity.ps1" (V2). Same prompts, same
# modes, same TXT/CSV/JSON logging. Full instructions: url_connectivity_linux.md
#
# Quick start:
#   chmod +x url_connectivity_linux.sh
#   ./url_connectivity_linux.sh
#
# Requirements: bash 4+, curl. Optional: getent (DNS lookups).
# ==============================================================================

# Must run under bash (not sh/dash) - this check is POSIX-safe on purpose
if [ -z "${BASH_VERSION:-}" ]; then
    echo "This script must be run with bash:  bash $0"
    exit 1
fi
if (( BASH_VERSINFO[0] < 4 )); then
    echo "This script requires bash 4 or newer (found $BASH_VERSION)."
    exit 1
fi

VARIABLE_CONTEXT="URL_CURL_CONNECTIVITY_TESTER_LINUX"
VERSION="V1"
LAST_UPDATED="2026-10-28 00:00:00"
SCRIPT_NAME="$(basename "${BASH_SOURCE[0]:-url_connectivity_linux.sh}")"
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
    SCRIPT_DIR="$(pwd)"
fi

# Curl options applied to every request.
#   -I  = HEAD request (faster)
#   -s  = hide the progress meter
#   -S  = still show error text when -s is used (e.g. "Could not resolve host")
# Add -k to skip certificate checks (e.g. https://<IP address>/... URLs).
CURL_ARGS=(-I -s -S)
# Maximum entries for the Multiple URLs mode
MAX_MULTIPLE=10

# ==============================================================================
# SCREEN HELPERS
# ==============================================================================
C_RESET=$'\e[0m'; C_RED=$'\e[31m'; C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'
C_BLUE=$'\e[94m'; C_CYAN=$'\e[36m'; C_WHITE=$'\e[97m'; C_GRAY=$'\e[90m'

say()  { printf '%s%s%s\n' "$1" "$2" "$C_RESET"; }   # say  <color> <text>
sayn() { printf '%s%s%s'   "$1" "$2" "$C_RESET"; }   # same, no newline

trim() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

# prompt <varname> <text>  - like PowerShell Read-Host, result is trimmed
prompt() {
    local __v
    if ! IFS= read -r -p "$2: " __v; then
        echo
        say "$C_YELLOW" " Input ended. Exiting."
        exit 1
    fi
    __v="${__v//$'\r'/}"
    printf -v "$1" '%s' "$(trim "$__v")"
}

# ==============================================================================
# HEADER
# ==============================================================================
say "$C_WHITE" ""
say "$C_WHITE" "****************************************************"
say "$C_CYAN"  " SCRIPT:  $SCRIPT_NAME"
say "$C_CYAN"  " CONTEXT: $VARIABLE_CONTEXT"
say "$C_CYAN"  " VERSION: $VERSION"
say "$C_CYAN"  " UPDATED: $LAST_UPDATED"
say "$C_WHITE" "****************************************************"
say "$C_YELLOW" " Script Purpose:"
echo " Tests HTTP/HTTPS connectivity from this host to one or"
echo " more URLs using curl with the same options for every"
echo " request. Resolves each URL's host name/IP and this"
echo " machine's own source host name/IP once at startup."
echo " Outputs a single line per URL showing source, destination,"
echo " HTTP status, response time, and SUCCESS/FAILED."
echo " Status 200-399 = SUCCESS, anything else = FAILED."
echo " Supports single-URL, multiple-URL (up to $MAX_MULTIPLE entered one"
echo " at a time), and CSV file input modes, run once or"
echo " continuously on an interval."
echo ""
say "$C_YELLOW" " Input/Steps Required:"
echo " 1. Choose single URL, multiple URLs, or CSV input file."
echo " 2. Set a test interval (0 = run once)."
echo " 3. Enter an optional comment (single/multiple URL mode)."
echo " 4. Configure output mode (Screen / Log File / Both)."
echo " 5. Source host (this machine) is identified automatically"
echo "    - no input required."
echo ""
say "$C_YELLOW" " Curl Options (all requests):"
echo " curl ${CURL_ARGS[*]} <url>"
echo ""
say "$C_YELLOW" " CSV Input File Format Example:"
echo " ----------------------------------------"
echo " URL,Comment"
echo " https://portal.domain.com,Public portal"
echo " https://10.0.5.45/intranetservice,"
echo " #https://disabled.domain.com,Skipped"
echo " ----------------------------------------"
echo " Notes:"
echo "  - Header row is optional; a first column value of"
echo "    'url' or 'target' is auto-detected and skipped."
echo "  - Lines starting with # are skipped."
echo "  - Column 2 (Comment) is optional per row."
echo "  - Press Ctrl+C at any time during testing to stop."
say "$C_WHITE" "****************************************************"

echo ""
say "$C_WHITE" "Do you want to run this script?"
while true; do
    prompt runChoice " [Y]es | [E]xit"
    case "${runChoice,,}" in
        y) break ;;
        e) echo ""; say "$C_YELLOW" "Exiting script. No action has been taken. Have a great day!"; exit 0 ;;
        *) say "$C_RED" " Invalid selection. Please enter Y or E." ;;
    esac
done

echo ""
say "$C_WHITE" "Do you want to clear the terminal before continuing?"
while true; do
    prompt clearChoice " [Y]es | [N]o"
    case "${clearChoice,,}" in
        y) clear 2>/dev/null || printf '\033c'; break ;;
        n) break ;;
        *) say "$C_RED" " Invalid selection. Please enter Y or N." ;;
    esac
done

say "$C_GRAY" "Proceeding..."
echo ""
say "$C_GREEN" "--- Execution Started ---"

if ! command -v curl >/dev/null 2>&1; then
    echo ""
    say "$C_RED" " curl was not found on this machine. Install it first, e.g.:"
    say "$C_RED" "   sudo apt install curl     (Ubuntu/Debian)"
    say "$C_RED" "   sudo dnf install curl     (RHEL/Rocky/Alma/Fedora)"
    exit 1
fi

# ==============================================================================
# GLOBAL LOGGING STATE  (design template - logging and output v2)
# ==============================================================================
LOGGING_ENABLED=false
LOG_FOLDER=""
LOG_BASENAME=""
LOG_TXT_PATH=""
LOG_CSV_PATH=""
LOG_JSON_PATH=""
LOG_DAY=""
LOG_TYPE=""
LOG_TO_CONSOLE=true
OUTPUT_MODE="screen"
if [[ -r /proc/sys/kernel/random/uuid ]]; then
    LOG_SESSION_ID="$(cat /proc/sys/kernel/random/uuid)"
elif command -v uuidgen >/dev/null 2>&1; then
    LOG_SESSION_ID="$(uuidgen | tr 'A-Z' 'a-z')"
else
    LOG_SESSION_ID="$(date +%s)-$$-$RANDOM"
fi

DEBUG_ENABLED=false
DEBUG_MODE=""
DEBUG_TXT_PATH=""
DEBUG_CSV_PATH=""
DEBUG_JSON_PATH=""
DEBUG_LOG_DAY=""

# Source host identity - resolved once at startup, reused for entire session
SOURCE_HOST_NAME=""
SOURCE_HOST_IP=""
SOURCE_DISPLAY_LABEL=""

LOG_FIELDS=(
    Timestamp LogSessionId ScriptName SourceHostName SourceHostIP
    Level Status Message ErrorMessage TargetInput ResolvedDNSName
    ResolvedIP HttpStatus CurlExitCode ResponseTimeMs ResultDetail Comment
)

# ==============================================================================
# LOGGING HELPERS
# ==============================================================================
get_timestamp() { date -u +%Y-%m-%dT%H:%M:%S.%3NZ; }
get_utc_day()   { date -u +%Y%m%d; }

# flat_into <varname> <value> - newlines to spaces + trim, no subshell
# (log writers run on every test, so they avoid $(...) forks)
flat_into() {
    local __s="${2//$'\r'/ }"
    __s="${__s//$'\n'/ }"
    __s="${__s#"${__s%%[![:space:]]*}"}"
    __s="${__s%"${__s##*[![:space:]]}"}"
    printf -v "$1" '%s' "$__s"
}

get_safe_file_key() {
    local s="${1//./_}"
    s="$(printf '%s' "$s" | sed -E 's/[^a-zA-Z0-9_-]+/_/g; s/^_+//; s/_+$//')"
    [[ -z "$s" ]] && s="general"
    printf '%s' "$s"
}


get_display_log_path() {
    if [[ "$LOGGING_ENABLED" != true ]]; then echo "Logging Disabled"; return; fi
    case "$LOG_TYPE" in
        txt)  echo "$LOG_TXT_PATH" ;;
        csv)  echo "$LOG_CSV_PATH" ;;
        json) echo "$LOG_JSON_PATH" ;;
        all)  echo "$LOG_TXT_PATH | $LOG_CSV_PATH | $LOG_JSON_PATH" ;;
        *)    echo "Logging Disabled" ;;
    esac
}

write_txt_header() {   # write_txt_header <path> <utcDay> [extra line]
    {
        printf '=%.0s' {1..70}; echo
        echo "Script Name  : $SCRIPT_NAME"
        echo "Session ID   : $LOG_SESSION_ID"
        echo "Started UTC  : $(get_timestamp)"
        echo "Source Host  : $SOURCE_DISPLAY_LABEL"
        echo "Computer     : $(hostname)"
        echo "User         : ${USER:-$(id -un)}"
        echo "UTC Day      : $2"
        echo "Curl Options : ${CURL_ARGS[*]}"
        [[ -n "${3:-}" ]] && echo "$3"
        printf '=%.0s' {1..70}; echo
        echo
    } >> "$1"
}

# ==============================================================================
# LOG FILE MANAGEMENT  (UTC daily rollover)
# ==============================================================================
ensure_log_files() {
    [[ "$LOGGING_ENABLED" == true ]] || return 0
    local day; day="$(get_utc_day)"
    [[ "$LOG_DAY" == "$day" ]] && return 0
    mkdir -p "$LOG_FOLDER"
    LOG_DAY="$day"
    LOG_TXT_PATH=""; LOG_CSV_PATH=""; LOG_JSON_PATH=""
    if [[ "$LOG_TYPE" == txt || "$LOG_TYPE" == all ]]; then
        LOG_TXT_PATH="$LOG_FOLDER/${LOG_BASENAME}_${day}.txt"
        [[ -f "$LOG_TXT_PATH" ]] || write_txt_header "$LOG_TXT_PATH" "$day"
    fi
    [[ "$LOG_TYPE" == csv  || "$LOG_TYPE" == all ]] && LOG_CSV_PATH="$LOG_FOLDER/${LOG_BASENAME}_${day}.csv"
    [[ "$LOG_TYPE" == json || "$LOG_TYPE" == all ]] && LOG_JSON_PATH="$LOG_FOLDER/${LOG_BASENAME}_${day}.json"
    return 0
}

ensure_debug_log_files() {
    [[ "$DEBUG_ENABLED" == true ]] || return 0
    local day; day="$(get_utc_day)"
    [[ "$DEBUG_LOG_DAY" == "$day" ]] && return 0
    mkdir -p "$LOG_FOLDER"
    DEBUG_LOG_DAY="$day"
    DEBUG_TXT_PATH="$LOG_FOLDER/${LOG_BASENAME}_${day}_debug.txt"
    DEBUG_CSV_PATH="$LOG_FOLDER/${LOG_BASENAME}_${day}_debug.csv"
    DEBUG_JSON_PATH="$LOG_FOLDER/${LOG_BASENAME}_${day}_debug.json"
    [[ -f "$DEBUG_TXT_PATH" ]] || write_txt_header "$DEBUG_TXT_PATH" "$day" "DEBUG LOG"
    return 0
}

# ==============================================================================
# LOG FORMAT WRITERS  - each takes <path> followed by values in LOG_FIELDS order
# ==============================================================================
write_log_txt() {
    local path="$1"; shift
    local out="" i
    for i in "${!LOG_FIELDS[@]}"; do
        [[ $i -gt 0 ]] && out+=" | "
        out+="${LOG_FIELDS[$i]}=${@:$((i+1)):1}"
    done
    printf '%s\n' "$out" >> "$path"
}

write_log_csv() {
    local path="$1"; shift
    local line="" v f
    if [[ ! -s "$path" ]]; then
        for f in "${LOG_FIELDS[@]}"; do line+="\"$f\","; done
        printf '%s\n' "${line%,}" >> "$path"
        line=""
    fi
    # Every field quoted, embedded quotes doubled (same as Export-Csv)
    for v in "$@"; do line+="\"${v//\"/\"\"}\","; done
    printf '%s\n' "${line%,}" >> "$path"
}

write_log_json() {
    local path="$1"; shift
    local out="{" i v
    for i in "${!LOG_FIELDS[@]}"; do
        v="${@:$((i+1)):1}"
        v="${v//\\/\\\\}"; v="${v//\"/\\\"}"; v="${v//$'\t'/\\t}"
        [[ $i -gt 0 ]] && out+=","
        out+="\"${LOG_FIELDS[$i]}\":\"$v\""
    done
    printf '%s}\n' "$out" >> "$path"
}

# ==============================================================================
# PRIMARY LOG ENTRY POINT -- file only, never console
# write_log_event <LEVEL> <STATUS> <MESSAGE> [Field=Value ...]
# SourceHostName/SourceHostIP are added automatically on every call.
# ==============================================================================
write_log_event() {
    [[ "$LOGGING_ENABLED" == true ]] || return 0
    local level="$1" status="$2" message="$3"; shift 3

    local -A row=()
    local kv f
    for kv in "$@"; do row["${kv%%=*}"]="${kv#*=}"; done
    row[Timestamp]="$(get_timestamp)"
    row[LogSessionId]="$LOG_SESSION_ID"
    row[ScriptName]="$SCRIPT_NAME"
    row[SourceHostName]="$SOURCE_HOST_NAME"
    row[SourceHostIP]="$SOURCE_HOST_IP"
    row[Level]="$level"
    row[Status]="$status"
    row[Message]="$message"

    local -a vals=()
    local v
    for f in "${LOG_FIELDS[@]}"; do flat_into v "${row[$f]-}"; vals+=("$v"); done

    local write_main=true
    if [[ "$level" == DEBUG ]]; then
        if [[ "$DEBUG_ENABLED" != true || "$DEBUG_MODE" == D ]]; then write_main=false; fi
    fi

    ensure_log_files
    if [[ "$write_main" == true ]]; then
        [[ "$LOG_TYPE" == txt  || "$LOG_TYPE" == all ]] && write_log_txt  "$LOG_TXT_PATH"  "${vals[@]}"
        [[ "$LOG_TYPE" == csv  || "$LOG_TYPE" == all ]] && write_log_csv  "$LOG_CSV_PATH"  "${vals[@]}"
        [[ "$LOG_TYPE" == json || "$LOG_TYPE" == all ]] && write_log_json "$LOG_JSON_PATH" "${vals[@]}"
    fi
    if [[ "$level" == DEBUG && "$DEBUG_ENABLED" == true && "$DEBUG_MODE" == D ]]; then
        ensure_debug_log_files
        write_log_txt  "$DEBUG_TXT_PATH"  "${vals[@]}"
        write_log_csv  "$DEBUG_CSV_PATH"  "${vals[@]}"
        write_log_json "$DEBUG_JSON_PATH" "${vals[@]}"
    fi
    return 0
}

# ==============================================================================
# LOGGING INITIALIZATION  (design template - logging and output v2)
# ==============================================================================
read_output_mode() {
    while true; do
        prompt raw " Output Mode: [S]creen | [L]og File | [B]oth"
        case "${raw,,}" in
            s) OUTPUT_MODE=screen; return ;;
            l) OUTPUT_MODE=log;    return ;;
            b) OUTPUT_MODE=both;   return ;;
            *) say "$C_YELLOW" " Invalid entry. Please select a valid option." ;;
        esac
    done
}

read_log_type() {
    while true; do
        prompt raw " Log Format: [T]XT | [C]SV | [J]SON | [A]ll"
        case "${raw,,}" in
            t|txt)  LOG_TYPE=txt;  return ;;
            c|csv)  LOG_TYPE=csv;  return ;;
            j|json) LOG_TYPE=json; return ;;
            a|all)  LOG_TYPE=all;  return ;;
            *) say "$C_YELLOW" " Invalid entry. Please select a valid option." ;;
        esac
    done
}

read_log_folder() {   # read_log_folder <default>
    while true; do
        say "$C_GRAY" " Default Log Folder: $1"
        prompt raw " Log Folder: [D]efault | [C]ustom"
        case "${raw,,}" in
            d) LOG_FOLDER="$1"; return ;;
            c)
                prompt custom " Enter full folder path for log files"
                custom="${custom%\"}"; custom="${custom#\"}"
                custom="${custom/#\~/$HOME}"
                if [[ -n "$custom" ]]; then LOG_FOLDER="$custom"; return; fi
                say "$C_YELLOW" " Invalid path. Please try again."
                ;;
            *) say "$C_YELLOW" " Invalid entry. Please select a valid option." ;;
        esac
    done
}

read_yes_no() {   # read_yes_no <prompt>  -> returns 0 for yes, 1 for no
    while true; do
        prompt raw "$1"
        case "${raw,,}" in
            y|yes) return 0 ;;
            n|no)  return 1 ;;
            *) say "$C_YELLOW" " Invalid entry. Please enter [Y]es or [N]o." ;;
        esac
    done
}

read_debug_mode() {
    while true; do
        prompt raw " Debug Mode: [I]nsert into main logs | [D]edicated debug log files"
        case "${raw,,}" in
            i) DEBUG_MODE=I; return ;;
            d) DEBUG_MODE=D; return ;;
            *) say "$C_YELLOW" " Invalid entry. Please select a valid option." ;;
        esac
    done
}

initialize_logging() {   # initialize_logging <contextKey>
    local default_folder="$SCRIPT_DIR/Logs"

    echo ""
    say "$C_WHITE" "****************************************************"
    say "$C_CYAN"  " Logging and Output Setup"
    say "$C_WHITE" "****************************************************"

    read_output_mode
    case "$OUTPUT_MODE" in
        screen)
            LOG_TO_CONSOLE=true; LOGGING_ENABLED=false
            say "$C_YELLOW" " Screen-only mode. File logging disabled."
            say "$C_WHITE" "****************************************************"
            return ;;
        log)  LOG_TO_CONSOLE=false; LOGGING_ENABLED=true ;;
        both) LOG_TO_CONSOLE=true;  LOGGING_ENABLED=true ;;
    esac

    read_log_type
    read_log_folder "$default_folder"
    LOG_BASENAME="$(get_safe_file_key "$SCRIPT_NAME")_$(get_safe_file_key "$1")"
    LOG_BASENAME="${LOG_BASENAME,,}"

    if read_yes_no " Enable debug logging? [Y]es | [N]o"; then
        DEBUG_ENABLED=true; read_debug_mode
    else
        DEBUG_ENABLED=false; DEBUG_MODE=""
    fi

    if ! mkdir -p "$LOG_FOLDER" 2>/dev/null || [[ ! -w "$LOG_FOLDER" ]]; then
        say "$C_RED" " Cannot create or write to log folder: $LOG_FOLDER"
        say "$C_RED" " Choose a folder you have write access to (e.g. $HOME/Logs). Exiting."
        exit 1
    fi

    ensure_log_files
    [[ "$DEBUG_ENABLED" == true && "$DEBUG_MODE" == D ]] && ensure_debug_log_files

    say "$C_CYAN"  " Logging Active -> $(get_display_log_path)"
    say "$C_WHITE" "****************************************************"
}

# ==============================================================================
# SUMMARY TRACKING  (design template - summary output and results syntax v4)
# ==============================================================================
SUCCESS_LIST=()
FAILURE_LIST=()
ERROR_LIST=()
DEFAULT_LIST=()

print_grouped() {   # print_grouped <color> <label> <items...>
    local color="$1" label="$2"; shift 2
    [[ $# -eq 0 ]] && return
    local count item
    while read -r count item; do
        say "$color" " $label $item (x$count)"
    done < <(printf '%s\n' "$@" | sort | uniq -c)
}

show_script_summary() {
    echo ""
    say "$C_BLUE"  "--- ${1:-TEST SUMMARY} ---"
    say "$C_CYAN"  " Script:          $SCRIPT_NAME"
    say "$C_CYAN"  " Session ID:      $LOG_SESSION_ID"
    say "$C_CYAN"  " Source Host:     $SOURCE_DISPLAY_LABEL"
    say "$C_WHITE" " Total Tests:     ${#DEFAULT_LIST[@]}"
    say "$C_GREEN" " Total Succeeded: ${#SUCCESS_LIST[@]}"
    say "$C_RED"   " Total Failed:    ${#FAILURE_LIST[@]}"
    say "$C_RED"   " Total Errors:    ${#ERROR_LIST[@]}"

    # In continuous mode the same URL is tested many times - list each once with a count
    print_grouped "$C_GREEN" "[+] Succeeded:" "${SUCCESS_LIST[@]}"
    print_grouped "$C_RED"   "[-] Failed:   " "${FAILURE_LIST[@]}"
    print_grouped "$C_RED"   "[E] Error:    " "${ERROR_LIST[@]}"

    local missed=$(( ${#DEFAULT_LIST[@]} - ${#SUCCESS_LIST[@]} - ${#FAILURE_LIST[@]} - ${#ERROR_LIST[@]} ))
    if (( missed > 0 )); then say "$C_RED"  " Total Missed:    $missed"
    else                      say "$C_GRAY" " Total Missed:    0"
    fi

    local status_color="$C_BLUE"
    (( missed > 0 || ${#ERROR_LIST[@]} > 0 )) && status_color="$C_RED"
    say "$status_color" "--------------------------"
    say "$status_color" "Done."
    echo ""
}

# ==============================================================================
# DNS HELPER - reverse lookup with NoPTR fallback. Sets R_IP, R_DNS, R_LABEL.
# ==============================================================================
is_ipv4() { [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; }

resolve_target_dns() {
    local t="$1" name="" ip=""
    R_IP=""; R_DNS=""; R_LABEL=""

    if is_ipv4 "$t"; then
        R_IP="$t"
        if command -v getent >/dev/null 2>&1; then
            name="$(getent hosts "$t" 2>/dev/null | awk 'NR==1{print $2}')"
        fi
        if [[ -n "$name" && "$name" != "$t" ]]; then
            R_DNS="$name"; R_LABEL="${name}_${t}"
        else
            R_DNS="NoPTR"; R_LABEL="NoPTR_${t}"
        fi
    else
        R_DNS="$t"
        if command -v getent >/dev/null 2>&1; then
            ip="$(getent ahostsv4 "$t" 2>/dev/null | awk 'NR==1{print $1}')"
        fi
        if [[ -n "$ip" ]]; then
            R_IP="$ip"; R_LABEL="${t}_${ip}"
        else
            R_IP="UnresolvedIP"; R_LABEL="${t}_UnresolvedIP"
        fi
    fi
}

get_route_source_ip() {
    command -v ip >/dev/null 2>&1 || return 0
    ip route get "$1" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}'
}

resolve_source_host() {
    SOURCE_HOST_NAME="$(hostname -f 2>/dev/null)"
    [[ -z "$SOURCE_HOST_NAME" ]] && SOURCE_HOST_NAME="$(hostname)"
    # Primary outbound IP (avoids 127.0.1.1 that many distros map the hostname to)
    SOURCE_HOST_IP="$(get_route_source_ip 1.1.1.1)"
    if [[ -z "$SOURCE_HOST_IP" ]]; then
        SOURCE_HOST_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
    fi
    if [[ -z "$SOURCE_HOST_IP" ]]; then
        resolve_target_dns "$SOURCE_HOST_NAME"
        SOURCE_HOST_IP="$R_IP"
    fi
    SOURCE_DISPLAY_LABEL="${SOURCE_HOST_NAME}_${SOURCE_HOST_IP}"
}

# ==============================================================================
# URL HELPERS
# ==============================================================================
# Adds https:// when no scheme was typed so the host parse and curl agree
normalize_url() {
    local u; u="$(trim "$1")"
    [[ "$u" =~ ^[a-zA-Z][a-zA-Z0-9+.-]*:// ]] || u="https://$u"
    printf '%s' "$u"
}

get_url_host() {
    local h="${1#*://}"
    h="${h%%/*}"; h="${h%%\?*}"; h="${h%%#*}"
    h="${h##*@}"
    if [[ "$h" == \[* ]]; then h="${h%%]*}"; h="${h#[}"   # [IPv6]:port
    else                       h="${h%%:*}"
    fi
    printf '%s' "$h"
}

now_ms() { date +%s%3N; }

# ==============================================================================
# CORE CURL TEST - single URL, no console output.
# Sets U_OK, U_STATUS, U_EXIT, U_MS, U_ERR.
# ==============================================================================
test_single_url() {   # test_single_url <url> <dnsName> <ip> <comment>
    local url="$1" dns="$2" rip="$3" comment="$4"
    local output start end
    U_OK=false; U_STATUS=0; U_EXIT=0; U_MS=0; U_ERR=""

    start="$(now_ms)"
    output="$(curl "${CURL_ARGS[@]}" "$url" 2>&1)"
    U_EXIT=$?
    end="$(now_ms)"
    U_MS=$(( end - start ))
    output="${output//$'\r'/}"

    # Take the LAST HTTP status line so a proxy "HTTP/1.1 200 Connection
    # established" line doesn't mask the real one.
    U_STATUS="$(printf '%s\n' "$output" | awk '/^HTTP\// && $2 ~ /^[0-9][0-9][0-9]$/ {s=$2} END {print s+0}')"

    if (( U_EXIT != 0 )); then
        U_ERR="$(printf '%s\n' "$output" | grep '^curl:' | tr '\n' ' ')"
        U_ERR="$(trim "$U_ERR")"
        [[ -z "$U_ERR" ]] && U_ERR="curl exit code $U_EXIT"
    elif (( U_STATUS == 0 )); then
        U_ERR="No HTTP status line returned"
    fi

    (( U_STATUS >= 200 && U_STATUS < 400 )) && U_OK=true
    [[ "$U_OK" != true && -z "$U_ERR" ]] && U_ERR="HTTP status $U_STATUS"

    if [[ "$U_OK" == true ]]; then
        write_log_event SUCCESS URL_SUCCESS \
            "curl $url ($rip) succeeded. HTTP $U_STATUS in $U_MS ms" \
            "TargetInput=$url" "ResolvedDNSName=$dns" "ResolvedIP=$rip" "HttpStatus=$U_STATUS" \
            "CurlExitCode=$U_EXIT" "ResponseTimeMs=$U_MS" "ResultDetail=HTTP $U_STATUS" "Comment=$comment"
    else
        write_log_event ERROR URL_FAILED \
            "curl $url ($rip) failed. HTTP $U_STATUS: $U_ERR" \
            "ErrorMessage=$U_ERR" "TargetInput=$url" "ResolvedDNSName=$dns" "ResolvedIP=$rip" \
            "HttpStatus=$U_STATUS" "CurlExitCode=$U_EXIT" "ResponseTimeMs=$U_MS" "ResultDetail=$U_ERR" "Comment=$comment"
    fi

    local raw_joined; raw_joined="$(printf '%s\n' "$output" | sed '/^$/d' | awk 'BEGIN{ORS=" || "} {print}')"
    write_log_event DEBUG CURL_RAW_OUTPUT "Raw curl output for $url" \
        "TargetInput=$url" "CurlExitCode=$U_EXIT" "ResultDetail=${raw_joined% || }" "Comment=$comment"
}

# ==============================================================================
# OUTPUT LINE - one line per URL test (screen only)
# MM.dd.yyyy | hh:mm:ss AM | [comment |] SCR:Name_IP | Dest:Name_IP | URL | Status: 200 | 123 ms | SUCCESS
# ==============================================================================
write_url_result_line() {   # <destLabel> <url> <comment>
    [[ "$LOG_TO_CONSOLE" == true ]] || return 0
    sayn "$C_WHITE" "$(date '+%m.%d.%Y | %I:%M:%S %p') | "
    if [[ -n "$3" ]]; then
        sayn "$C_CYAN" "$3"; sayn "$C_WHITE" " | "
    fi
    sayn "$C_WHITE" "SCR:$SOURCE_DISPLAY_LABEL | Dest:$1 | "
    sayn "$C_CYAN"  "$2"
    sayn "$C_WHITE" " | Status: "
    if [[ "$U_OK" == true ]]; then sayn "$C_GREEN" "$U_STATUS"; else sayn "$C_RED" "$U_STATUS"; fi
    sayn "$C_WHITE" " | $U_MS ms | "
    if [[ "$U_OK" == true ]]; then
        say "$C_GREEN" "SUCCESS"
    else
        sayn "$C_RED" "FAILED"
        say "$C_GRAY" " ($U_ERR)"
    fi
}

# ==============================================================================
# TEST RUNNER - resolves host, curls the URL, writes result line
# ==============================================================================
declare -A DNS_CACHE_IP=() DNS_CACHE_NAME=() DNS_CACHE_LABEL=()

invoke_url_test() {   # invoke_url_test <url> <comment>
    local url="$1" comment="$2" host
    host="$(get_url_host "$url")"

    if [[ -z "$host" ]]; then
        DEFAULT_LIST+=("$url"); ERROR_LIST+=("$url")
        say "$C_RED" " [E] Invalid URL, skipped: $url"
        write_log_event ERROR URL_INVALID "Invalid URL '$url' - could not parse host" \
            "TargetInput=$url" "ErrorMessage=Could not parse host from URL" "Comment=$comment"
        return
    fi

    # DNS label is cached per host so continuous mode doesn't re-resolve every pass
    if [[ -z "${DNS_CACHE_LABEL[$host]+x}" ]]; then
        resolve_target_dns "$host"
        DNS_CACHE_IP[$host]="$R_IP"; DNS_CACHE_NAME[$host]="$R_DNS"; DNS_CACHE_LABEL[$host]="$R_LABEL"
        write_log_event INFO DNS_RESOLVED \
            "DNS resolution for '$host': DNS=$R_DNS IP=$R_IP" \
            "TargetInput=$url" "ResolvedDNSName=$R_DNS" "ResolvedIP=$R_IP" \
            "ResultDetail=DNS resolution only" "Comment=$comment"
    fi

    test_single_url "$url" "${DNS_CACHE_NAME[$host]}" "${DNS_CACHE_IP[$host]}" "$comment"

    # Counted only once finished, so a test cut off by Ctrl+C isn't "missed"
    DEFAULT_LIST+=("$url")
    if [[ "$U_OK" == true ]]; then SUCCESS_LIST+=("$url")
    else                           FAILURE_LIST+=("$url")
    fi

    write_url_result_line "${DNS_CACHE_LABEL[$host]}" "$url" "$comment"
}

read_interval() {
    prompt INTERVAL ' Enter interval in seconds ("0" = run once)'
    while [[ ! "$INTERVAL" =~ ^[0-9]+$ ]]; do
        say "$C_YELLOW" " Invalid interval. Please enter a whole number (0 or greater)."
        prompt INTERVAL ' Enter interval in seconds ("0" = run once)'
    done
    INTERVAL=$((10#$INTERVAL))
}

# Prompts for URLs one at a time until [D]one (or Enter) or the max is reached.
# Sets MULTI_URLS array.
read_multiple_urls() {
    MULTI_URLS=()
    local raw n u x dup
    say "$C_GRAY" " Enter up to $MAX_MULTIPLE URLs. Type D (or press Enter) when done."
    while (( ${#MULTI_URLS[@]} < MAX_MULTIPLE )); do
        n=$(( ${#MULTI_URLS[@]} + 1 ))
        if (( n == 1 )); then prompt raw " Enter URL #1"
        else                  prompt raw " Enter URL #$n | [D]one"
        fi

        if [[ "${raw,,}" =~ ^(d|done)?$ ]]; then
            if (( ${#MULTI_URLS[@]} == 0 )); then
                say "$C_YELLOW" " At least one URL is required."
                continue
            fi
            break
        fi

        u="$(normalize_url "$raw")"
        dup=false
        for x in "${MULTI_URLS[@]}"; do [[ "$x" == "$u" ]] && dup=true; done
        if [[ "$dup" == true ]]; then
            say "$C_YELLOW" " $u is already in the list - skipped."
            continue
        fi
        MULTI_URLS+=("$u")
    done

    (( ${#MULTI_URLS[@]} >= MAX_MULTIPLE )) && say "$C_YELLOW" " Maximum of $MAX_MULTIPLE URLs reached."
    say "$C_GRAY" " ${#MULTI_URLS[@]} URL(s) entered:"
    for u in "${MULTI_URLS[@]}"; do say "$C_GRAY" "   - $u"; done
}

# ==============================================================================
# SESSION END + SUMMARY  (runs on normal finish AND on Ctrl+C)
# ==============================================================================
PASS=0
SESSION_FINISHED=false
finish_session() {
    [[ "$SESSION_FINISHED" == true ]] && return
    SESSION_FINISHED=true
    local s=${#SUCCESS_LIST[@]} f=${#FAILURE_LIST[@]} e=${#ERROR_LIST[@]}
    write_log_event INFO SESSION_END \
        "Session ended after $PASS pass(es). Succeeded=$s Failed=$f Errors=$e" \
        "ResultDetail=Passes=$PASS Succeeded=$s Failed=$f Errors=$e" "Comment="
    show_script_summary "URL CONNECTIVITY TEST SUMMARY"
}

on_interrupt() {
    echo ""
    say "$C_YELLOW" " Ctrl+C received - stopping."
    finish_session
    exit 130
}

# ==============================================================================
# MAIN
# ==============================================================================
echo ""
say "$C_WHITE" "****************************************************"
say "$C_GRAY"  " Resolving source host (this machine)..."
resolve_source_host
say "$C_GRAY"  " Source Host -> $SOURCE_DISPLAY_LABEL"
say "$C_WHITE" "****************************************************"

while true; do
    prompt TEST_TYPE " Test Mode: [1] Single URL | [2] Multiple URLs (up to $MAX_MULTIPLE) | [3] Input file"
    [[ "$TEST_TYPE" =~ ^[123]$ ]] && break
    say "$C_YELLOW" " Invalid entry. Please select a valid option."
done

# Parallel arrays: ENTRY_URLS[i] / ENTRY_COMMENTS[i]
ENTRY_URLS=()
ENTRY_COMMENTS=()

if [[ "$TEST_TYPE" == 1 ]]; then

    prompt URL_RAW " Enter the URL (e.g. https://server.domain.com/path)"
    while [[ -z "$URL_RAW" ]]; do
        say "$C_YELLOW" " No URL entered. Please try again."
        prompt URL_RAW " Enter the URL (e.g. https://server.domain.com/path)"
    done
    URL="$(normalize_url "$URL_RAW")"
    read_interval
    prompt COMMENT " Enter comment (optional - press Enter to skip)"

    ENTRY_URLS+=("$URL"); ENTRY_COMMENTS+=("$COMMENT")
    CONTEXT_KEY="$(get_safe_file_key "$(get_url_host "$URL")")"
    SOURCE_LABEL="$URL"
    MODE_LABEL="SingleUrl"

elif [[ "$TEST_TYPE" == 2 ]]; then

    read_multiple_urls
    read_interval
    prompt COMMENT " Enter comment for all URLs (optional - press Enter to skip)"

    for u in "${MULTI_URLS[@]}"; do ENTRY_URLS+=("$u"); ENTRY_COMMENTS+=("$COMMENT"); done
    CONTEXT_KEY="multipleurls"
    SOURCE_LABEL="${MULTI_URLS[*]}"
    MODE_LABEL="MultipleUrls"

else

    echo ""
    say "$C_WHITE"  "****************************************************"
    say "$C_YELLOW" " Input File Setup"
    say "$C_WHITE"  "****************************************************"

    while true; do
        prompt INPUT_FILE " Enter the path to the input CSV file"
        INPUT_FILE="${INPUT_FILE%\"}"; INPUT_FILE="${INPUT_FILE#\"}"
        INPUT_FILE="${INPUT_FILE%\'}"; INPUT_FILE="${INPUT_FILE#\'}"
        INPUT_FILE="${INPUT_FILE/#\~/$HOME}"
        [[ -n "$INPUT_FILE" && -f "$INPUT_FILE" && -r "$INPUT_FILE" ]] && break
        say "$C_RED" " File not found: $INPUT_FILE"
    done

    # Strip Windows CR line endings so files made in Excel/Notepad work
    while IFS= read -r LINE || [[ -n "$LINE" ]]; do
        LINE="${LINE//$'\r'/}"
        [[ -z "$(trim "$LINE")" ]] && continue
        [[ "$(trim "$LINE")" == \#* ]] && continue

        # Split on the first comma only - URLs with query strings may contain more
        FIRST="$(trim "${LINE%%,*}")"
        ROW_COMMENT=""
        [[ "$LINE" == *,* ]] && ROW_COMMENT="$(trim "${LINE#*,}")"
        [[ "${FIRST,,}" =~ ^(url|target)$ ]] && continue
        [[ -z "$FIRST" ]] && continue

        ENTRY_URLS+=("$(normalize_url "$FIRST")"); ENTRY_COMMENTS+=("$ROW_COMMENT")
    done < "$INPUT_FILE"

    if (( ${#ENTRY_URLS[@]} == 0 )); then
        say "$C_RED" " No URLs found in $INPUT_FILE. Exiting."
        exit 1
    fi
    say "$C_GRAY" " Loaded ${#ENTRY_URLS[@]} URL(s) from file."

    read_interval
    CONTEXT_KEY="multipleurls"
    SOURCE_LABEL="$INPUT_FILE"
    MODE_LABEL="FileInput"
fi

initialize_logging "$CONTEXT_KEY"

write_log_event INFO SESSION_START \
    "Session started. Mode=$MODE_LABEL Source=$SOURCE_LABEL URLs=${#ENTRY_URLS[@]} Interval=${INTERVAL}s CurlArgs=${CURL_ARGS[*]}" \
    "TargetInput=$SOURCE_LABEL" "ResultDetail=Interval=$INTERVAL" "Comment="

trap on_interrupt INT TERM
if (( INTERVAL > 0 )); then
    echo ""
    say "$C_YELLOW" " Continuous mode: every ${INTERVAL}s. Press Ctrl+C to stop."
fi
[[ "$LOG_TO_CONSOLE" != true ]] && say "$C_YELLOW" " Log-only mode: results are written to the log file(s), not the screen."

while true; do
    PASS=$(( PASS + 1 ))
    for i in "${!ENTRY_URLS[@]}"; do
        invoke_url_test "${ENTRY_URLS[$i]}" "${ENTRY_COMMENTS[$i]}"
    done

    if (( ${#ENTRY_URLS[@]} > 1 )); then
        echo ""
        say "$C_BLUE" "[Batch $PASS Complete] $(date '+%m.%d.%Y | %I:%M:%S %p')"
        write_log_event INFO BATCH_COMPLETE "Batch $PASS complete at $(get_timestamp)" \
            "TargetInput=$SOURCE_LABEL" "ResultDetail=All URLs processed" "Comment="
    fi

    (( INTERVAL <= 0 )) && break
    sleep "$INTERVAL"
done

finish_session
