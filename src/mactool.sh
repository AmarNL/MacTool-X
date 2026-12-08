#!/usr/bin/env bash
set -euo pipefail

VERSION="0.1.0"
DRY_RUN=0

usage() {
  cat <<'EOF'
MacTool-X v0.1.0 — macOS system, Homebrew, LaunchAgent & network toolbox

Usage:
  mactool.sh <subcommand> [options]

Subcommands:
  status         Show OS, hardware, uptime, and disk summary
  brew-audit     Inspect Homebrew installation, formulae, casks, and outdated packages
  launch-agents  List LaunchAgents and LaunchDaemons (.plist) and their labels
  net-info       Show network interfaces, IP addresses, and DNS configuration
  dns-flush      Flush macOS DNS cache (dscacheutil + mDNSResponder)
  help           Show this help message

Options:
  --dry-run      Print commands without executing system-modifying actions
  -v, --version  Print version and exit
  -h, --help     Show this help message
EOF
}

log_info() {
  printf '[INFO] %s\n' "$*"
}

log_warn() {
  printf '[WARN] %s\n' "$*" >&2
}

cmd_exists() {
  command -v "$1" >/dev/null 2>&1
}

cmd_status() {
  printf '=== MacTool-X System Status ===\n'
  printf 'Host:    %s\n' "$(hostname 2>/dev/null || echo 'unknown')"
  printf 'Kernel:  %s %s\n' "$(uname -s 2>/dev/null || echo 'unknown')" "$(uname -m 2>/dev/null || echo '')"
  if cmd_exists sw_vers; then
    printf 'macOS:   %s (%s)\n' "$(sw_vers -productVersion 2>/dev/null || true)" "$(sw_vers -buildVersion 2>/dev/null || true)"
  else
    printf 'OS:      Non-macOS environment (limited macOS-specific metrics)\n'
  fi
  if cmd_exists uptime; then
    printf 'Uptime:  %s\n' "$(uptime 2>/dev/null | sed 's/^[[:space:]]*//')"
  fi
  if cmd_exists df; then
    printf '\nDisk (/):\n'
    df -h / 2>/dev/null || true
  fi
}

cmd_brew_audit() {
  printf '=== Homebrew Audit ===\n'
  if ! cmd_exists brew; then
    log_warn "Homebrew ('brew') not found in PATH."
    return 0
  fi

  printf 'Brew: %s\n' "$(brew --version 2>/dev/null | head -n 1 || true)"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would run: brew outdated"
    log_info "[dry-run] Would run: brew list --formula"
    log_info "[dry-run] Would run: brew list --cask"
    return 0
  fi

  printf '\n-- Outdated Packages --\n'
  brew outdated 2>/dev/null || true
  printf '\n-- Installed Formulae --\n'
  brew list --formula 2>/dev/null || true
  printf '\n-- Installed Casks --\n'
  brew list --cask 2>/dev/null || true
}

extract_plist_label() {
  local plist_file="$1"
  if cmd_exists plutil; then
    plutil -extract Label raw -o - "$plist_file" 2>/dev/null && return 0
  fi
  # Fallback XML plist parser using awk/grep
  awk '
    /<key>Label<\/key>/ { found=1; next }
    found && /<string>/ {
      gsub(/.*<string>|<\/string>.*/, "", $0)
      print $0
      exit
    }
  ' "$plist_file" 2>/dev/null || true
}

cmd_launch_agents() {
  printf '=== LaunchAgents & LaunchDaemons ===\n'
  local dirs=()
  if [[ -n "${MACTOOL_LAUNCH_DIRS:-}" ]]; then
    IFS=':' read -r -a dirs <<< "$MACTOOL_LAUNCH_DIRS"
  else
    dirs=(
      "$HOME/Library/LaunchAgents"
      "/Library/LaunchAgents"
      "/Library/LaunchDaemons"
    )
  fi

  local total=0
  local dir
  for dir in "${dirs[@]}"; do
    printf '\n[%s]\n' "$dir"
    if [[ ! -d "$dir" ]]; then
      printf '  (directory not present)\n'
      continue
    fi
    local found_in_dir=0
    local f
    for f in "$dir"/*.plist; do
      [[ -e "$f" ]] || continue
      found_in_dir=1
      total=$((total + 1))
      local label
      label="$(extract_plist_label "$f")"
      if [[ -n "$label" ]]; then
        printf '  - %s (Label: %s)\n' "$(basename "$f")" "$label"
      else
        printf '  - %s\n' "$(basename "$f")"
      fi
    done
    if [[ "$found_in_dir" -eq 0 ]]; then
      printf '  (no .plist files)\n'
    fi
  done
  printf '\nTotal plist entries found: %d\n' "$total"
}

cmd_net_info() {
  printf '=== Network & DNS Info ===\n'
  if cmd_exists scutil; then
    printf '\n-- DNS Configuration (scutil --dns) --\n'
    scutil --dns 2>/dev/null | head -n 40 || true
  elif [[ -f /etc/resolv.conf ]]; then
    printf '\n-- /etc/resolv.conf --\n'
    cat /etc/resolv.conf 2>/dev/null || true
  else
    log_warn "scutil not found; showing basic host info."
  fi

  if cmd_exists ifconfig; then
    printf '\n-- Interfaces (ifconfig) --\n'
    ifconfig 2>/dev/null | grep -E '^[a-zA-Z0-9]+:|inet ' | head -n 30 || true
  elif cmd_exists ip; then
    printf '\n-- Interfaces (ip addr) --\n'
    ip -brief addr 2>/dev/null || true
  else
    printf 'Hostname: %s\n' "$(hostname 2>/dev/null || echo 'unknown')"
  fi
}

cmd_dns_flush() {
  printf '=== DNS Cache Flush ===\n'
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log_info "[dry-run] Would run: dscacheutil -flushcache"
    log_info "[dry-run] Would run: killall -HUP mDNSResponder"
    return 0
  fi

  if ! cmd_exists dscacheutil; then
    log_warn "dscacheutil not found (macOS required to flush mDNSResponder cache)."
    return 1
  fi

  local prefix=()
  if [[ "${EUID:-$(id -u)}" -ne 0 ]] && cmd_exists sudo; then
    prefix=(sudo)
  fi

  "${prefix[@]}" dscacheutil -flushcache
  if cmd_exists killall; then
    "${prefix[@]}" killall -HUP mDNSResponder || true
  fi
  log_info "DNS cache flushed."
}

main() {
  local args=()
  local arg
  for arg in "$@"; do
    case "$arg" in
      --dry-run)
        DRY_RUN=1
        ;;
      -v|--version)
        printf 'MacTool-X v%s\n' "$VERSION"
        return 0
        ;;
      -h|--help)
        usage
        return 0
        ;;
      *)
        args+=("$arg")
        ;;
    esac
  done

  local subcmd="${args[0]:-help}"
  case "$subcmd" in
    status)
      cmd_status
      ;;
    brew-audit)
      cmd_brew_audit
      ;;
    launch-agents)
      cmd_launch_agents
      ;;
    net-info)
      cmd_net_info
      ;;
    dns-flush)
      cmd_dns_flush
      ;;
    help)
      usage
      ;;
    *)
      printf 'Error: unknown subcommand "%s"\n\n' "$subcmd" >&2
      usage >&2
      return 1
      ;;
  esac
}

main "$@"
