#!/usr/bin/env bash
# relay.sh — lifecycle wrapper for the local TLS relay (design D7/D9).
#
# Codebender does not handroll TLS (D7). A local relay terminates TLS for the
# configured provider host(s); the harness speaks plain HTTP/1.1 to loopback.
# The harness never manages the relay (D9) — this script owns its lifecycle.
#
# Configuration is data, not logic. The wrapper reads an stunnel config file
# with one stanza per provider host (see relay.conf.example):
#
#     foreground = yes
#     [openrouter]
#     client  = yes
#     accept  = 127.0.0.1:8443
#     connect = openrouter.ai:443
#     sni     = openrouter.ai
#
# It reads the `accept` lines to know which ports it owns, forces foreground
# mode at runtime (so the pid it records is real), and logs to a fixed file.
#
# Subcommands:
#   start      start the relay for every stanza (idempotent)
#   stop       stop the relay
#   status     report state (exit 0 running, 3 stopped)
#   restart    stop then start
#   logs [-f]  show (or follow) the log file
#   config     print resolved paths
#   selftest   offline self-check: start/idempotency/refusal/stop
#   help       this text
#
# Environment overrides:
#   CODEBENDER_RELAY_CONF   stunnel config   (default ~/.config/codebender/relay.conf)
#   CODEBENDER_RELAY_STATE  state directory  (default ~/.local/state/codebender)
#   CODEBENDER_RELAY_LOG    log file         (default $STATE/relay.log)
#   CODEBENDER_RELAY_PID    pid file         (default $STATE/relay.pid)
#   CODEBENDER_RELAY_BIN    stunnel binary   (default: stunnel4, then stunnel)
set -euo pipefail

self_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
example_conf="$self_dir/relay.conf.example"

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
state_home="${XDG_STATE_HOME:-$HOME/.local/state}"

conf="${CODEBENDER_RELAY_CONF:-$config_home/codebender/relay.conf}"
state="${CODEBENDER_RELAY_STATE:-$state_home/codebender}"
pidfile="${CODEBENDER_RELAY_PID:-$state/relay.pid}"
logfile="${CODEBENDER_RELAY_LOG:-$state/relay.log}"
runtime_conf="$state/relay.runtime.conf"

info() { printf 'relay: %s\n' "$*"; }
warn() { printf 'relay: warning: %s\n' "$*" >&2; }
die()  { printf 'relay: error: %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,36p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# --- discovery ---------------------------------------------------------------

# Print a usable stunnel binary, or nothing.
which_stunnel() {
    if [[ -n "${CODEBENDER_RELAY_BIN:-}" ]]; then
        [[ -x "$CODEBENDER_RELAY_BIN" ]] && printf '%s\n' "$CODEBENDER_RELAY_BIN"
        return 0
    fi
    local b
    for b in stunnel4 stunnel; do
        if command -v "$b" >/dev/null 2>&1; then command -v "$b"; return 0; fi
    done
    return 0
}

find_bin() {
    local b
    b="$(which_stunnel)"
    [[ -n "$b" ]] || die "stunnel not found; install it: sudo apt-get install stunnel4"
    printf '%s\n' "$b"
}

# --- config ------------------------------------------------------------------

ensure_conf() {
    [[ -f "$conf" ]] && return 0
    [[ -f "$example_conf" ]] || die "no config at $conf and no example at $example_conf"
    mkdir -p "$(dirname -- "$conf")"
    cp -- "$example_conf" "$conf"
    info "created default config: $conf"
}

# Print "host port" for every `accept` line in a stunnel config.
parse_accepts() {
    awk '
        /^[[:space:]]*#/ { next }
        /^[[:space:]]*accept[[:space:]]*=/ {
            line = $0
            sub(/^[^=]*=[[:space:]]*/, "", line)
            sub(/[[:space:]]*$/, "", line)
            n = split(line, parts, ":")
            if (n >= 2)      print parts[1], parts[n]
            else if (n == 1) print "0.0.0.0", parts[1]
        }
    ' "$1"
}

# Build the runtime config: same stanzas, but guarantee foreground mode so the
# pid we record is the real stunnel process (a later global wins in stunnel).
write_runtime_conf() {
    mkdir -p -- "$state"
    awk '
        BEGIN { injected = 0 }
        /^[[:space:]]*\[/ && !injected { print "foreground = yes"; injected = 1 }
        { print }
        END { if (!injected) print "foreground = yes" }
    ' "$conf" >"$runtime_conf"
}

# --- process / port helpers --------------------------------------------------

port_in_use() { # port
    ss -H -ltn "sport = :$1" 2>/dev/null | grep -q .
}

port_holder() { # port -> "name (pid N)" or "unknown process"
    local out name pid
    out="$(ss -H -ltnp "sport = :$1" 2>/dev/null | head -n1 || true)"
    if [[ -n "$out" ]]; then
        name="$(sed -n 's/.*users:((\"\([^"]*\)\".*/\1/p' <<<"$out")"
        pid="$(sed -n 's/.*pid=\([0-9][0-9]*\).*/\1/p' <<<"$out")"
        if [[ -n "$name" || -n "$pid" ]]; then
            printf '%s (pid %s)\n' "${name:-?}" "${pid:-?}"
            return 0
        fi
    fi
    out="$(lsof -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null | sed -n '2p' || true)"
    if [[ -n "$out" ]]; then
        printf '%s (pid %s)\n' "$(awk '{print $1}' <<<"$out")" "$(awk '{print $2}' <<<"$out")"
        return 0
    fi
    printf 'unknown process\n'
}

