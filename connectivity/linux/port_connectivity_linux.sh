#!/usr/bin/env bash
# ==============================================================================
# SCRIPT:  port_connectivity_linux.sh
# CONTEXT: TCP_PORT_CONNECTIVITY_TESTER_LINUX
# VERSION: V1
# UPDATED: 2026-10-28 00:00:00
# ==============================================================================
# Linux (bash) version of "port connectivity.ps1" (V6). Same prompts, same
# modes, same TXT/CSV/JSON logging. Full instructions: port_connectivity_linux.md
#
# Quick start:
#   chmod +x port_connectivity_linux.sh
#   ./port_connectivity_linux.sh
#
# Requirements: bash 4+, timeout (coreutils). Optional: getent (DNS lookups),
# ip (source IP per connection). All are standard on modern Linux.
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

VARIABLE_CONTEXT="TCP_PORT_CONNECTIVITY_TESTER_LINUX"
VERSION="V1"
LAST_UPDATED="2026-10-28 00:00:00"
SCRIPT_NAME="$(basename "${BASH_SOURCE[0]:-port_connectivity_linux.sh}")"
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
    SCRIPT_DIR="$(pwd)"
fi

# Seconds to wait for each TCP connection before calling it failed
TCP_TIMEOUT=5
# Maximum entries for the Multiple targets mode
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
echo " Tests TCP connectivity from this host to one or more"
echo " targets across one or more ports. Performs a reverse"
echo " DNS (PTR) lookup per target, and resolves this machine's"
echo " own source host name/IP once at startup. Outputs a"
echo " single grouped summary line per target showing source,"
echo " destination, and Good/Failed ports."
echo " Supports single-target, multiple-target, and CSV file"
echo " input modes (multiple = up to $MAX_MULTIPLE entered one at a time)."
echo " Logs every individual port test as a separate entry."
echo ""
say "$C_YELLOW" " Input/Steps Required:"
echo " 1. Choose single IP/DNS target, multiple targets, or"
echo "    CSV input file."
echo " 2. Enter one or more ports (comma or space separated)."
echo " 3. Set a test interval (0 = run once)."
echo " 4. Enter an optional comment."
echo " 5. Configure output mode (Screen / Log File / Both)."
echo " 6. Source host (this machine) is identified automatically"
echo "    - no input required."
echo ""
say "$C_YELLOW" " CSV Input File Format Example:"
echo " ----------------------------------------"
echo " Target,Ports,Comment"
echo " server01.domain.local,80 443 3389,"
echo " 10.0.5.45,,Backup link check"
echo " server02.domain.local,22,"
echo " ----------------------------------------"
echo " Notes:"
echo "  - Header row is optional; a first column value of"
echo "    'ip', 'dns', or 'target' is auto-detected and skipped."
echo "  - Column 2 (Ports) is optional per row and, if present,"
echo "    overrides the ports entered at the prompt for that row."
echo "  - Column 3 or 4 is used as Comment. Legacy 'S'/'SE'"
echo "    values in column 3 are ignored, not treated as a comment."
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

if ! command -v timeout >/dev/null 2>&1; then
    say "$C_RED" " The 'timeout' command was not found (package: coreutils). Exiting."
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
    ResolvedIP TestedPort SourceIP TCPResultDetail Comment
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

    # In continuous mode the same test runs many times - list each once with a count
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

