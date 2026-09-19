#!/bin/bash
# CAD File Upload Wrapper Script
# Provides easy execution with environment variable support

set -euo pipefail

# Default configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UPLOAD_SCRIPT="${SCRIPT_DIR}/upload_cad_files.py"
CONFIG_FILE="${SCRIPT_DIR}/cad_upload_config.yaml"
VENV_DIR="${SCRIPT_DIR}/.venv_cad_upload"

# Load .env file if exists
if [[ -f "${SCRIPT_DIR}/.env" ]]; then
    set -a
    source "${SCRIPT_DIR}/.env"
    set +a
fi

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() { echo -e "${GREEN}[INFO]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

usage() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS]

Upload CAD files to remote PostgreSQL database with integrity verification.

Options:
    -s, --source-dir DIR      Source directory containing CAD files (required)
    -c, --config FILE         Configuration YAML file (default: cad_upload_config.yaml)
    -u, --db-url URL          Database URL (postgresql://user:pass@host:5432/db)
    -h, --host HOST           Database host
    -p, --port PORT           Database port (default: 5432)
    -d, --database DB         Database name
    -U, --user USER           Database user
    -P, --password PASS       Database password (or use DB_PASSWORD env var)
    --ssl-mode MODE           SSL mode: disable|allow|prefer|require|verify-ca|verify-full
    -b, --batch-size N        Batch size (default: 50)
    -j, --parallel N          Parallel uploads (default: 4)
    --no-verify               Skip checksum verification
    --dry-run                 Scan files only, no database upload
    -v, --verbose             Verbose logging
    --setup                   Setup virtual environment and install dependencies
    --help                    Show this help

Environment Variables:
    DB_PASSWORD               Database password (recommended over -P)
    CAD_UPLOAD_CONFIG         Path to config file
    CAD_SOURCE_DIR            Default source directory

Examples:
    # Using config file
    $(basename "$0") -s /data/cad_projects -c config.yaml

    # Using database URL
    $(basename "$0") -s /data/cad_files -u "postgresql://user:pass@host:5432/cad_db"

    # Using individual parameters
    $(basename "$0") -s /data/cad_files -h db.example.com -d cad_archive -U uploader

    # Setup environment first
    $(basename "$0") --setup
EOF
}

setup_venv() {
    log_info "Setting up virtual environment..."
    
    if [[ ! -d "$VENV_DIR" ]]; then
        python3 -m venv "$VENV_DIR"
    fi
    
    source "$VENV_DIR/bin/activate"
    pip install --upgrade pip
    pip install -r "${SCRIPT_DIR}/requirements_cad_upload.txt"
    
    log_info "Virtual environment ready at $VENV_DIR"
    log_info "Activate with: source $VENV_DIR/bin/activate"
}

run_upload() {
    local args=()
    
    # Build arguments
    [[ -n "${SOURCE_DIR:-}" ]] && args+=(--source-dir "$SOURCE_DIR")
    [[ -n "${CONFIG_FILE_OVERRIDE:-}" ]] && args+=(--config "$CONFIG_FILE_OVERRIDE")
    [[ -n "${DATABASE_URL:-}" ]] && args+=(--db-url "$DATABASE_URL")
    [[ -n "${DB_URL:-}" ]] && args+=(--db-url "$DB_URL")
    [[ -n "${DB_HOST:-}" ]] && args+=(--host "$DB_HOST")
    [[ -n "${DB_PORT:-}" ]] && args+=(--port "$DB_PORT")
    [[ -n "${DB_NAME:-}" ]] && args+=(--database "$DB_NAME")
    [[ -n "${DB_USER:-}" ]] && args+=(--user "$DB_USER")
    [[ -n "${DB_PASS:-}" ]] && args+=(--password "$DB_PASS")
    [[ -n "${SSL_MODE:-}" ]] && args+=(--ssl-mode "$SSL_MODE")
    [[ -n "${BATCH_SIZE:-}" ]] && args+=(--batch-size "$BATCH_SIZE")
    [[ -n "${PARALLEL:-}" ]] && args+=(--parallel "$PARALLEL")
    [[ "${NO_VERIFY:-false}" == "true" ]] && args+=(--no-verify)
    [[ "${DRY_RUN:-false}" == "true" ]] && args+=(--dry-run)
    [[ "${VERBOSE:-false}" == "true" ]] && args+=(--log-level DEBUG)
    
    # Activate venv if exists
    if [[ -d "$VENV_DIR" ]]; then
        source "$VENV_DIR/bin/activate"
    fi
    
    # Check script exists
    if [[ ! -f "$UPLOAD_SCRIPT" ]]; then
        log_error "Upload script not found: $UPLOAD_SCRIPT"
        exit 1
    fi
    
    log_info "Starting CAD file upload..."
    python "$UPLOAD_SCRIPT" "${args[@]}"
}

# Parse arguments
SETUP=false
SOURCE_DIR=""
CONFIG_FILE_OVERRIDE=""
DB_URL=""
DB_HOST=""
DB_PORT=""
DB_NAME=""
DB_USER=""
DB_PASS="${DB_PASSWORD:-}"
SSL_MODE=""
BATCH_SIZE=""
PARALLEL=""
DRY_RUN=false
VERBOSE=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -s|--source-dir) SOURCE_DIR="$2"; shift 2 ;;
        -c|--config) CONFIG_FILE_OVERRIDE="$2"; shift 2 ;;
        -u|--db-url) DB_URL="$2"; shift 2 ;;
        -h|--host) DB_HOST="$2"; shift 2 ;;
        -p|--port) DB_PORT="$2"; shift 2 ;;
        -d|--database) DB_NAME="$2"; shift 2 ;;
        -U|--user) DB_USER="$2"; shift 2 ;;
        -P|--password) DB_PASS="$2"; shift 2 ;;
        --ssl-mode) SSL_MODE="$2"; shift 2 ;;
        -b|--batch-size) BATCH_SIZE="$2"; shift 2 ;;
        -j|--parallel) PARALLEL="$2"; shift 2 ;;
        --no-verify) NO_VERIFY=true; shift ;;
        --dry-run) DRY_RUN=true; shift ;;
        -v|--verbose) VERBOSE=true; shift ;;
        --setup) SETUP=true; shift ;;
        --help) usage; exit 0 ;;
        *) log_error "Unknown option: $1"; usage; exit 1 ;;
    esac
done

# Handle setup
if [[ "$SETUP" == "true" ]]; then
    setup_venv
    exit 0
fi

# Validate required arguments
if [[ -z "$SOURCE_DIR" ]]; then
    log_error "Source directory is required (-s/--source-dir)"
    usage
    exit 1
fi

if [[ ! -d "$SOURCE_DIR" ]]; then
    log_error "Source directory does not exist: $SOURCE_DIR"
    exit 1
fi

# Use config file if exists and not overridden, AND no db-url provided
if [[ -z "$CONFIG_FILE_OVERRIDE" && -f "$CONFIG_FILE" && -z "${DATABASE_URL:-}" && -z "${DB_URL:-}" ]]; then
    CONFIG_FILE_OVERRIDE="$CONFIG_FILE"
fi

run_upload