read_pid() { [[ -f "$pidfile" ]] && head -n1 -- "$pidfile" || true; }
pid_alive() { [[ -n "${1:-}" ]] && kill -0 "$1" 2>/dev/null; }
pid_is_stunnel() {
    local comm
    comm="$(ps -o comm= -p "$1" 2>/dev/null || true)"
    [[ "$comm" == *stunnel* ]]
}

# Print the live relay pid from the pid file, or nothing.
managed_pid() {
    local pid
    pid="$(read_pid)"
    if pid_alive "$pid" && pid_is_stunnel "$pid"; then printf '%s\n' "$pid"; fi
}

# --- commands ----------------------------------------------------------------

cmd_start() {
    ensure_conf
    [[ -f "$conf" ]] || die "config not found: $conf"

    local accepts
    accepts="$(parse_accepts "$conf")"
    [[ -n "$accepts" ]] || die "no 'accept' stanzas in $conf"

    local bin
    bin="$(find_bin)"

    # Idempotent: our relay is already up.
    local pid
    pid="$(managed_pid)"
    if [[ -n "$pid" ]]; then
        info "already running (pid $pid); nothing to do"
        return 0
    fi
    if [[ -f "$pidfile" ]]; then
        warn "removing stale pid file: $pidfile"
        rm -f -- "$pidfile"
    fi

    # Refuse if any configured port is held by something that is not us.
    local host port
    while read -r host port; do
        [[ -n "$port" ]] || continue
        if port_in_use "$port"; then
            die "$host:$port is already in use by $(port_holder "$port"); refusing to start"
        fi
    done <<<"$accepts"

    write_runtime_conf
    mkdir -p -- "$state"
    printf '\n===== relay start %s =====\n' "$(date -Is)" >>"$logfile"

    nohup "$bin" "$runtime_conf" >>"$logfile" 2>&1 &
    local newpid=$!
    printf '%s\n' "$newpid" >"$pidfile"

    # Wait (briefly) for every listener to open.
    local ok=1 deadline=$((SECONDS + 5))
    while read -r host port; do
        [[ -n "$port" ]] || continue
        while ! port_in_use "$port"; do
            pid_alive "$newpid" || break
            (( SECONDS < deadline )) || break
            sleep 0.1
        done
        if ! port_in_use "$port"; then
            ok=0
            warn "relay did not open $host:$port"
        fi
    done <<<"$accepts"

    if (( ! ok )); then
        warn "startup failed; last log lines:"
        tail -n 20 -- "$logfile" >&2 2>/dev/null || true
        kill "$newpid" 2>/dev/null || true
        rm -f -- "$pidfile"
        die "failed to start relay (see $logfile)"
    fi

    info "started (pid $newpid)"
    while read -r host port; do
        [[ -n "$port" ]] || continue
        info "  listening on $host:$port"
    done <<<"$accepts"
    info "  log: $logfile"
}

