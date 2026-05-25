#!/usr/bin/env bash

set -euo pipefail

APP_NAME="Xray UUID Rotator"
APP_VERSION="2.0.0"
SERVICE_NAME="uuid_rotator"

INSTALL_DIR="/opt/uuid_rotator"
CONFIG_DIR="/etc/uuid_rotator"
DATA_DIR="/var/lib/uuid_rotator"
CONFIG_FILE="${CONFIG_DIR}/config.json"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
LOG_FILE="/var/log/uuid_rotator.log"

GITHUB_REPO="${XRAY_UUID_ROTATOR_REPO:-schmi7zz/xray_uuid_rotator}"
GITHUB_REF="${XRAY_UUID_ROTATOR_REF:-main}"
RAW_BASE="${XRAY_UUID_ROTATOR_RAW_BASE:-https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_REF}}"
INSTALL_ONE_LINER="bash <(curl -fsSL ${RAW_BASE}/install.sh)"

TMP_DIR=""

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
WHITE='\033[1;37m'
GRAY='\033[0;90m'
BOLD='\033[1m'
NC='\033[0m'

cleanup() {
    if [[ -n "${TMP_DIR}" && -d "${TMP_DIR}" ]]; then
        rm -rf "${TMP_DIR}"
    fi
}

trap cleanup EXIT

print_banner() {
    clear 2>/dev/null || true
    echo ""
    echo -e "${CYAN}    ==================================================${NC}"
    echo -e "${CYAN}    ${WHITE}${BOLD}${APP_NAME} v${APP_VERSION}${NC}"
    echo -e "${CYAN}    ==================================================${NC}"
    echo -e "    GitHub: ${BLUE}https://github.com/${GITHUB_REPO}${NC}"
    echo -e "    Channel: ${BLUE}https://t.me/schmitzws${NC}"
    echo -e "    Contact: ${BLUE}https://t.me/schmi7zz${NC}"
    echo ""
}

print_info() {
    echo -e "    ${CYAN}*${NC} $1"
}

print_success() {
    echo -e "    ${GREEN}OK${NC} $1"
}

print_warning() {
    echo -e "    ${YELLOW}WARN${NC} $1"
}

print_error() {
    echo -e "    ${RED}ERROR${NC} $1"
}

require_root() {
    if [[ ${EUID} -ne 0 ]]; then
        print_error "Please run this installer as root."
        echo ""
        echo -e "    sudo bash install.sh"
        exit 1
    fi
}

require_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        print_error "Missing required command: $1"
        exit 1
    fi
}

fetch_file() {
    local url="$1"
    local destination="$2"

    if ! curl -fsSL "$url" -o "$destination"; then
        print_error "Failed to download: $url"
        print_warning "Make sure the GitHub repository exists, is public, and the branch '${GITHUB_REF}' is correct."
        exit 1
    fi
}