# Local IP this host would use to reach <ip> (empty if 'ip' is unavailable)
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
# PORT PARSER - accepts comma, space, or mixed separators. Sets PORTS array.
# ==============================================================================
parse_ports() {
    PORTS=()
    local t
    for t in ${1//,/ }; do
        if [[ "$t" =~ ^[0-9]+$ ]] && (( 10#$t >= 1 && 10#$t <= 65535 )); then
            PORTS+=("$((10#$t))")
        else
            say "$C_YELLOW" " WARNING: '$t' is not a valid port number and will be skipped."
        fi
    done
}

read_ports() {   # read_ports <prompt text>
    prompt port_raw "$1"
    parse_ports "$port_raw"
    while (( ${#PORTS[@]} == 0 )); do
        say "$C_YELLOW" " No valid ports found. Please try again."
        prompt port_raw " Enter port(s) - comma or space separated"
        parse_ports "$port_raw"
    done
}

read_interval() {
    prompt INTERVAL ' Enter interval in seconds ("0" = run once)'
    while [[ ! "$INTERVAL" =~ ^[0-9]+$ ]]; do
        say "$C_YELLOW" " Invalid interval. Please enter a whole number."
        prompt INTERVAL ' Enter interval in seconds ("0" = run once)'
    done
    INTERVAL=$((10#$INTERVAL))
}

# ==============================================================================
# CORE TCP TEST - single port, no console output.
# Sets T_OK (true/false), T_SRC (local IP), T_ERR (error text).
# ==============================================================================
test_single_port() {   # test_single_port <connectTarget> <port> <dnsName> <ip> <comment> <targetInput>
    local target="$1" port="$2" dns="$3" rip="$4" comment="$5" input="$6"
    local out rc
    T_OK=false; T_SRC=""; T_ERR=""

    out="$(timeout "$TCP_TIMEOUT" bash -c 'exec 3<>"/dev/tcp/$0/$1"' "$target" "$port" 2>&1)"
    rc=$?

    if (( rc == 0 )); then
        T_OK=true
        is_ipv4 "$target" && T_SRC="$(get_route_source_ip "$target")"
    elif (( rc == 124 )); then
        T_ERR="Connection timed out after $TCP_TIMEOUT seconds"
    else
        out="$(printf '%s\n' "$out" | head -n 1)"
        T_ERR="${out##*: }"
        [[ -z "$T_ERR" ]] && T_ERR="Connection failed (exit code $rc)"
    fi

    if [[ "$T_OK" == true ]]; then
        write_log_event SUCCESS PORT_SUCCESS \
            "TCP port $port to $dns ($rip) succeeded. Source IP: $T_SRC" \
            "TargetInput=$input" "ResolvedDNSName=$dns" "ResolvedIP=$rip" "TestedPort=$port" \
            "SourceIP=$T_SRC" "TCPResultDetail=TCP connect succeeded on port $port" "Comment=$comment"
    else
        write_log_event ERROR PORT_FAILED \
            "TCP port $port to $dns ($rip) failed: $T_ERR" \
            "ErrorMessage=$T_ERR" "TargetInput=$input" "ResolvedDNSName=$dns" "ResolvedIP=$rip" \
            "TestedPort=$port" "SourceIP=$T_SRC" "TCPResultDetail=$T_ERR" "Comment=$comment"
    fi
}

# ==============================================================================
# OUTPUT LINE - grouped summary line per target (screen only)
# MM.dd.yyyy | hh:mm:ss AM | [comment |] SCR:Name_IP | Dest:Name_IP | Good: 443 80 | Failed: 22
# ==============================================================================
write_target_summary_line() {   # <destLabel> <goodPorts> <failedPorts> <comment>
    [[ "$LOG_TO_CONSOLE" == true ]] || return 0
    sayn "$C_WHITE" "$(date '+%m.%d.%Y | %I:%M:%S %p') | "
    if [[ -n "$4" ]]; then
        sayn "$C_CYAN" "$4"; sayn "$C_WHITE" " | "
    fi
    sayn "$C_WHITE" "SCR:$SOURCE_DISPLAY_LABEL | Dest:$1 | Good: "
    if [[ -n "$2" ]]; then sayn "$C_GREEN" "$2"; else sayn "$C_GRAY" "--"; fi
    sayn "$C_WHITE" " | Failed: "
    if [[ -n "$3" ]]; then sayn "$C_RED" "$3"; else sayn "$C_GRAY" "--"; fi
    echo ""
}

# ==============================================================================
# TEST RUNNER - tests all ports for one target, writes summary line
# ==============================================================================
invoke_target_test() {   # invoke_target_test <target> <comment> <ports...>
    local target="$1" comment="$2"; shift 2
    local -a ports=("$@")

    resolve_target_dns "$target"
    local dns="$R_DNS" rip="$R_IP" label="$R_LABEL"

    write_log_event INFO DNS_RESOLVED \
        "DNS resolution for '$target': DNS=$dns IP=$rip" \
        "TargetInput=$target" "ResolvedDNSName=$dns" "ResolvedIP=$rip" \
        "TestedPort=N/A" "TCPResultDetail=DNS resolution only" "Comment=$comment"

    local connect_target="$target"
    [[ -n "$rip" && "$rip" != UnresolvedIP ]] && connect_target="$rip"

    local good="" failed="" port key
    for port in "${ports[@]}"; do
        key="$label:$port"
        test_single_port "$connect_target" "$port" "$dns" "$rip" "$comment" "$target"
        # Counted only once finished, so a test cut off by Ctrl+C isn't "missed"
        DEFAULT_LIST+=("$key")
        if [[ "$T_OK" == true ]]; then
            good+="${good:+ }$port"; SUCCESS_LIST+=("$key")
        else
            failed+="${failed:+ }$port"; FAILURE_LIST+=("$key")
        fi
    done

    write_target_summary_line "$label" "$good" "$failed" "$comment"

    local ports_csv; ports_csv="$(IFS=,; echo "${ports[*]}")"
    write_log_event INFO TARGET_SUMMARY \
        "Target summary: $label | Good: ${good:---} | Failed: ${failed:---}" \
        "TargetInput=$target" "ResolvedDNSName=$dns" "ResolvedIP=$rip" \
        "TestedPort=$ports_csv" "TCPResultDetail=Good=${good:---} Failed=${failed:---}" "Comment=$comment"
}

# ==============================================================================
# MULTIPLE TARGET PROMPT - one at a time until [D]one (or Enter) or max reached
# Sets TARGETS array.
# ==============================================================================
read_multiple_targets() {
    TARGETS=()
    local raw n t dup
    say "$C_GRAY" " Enter up to $MAX_MULTIPLE targets (IP/DNS). Type D (or press Enter) when done."
    while (( ${#TARGETS[@]} < MAX_MULTIPLE )); do
        n=$(( ${#TARGETS[@]} + 1 ))
        if (( n == 1 )); then prompt raw " Enter target #1"
        else                  prompt raw " Enter target #$n | [D]one"
        fi

        if [[ "${raw,,}" =~ ^(d|done)?$ ]]; then
            if (( ${#TARGETS[@]} == 0 )); then
                say "$C_YELLOW" " At least one target is required."
                continue
            fi
            break
        fi

        dup=false
        for t in "${TARGETS[@]}"; do [[ "$t" == "$raw" ]] && dup=true; done
        if [[ "$dup" == true ]]; then
            say "$C_YELLOW" " $raw is already in the list - skipped."
            continue
        fi
        TARGETS+=("$raw")
    done

    (( ${#TARGETS[@]} >= MAX_MULTIPLE )) && say "$C_YELLOW" " Maximum of $MAX_MULTIPLE targets reached."
    say "$C_GRAY" " ${#TARGETS[@]} target(s) entered:"
    for t in "${TARGETS[@]}"; do say "$C_GRAY" "   - $t"; done
}

# ==============================================================================
# SESSION END + SUMMARY  (runs on normal finish AND on Ctrl+C)
# ==============================================================================
SESSION_FINISHED=false
finish_session() {
    [[ "$SESSION_FINISHED" == true ]] && return
    SESSION_FINISHED=true
    local s=${#SUCCESS_LIST[@]} f=${#FAILURE_LIST[@]} e=${#ERROR_LIST[@]}
    write_log_event INFO SESSION_END \
        "Session ended. Succeeded=$s Failed=$f Errors=$e" \
        "TCPResultDetail=Succeeded=$s Failed=$f Errors=$e" "Comment="
    show_script_summary "PORT CONNECTIVITY TEST SUMMARY"
}

on_interrupt() {
    echo ""
    say "$C_YELLOW" " Ctrl+C received - stopping."
    finish_session
    exit 130
}

start_test_loop_notice() {
    trap on_interrupt INT TERM
    (( INTERVAL > 0 )) && { echo ""; say "$C_YELLOW" " Continuous mode: every ${INTERVAL}s. Press Ctrl+C to stop."; }
    [[ "$LOG_TO_CONSOLE" != true ]] && say "$C_YELLOW" " Log-only mode: results are written to the log file(s), not the screen."
    return 0
}

batch_complete() {   # batch_complete <targetInput> <detail> <comment>
    echo ""
    say "$C_BLUE" "[Batch Complete] $(date '+%m.%d.%Y | %I:%M:%S %p')"
    write_log_event INFO BATCH_COMPLETE "Batch complete at $(get_timestamp)" \
        "TargetInput=$1" "TCPResultDetail=$2" "Comment=$3"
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
    prompt TEST_TYPE " Test Mode: [1] Single target | [2] Multiple targets (up to $MAX_MULTIPLE) | [3] Input file"
    [[ "$TEST_TYPE" =~ ^[123]$ ]] && break
    say "$C_YELLOW" " Invalid entry. Please select a valid option."
done

if [[ "$TEST_TYPE" == 1 ]]; then

    prompt TARGET " Enter the URL / IP"
    while [[ -z "$TARGET" ]]; do
        say "$C_YELLOW" " No target entered. Please try again."
        prompt TARGET " Enter the URL / IP"
    done
    read_ports " Enter port(s) - comma or space separated (e.g. 443 80 22)"
    read_interval
    prompt COMMENT " Enter comment (optional - press Enter to skip)"

    initialize_logging "$(get_safe_file_key "$TARGET")"

    write_log_event INFO SESSION_START \
        "Session started. Mode=SingleTarget Target=$TARGET Ports=$(IFS=,; echo "${PORTS[*]}") Interval=${INTERVAL}s" \
        "TargetInput=$TARGET" "TestedPort=$(IFS=,; echo "${PORTS[*]}")" "TCPResultDetail=Interval=$INTERVAL" "Comment=$COMMENT"

    start_test_loop_notice
    while true; do
        invoke_target_test "$TARGET" "$COMMENT" "${PORTS[@]}"
        (( INTERVAL <= 0 )) && break
        sleep "$INTERVAL"
    done

elif [[ "$TEST_TYPE" == 2 ]]; then

    read_multiple_targets
    read_ports " Enter port(s) to test against ALL targets - comma or space separated (e.g. 443 80 22)"
    read_interval
    prompt COMMENT " Enter comment for all targets (optional - press Enter to skip)"

    initialize_logging "multiplehosts"

    write_log_event INFO SESSION_START \
        "Session started. Mode=MultipleTargets Targets=${TARGETS[*]} Ports=$(IFS=,; echo "${PORTS[*]}") Interval=${INTERVAL}s" \
        "TargetInput=${TARGETS[*]}" "TestedPort=$(IFS=,; echo "${PORTS[*]}")" "TCPResultDetail=Interval=$INTERVAL" "Comment=$COMMENT"

    start_test_loop_notice
    while true; do
        for TARGET in "${TARGETS[@]}"; do
            invoke_target_test "$TARGET" "$COMMENT" "${PORTS[@]}"
        done
        batch_complete "${TARGETS[*]}" "All entered targets processed" "$COMMENT"
        (( INTERVAL <= 0 )) && break
        sleep "$INTERVAL"
    done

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

    read_ports " Enter port(s) to test against ALL targets - comma or space separated (e.g. 443 80 22)"
    read_interval

    initialize_logging "multiplehosts"

    write_log_event INFO SESSION_START \
        "Session started. Mode=FileInput File=$INPUT_FILE Ports=$(IFS=,; echo "${PORTS[*]}") Interval=${INTERVAL}s" \
        "TargetInput=$INPUT_FILE" "TestedPort=$(IFS=,; echo "${PORTS[*]}")" "TCPResultDetail=Interval=$INTERVAL" "Comment="

    # Read the file once (strip Windows CR line endings) - same as the .ps1
    mapfile -t LINES < <(tr -d '\r' < "$INPUT_FILE")
    DEFAULT_PORTS=("${PORTS[@]}")

    start_test_loop_notice
    while true; do
        for LINE in "${LINES[@]}"; do
            [[ -z "$(trim "$LINE")" ]] && continue
            [[ "$(trim "$LINE")" == \#* ]] && continue

            IFS=',' read -r -a COLS <<< "$LINE"
            (( ${#COLS[@]} < 1 )) && continue
            TARGET="$(trim "${COLS[0]}")"
            [[ "${TARGET,,}" =~ ^(ip|dns|target)$ ]] && continue
            [[ -z "$TARGET" ]] && continue

            ROW_PORTS=("${DEFAULT_PORTS[@]}")
            if (( ${#COLS[@]} >= 2 )) && [[ -n "$(trim "${COLS[1]}")" ]]; then
                parse_ports "$(trim "${COLS[1]}")"
                (( ${#PORTS[@]} > 0 )) && ROW_PORTS=("${PORTS[@]}")
            fi

            ROW_COMMENT=""
            if (( ${#COLS[@]} >= 4 )); then
                ROW_COMMENT="$(trim "${COLS[3]}")"
            elif (( ${#COLS[@]} >= 3 )); then
                THIRD="$(trim "${COLS[2]}")"
                [[ "$THIRD" != S && "$THIRD" != SE ]] && ROW_COMMENT="$THIRD"
            fi

            invoke_target_test "$TARGET" "$ROW_COMMENT" "${ROW_PORTS[@]}"
        done

        batch_complete "$INPUT_FILE" "All targets in file processed" ""
        (( INTERVAL <= 0 )) && break
        sleep "$INTERVAL"
    done
fi

finish_session