cmd_stop() {
    local pid
    pid="$(read_pid)"
    if [[ -z "$pid" ]]; then
        info "not running (no pid file)"
        return 0
    fi
    if ! pid_alive "$pid"; then
        warn "removing stale pid file: $pidfile"
        rm -f -- "$pidfile"
        info "not running"
        return 0
    fi
    if ! pid_is_stunnel "$pid"; then
        die "pid $pid is not a stunnel process; refusing to kill it (remove $pidfile if stale)"
    fi

    info "stopping (pid $pid)"
    kill "$pid" 2>/dev/null || true
    local deadline=$((SECONDS + 5))
    while pid_alive "$pid" && (( SECONDS < deadline )); do sleep 0.1; done
    if pid_alive "$pid"; then
        warn "did not stop in time; sending SIGKILL"
        kill -KILL "$pid" 2>/dev/null || true
        sleep 0.2
    fi
    rm -f -- "$pidfile"
    info "stopped"
}

cmd_status() {
    local pid
    pid="$(managed_pid)"
    if [[ -z "$pid" ]]; then
        if [[ -f "$pidfile" ]]; then
            info "not running (stale pid file: $(read_pid))"
        else
            info "not running"
        fi
        return 3
    fi

    info "running (pid $pid)"
    local accepts host port
    accepts="$(parse_accepts "$conf" 2>/dev/null || true)"
    while read -r host port; do
        [[ -n "$port" ]] || continue
        if port_in_use "$port"; then
            info "  listening on $host:$port"
        else
            warn "  not listening on $host:$port"
        fi
    done <<<"$accepts"
    info "  log: $logfile"
}

cmd_restart() {
    cmd_stop
    cmd_start
}

cmd_logs() {
    [[ -f "$logfile" ]] || die "no log file yet: $logfile"
    if [[ "${1:-}" == "-f" || "${1:-}" == "--follow" ]]; then
        tail -n "${CODEBENDER_RELAY_TAIL:-50}" -f -- "$logfile"
    else
        tail -n "${CODEBENDER_RELAY_TAIL:-50}" -- "$logfile"
    fi
}

cmd_config() {
    local bin
    bin="$(which_stunnel)"
    printf 'config:  %s\n' "$conf"
    printf 'state:   %s\n' "$state"
    printf 'pidfile: %s\n' "$pidfile"
    printf 'logfile: %s\n' "$logfile"
    printf 'binary:  %s\n' "${bin:-(not found)}"
}

cmd_selftest() {
    local port fails=0
    SELFTEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/relay-selftest.XXXXXX")"
    port=$(( (RANDOM % 2000) + 19000 ))
    export CODEBENDER_RELAY_CONF="$SELFTEST_TMP/relay.conf"
    export CODEBENDER_RELAY_STATE="$SELFTEST_TMP/state"
    cat >"$CODEBENDER_RELAY_CONF" <<EOF
foreground = yes
[selftest]
client = yes
accept = 127.0.0.1:$port
connect = 127.0.0.1:9
sni = localhost
EOF
    trap 'rm -rf -- "$SELFTEST_TMP"' EXIT
    local self="$0" saved

    step() { printf 'selftest: %-46s' "$1"; }
    ok()   { echo 'ok'; }
    bad()  { echo "FAIL ($1)"; fails=1; }

    step "start"
    if "$self" start >/dev/null 2>&1; then ok; else bad "start"; fi

    step "start again is a no-op (idempotent)"
    if "$self" start >/dev/null 2>&1; then ok; else bad "not idempotent"; fi

    step "status reports running"
    if "$self" status >/dev/null 2>&1; then ok; else bad "status"; fi

    step "refuses when port is held without a pid file"
    saved="$(cat -- "$CODEBENDER_RELAY_STATE/relay.pid" 2>/dev/null || true)"
    rm -f -- "$CODEBENDER_RELAY_STATE/relay.pid"
    if "$self" start >/dev/null 2>&1; then bad "started on a held port"; else ok; fi
    [[ -n "$saved" ]] && kill "$saved" 2>/dev/null || true
    sleep 0.3

    step "stop"
    if "$self" stop >/dev/null 2>&1; then ok; else bad "stop"; fi

    step "status reports stopped (exit 3)"
    if "$self" status >/dev/null 2>&1; then bad "still running"; else ok; fi

    (( fails == 0 )) || die "selftest failed"
    info "selftest passed"
}

main() {
    local cmd="${1:-help}"
    shift || true
    case "$cmd" in
        start)    cmd_start "$@" ;;
        stop)     cmd_stop "$@" ;;
        status)   cmd_status "$@" ;;
        restart)  cmd_restart "$@" ;;
        logs)     cmd_logs "$@" ;;
        config)   cmd_config "$@" ;;
        selftest) cmd_selftest "$@" ;;
        help|-h|--help) usage ;;
        *)        die "unknown command: $cmd (try '$0 help')" ;;
    esac
}

main "$@"