validate_panel_url() {
    local panel_url="$1"

    if [[ -z "${panel_url}" ]]; then
        print_error "Panel URL cannot be empty."
        return 1
    fi

    if [[ ! "${panel_url}" =~ ^https?:// ]]; then
        print_error "Panel URL must start with http:// or https://"
        return 1
    fi

    local http_code
    http_code="$(curl -sk -o /dev/null -w "%{http_code}" --connect-timeout 8 --max-time 15 "${panel_url%/}/login" 2>/dev/null || true)"

    if [[ "${http_code}" == "000" ]]; then
        print_error "Could not connect to ${panel_url%/}/login"
        return 1
    fi

    print_success "Panel URL is reachable (HTTP ${http_code})."
    return 0
}

validate_credentials() {
    local panel_url="$1"
    local username="$2"
    local password="$3"

    local response
    response="$(curl -sk --connect-timeout 8 --max-time 15 \
        -X POST "${panel_url%/}/login" \
        -d "username=${username}&password=${password}" 2>/dev/null || true)"

    if echo "${response}" | grep -q '"success":true'; then
        print_success "Panel credentials are valid."
        return 0
    fi

    print_error "Panel login failed. Please check the username and password."
    return 1
}

prompt_value() {
    local output_var="$1"
    local label="$2"
    local default_value="${3:-}"
    local is_secret="${4:-false}"
    local value=""

    while true; do
        if [[ -n "${default_value}" ]]; then
            echo -ne "    ${label} [${default_value}]: "
        else
            echo -ne "    ${label}: "
        fi

        if [[ "${is_secret}" == "true" ]]; then
            read -r -s value
            echo ""
        else
            read -r value
        fi

        value="${value:-${default_value}}"
        if [[ -n "${value}" ]]; then
            printf -v "${output_var}" '%s' "${value}"
            return 0
        fi

        print_warning "This value cannot be empty."
    done
}

download_release_files() {
    TMP_DIR="$(mktemp -d)"

    print_info "Downloading project files from GitHub..."
    fetch_file "${RAW_BASE}/uuid_rotator.py" "${TMP_DIR}/uuid_rotator.py"
    fetch_file "${RAW_BASE}/uuid_rotator.service" "${TMP_DIR}/uuid_rotator.service"
    fetch_file "${RAW_BASE}/requirements.txt" "${TMP_DIR}/requirements.txt"
    print_success "GitHub files downloaded successfully."
}

ensure_python_dependency() {
    if python3 -c "import requests" >/dev/null 2>&1; then
        print_success "Python dependency 'requests' is already installed."
        return 0
    fi

    print_info "Installing Python dependency 'requests'..."
    if python3 -m pip install -r "${TMP_DIR}/requirements.txt"; then
        print_success "Python dependencies installed successfully."
        return 0
    fi

    print_error "Could not install Python dependencies automatically."
    print_warning "Install them manually with: python3 -m pip install -r requirements.txt"
    exit 1
}

write_config() {
    local panel_url="$1"
    local username="$2"
    local password="$3"
    local check_interval="$4"
    local xray_service="$5"

    mkdir -p "${CONFIG_DIR}"

    cat > "${CONFIG_FILE}" <<EOF
{
  "panel_url": "${panel_url%/}",
  "username": "${username}",
  "password": "${password}",
  "check_interval": ${check_interval},
  "threshold": 1.0,
  "verify_ssl": false,
  "rotate_on_depletion_only": true,
  "restart_xray": true,
  "xray_service": "${xray_service}",
  "request_timeout": 20
}
EOF

    print_success "Configuration file written to ${CONFIG_FILE}"
}

install_service() {
    mkdir -p "${INSTALL_DIR}" "${DATA_DIR}"

    install -m 0755 "${TMP_DIR}/uuid_rotator.py" "${INSTALL_DIR}/uuid_rotator.py"
    install -m 0644 "${TMP_DIR}/uuid_rotator.service" "${SERVICE_FILE}"

    systemctl daemon-reload
    systemctl enable "${SERVICE_NAME}" >/dev/null 2>&1 || true
    systemctl restart "${SERVICE_NAME}"

    if systemctl is-active --quiet "${SERVICE_NAME}"; then
        print_success "Service '${SERVICE_NAME}' is running."
    else
        print_error "Service '${SERVICE_NAME}' did not start correctly."
        print_warning "Check logs with: journalctl -u ${SERVICE_NAME} -f"
        exit 1
    fi
}

show_install_summary() {
    echo ""
    echo -e "    ${WHITE}${BOLD}Installation complete.${NC}"
    echo ""
    echo -e "    Script:      ${INSTALL_DIR}/uuid_rotator.py"
    echo -e "    Config:      ${CONFIG_FILE}"
    echo -e "    History:     ${DATA_DIR}/history.json"
    echo -e "    State:       ${DATA_DIR}/state.json"
    echo -e "    Log:         ${LOG_FILE}"
    echo ""
    echo -e "    Service status:  systemctl status ${SERVICE_NAME}"
    echo -e "    Live logs:       journalctl -u ${SERVICE_NAME} -f"
    echo -e "    Restart service: systemctl restart ${SERVICE_NAME}"
    echo ""
    echo -e "    GitHub installer:"
    echo -e "    ${INSTALL_ONE_LINER}"
    echo ""
}

do_install() {
    require_command curl
    require_command python3
    require_command systemctl

    print_banner
    echo -e "    ${WHITE}${BOLD}Install / Update${NC}"
    echo ""

    local panel_url
    while true; do
        prompt_value panel_url "3x-ui panel URL" "https://panel.example.com:2053"
        echo ""
        if validate_panel_url "${panel_url}"; then
            break
        fi
        echo ""
    done

    echo ""
    local username
    prompt_value username "3x-ui username"

    echo ""
    local password
    while true; do
        prompt_value password "3x-ui password" "" "true"
        echo ""
        if validate_credentials "${panel_url}" "${username}" "${password}"; then
            break
        fi
        echo ""
    done

    echo ""
    local check_interval
    prompt_value check_interval "Check interval in seconds" "300"

    echo ""
    local xray_service
    prompt_value xray_service "Xray systemd service name" "xray"

    echo ""
    print_info "Summary"
    echo -e "    Panel URL:      ${panel_url%/}"
    echo -e "    Username:       ${username}"
    echo -e "    Check interval: ${check_interval}"
    echo -e "    Xray service:   ${xray_service}"
    echo ""
    echo -ne "    Continue with installation? [Y/n]: "
    read -r confirm
    if [[ "${confirm:-Y}" =~ ^[Nn]$ ]]; then
        print_warning "Installation cancelled."
        exit 0
    fi

    echo ""
    download_release_files
    ensure_python_dependency
    write_config "${panel_url}" "${username}" "${password}" "${check_interval}" "${xray_service}"
    install_service
    show_install_summary
}

do_uninstall() {
    print_banner
    echo -e "    ${WHITE}${BOLD}Uninstall${NC}"
    echo ""
    echo -e "    This will remove:"
    echo -e "    - ${SERVICE_FILE}"
    echo -e "    - ${INSTALL_DIR}"
    echo -e "    - ${CONFIG_DIR}"
    echo -e "    - ${DATA_DIR}"
    echo -e "    - ${LOG_FILE}"
    echo ""
    echo -ne "    Continue? [y/N]: "
    read -r confirm
    if [[ ! "${confirm:-N}" =~ ^[Yy]$ ]]; then
        print_warning "Uninstall cancelled."
        exit 0
    fi

    if systemctl is-active --quiet "${SERVICE_NAME}" 2>/dev/null; then
        systemctl stop "${SERVICE_NAME}" || true
    fi

    if systemctl is-enabled --quiet "${SERVICE_NAME}" 2>/dev/null; then
        systemctl disable "${SERVICE_NAME}" || true
    fi

    rm -f "${SERVICE_FILE}"
    systemctl daemon-reload
    rm -rf "${INSTALL_DIR}" "${CONFIG_DIR}" "${DATA_DIR}"
    rm -f "${LOG_FILE}"

    print_success "Xray UUID Rotator was removed."
}

main() {
    require_root

    if [[ "${1:-}" == "uninstall" || "${1:-}" == "remove" || "${1:-}" == "--uninstall" ]]; then
        do_uninstall
        exit 0
    fi

    print_banner
    echo -e "    ${WHITE}${BOLD}Choose an action${NC}"
    echo ""
    echo -e "    [1] Install / Update"
    echo -e "    [2] Uninstall"
    echo -e "    [3] Exit"
    echo ""
    echo -ne "    Selection [1/2/3]: "
    read -r choice

    case "${choice:-1}" in
        1) do_install ;;
        2) do_uninstall ;;
        *) exit 0 ;;
    esac
}

main "${1:-}"
