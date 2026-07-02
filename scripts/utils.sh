#!/usr/bin/env bash
# Shared utilities for VPN Deploy Skill

log_info()  { echo -e "\033[0;34m[INFO]\033[0m  $1"; }
log_ok()    { echo -e "\033[0;32m[OK]\033[0m    $1"; }
log_warn()  { echo -e "\033[1;33m[WARN]\033[0m  $1"; }
log_error() { echo -e "\033[0;31m[ERROR]\033[0m $1"; }

# SSH with password masking
ssh_vps() {
    local cmd="$1"
    sshpass -p "${VPS_PASSWORD}" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 \
        root@"${VPS_IP}" -p "${VPS_SSH_PORT:-22}" "$cmd" 2>/dev/null
}

# SCP file to VPS
scp_to_vps() {
    local src="$1"
    local dst="$2"
    sshpass -p "${VPS_PASSWORD}" scp -o StrictHostKeyChecking=no -P "${VPS_SSH_PORT:-22}" \
        "$src" "root@${VPS_IP}:${dst}" 2>/dev/null
}

# Check if command exists
cmd_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Validate required env vars
require_env() {
    local var_name="$1"
    if [ -z "${!var_name:-}" ]; then
        log_error "$var_name 未设置"
        exit 1
    fi
}

# Read YAML-like config (simple key=value)
parse_env_file() {
    local file="$1"
    if [ -f "$file" ]; then
        while IFS='=' read -r key value; do
            key=$(echo "$key" | xargs)
            value=$(echo "$value" | xargs)
            [ -z "$key" ] && continue
            [ "${key#\#}" != "$key" ] && continue  # skip comments
            export "$key"="$value"
        done < "$file"
    fi
}
