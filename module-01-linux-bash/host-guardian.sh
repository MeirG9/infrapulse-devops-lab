#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFILE="$SCRIPT_DIR/guardian.conf"

if [[ -f "$CONFILE" && -s "$CONFILE" && -r "$CONFILE" ]]; then
# shellcheck source=module-01-linux-bash/guardian.conf
    . "$CONFILE"
else 
    echo "ERROR: Missing or unreadable config file: $CONFILE" >&2
    exit 1
fi

log_msg() {
    local level="$1"
    local message="$2"
    if [[ "$level" == "ERROR" ]]; then
        echo "$(date '+%Y-%m-%d %H:%M:%S')" "[$level]" "$message" | tee -a "$LOG_FILE" >&2
    else 
        echo "$(date '+%Y-%m-%d %H:%M:%S')" "[$level]" "$message" | tee -a "$LOG_FILE"
    fi
}

check_resources() {
    local df_output
    local free_output
    df_output="$(df / -P | awk 'NR==2 {print $5}' | tr -d '%' )"
    free_output="$(free -m | awk 'NR==2 {print$7}')"
    if [[ "$df_output" -gt "$MAX_DISK_USAGE_PERCENT" ]]; then
        log_msg "WARN" "Disk usage is high! - ${df_output}%"
    else
        log_msg "INFO" "Disk usage is - ${df_output}%"
    fi

    if [[  "$free_output" -lt "$MIN_AVAILABLE_MEM_MB"  ]]; then
        log_msg "WARN" "Memory available is low! - ${free_output}"
    else
        log_msg "INFO" "Memory available is - ${free_output}"
    fi
}

check_network() {
    if ss -tuln -H "sport = :${CHECK_PORT}" | grep -q .; then
        log_msg "INFO" "Port ${CHECK_PORT} is listening"
    else
        log_msg "WARN" "Port ${CHECK_PORT} is not listening"
    fi

    local http_code
    http_code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$CHECK_URL")" || true
    if [[ "$http_code" == "200" || "$http_code" == "302" ]]; then
        log_msg "INFO" "HTTP check passed for ${CHECK_URL} (status: ${http_code})"
    else
        log_msg "WARN" "HTTP check failed for ${CHECK_URL} (status: ${http_code})"
    fi
}

run_backup() {
    local archive_path
    local archive_name
    local archive_size

    if [[ ! -d "$SOURCE_DIR" || ! -r "$SOURCE_DIR" ]]; then
        log_msg "ERROR" "Missing or unreadable source directory: $SOURCE_DIR"
        exit 1
    fi

    if [[ -z "$(ls -A -- "$SOURCE_DIR" 2>/dev/null)" ]]; then
        log_msg "WARN" "Source directory is empty, skipping backup: $SOURCE_DIR"
        return 0
    fi

    if [[ ! -d "$BACKUP_DIR" || ! -w "$BACKUP_DIR" ]]; then
        log_msg "ERROR" "Missing or unwritable backup directory: $BACKUP_DIR"
        exit 1
    fi

    archive_path="${BACKUP_DIR}/backup_$(date '+%Y%m%d_%H%M%S').tar.gz"

    if tar -czf "$archive_path" -C "$SOURCE_DIR" .; then
        archive_name="$(basename -- "$archive_path")"
        archive_size="$(du -h -- "$archive_path" | awk '{print $1}')"
        log_msg "INFO" "Backup created: ${archive_name} (size: ${archive_size})"
    else
        log_msg "ERROR" "Backup failed for source: ${SOURCE_DIR}"
        exit 1
    fi
    local start_line=$((BACKUP_RETENTION_COUNT + 1))
    while IFS= read -r old_file; do
        rm -f -- "$old_file"
        log_msg "INFO" "Old backup deleted: $(basename -- "$old_file")"
    done < <(
        find "$BACKUP_DIR" -maxdepth 1 -type f -name 'backup_*.tar.gz' -printf '%T@ %p\n' 2>/dev/null \
        | sort -rn \
        | tail -n "+${start_line}" \
        | cut -d' ' -f2-
    )
}

log_msg "INFO" "Host Guardian started successfully"
check_resources
check_network
run_backup