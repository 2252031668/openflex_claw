#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
OPENFLEX_ROOT="${OPENFLEX_ROOT:-${REPO_ROOT}/openflex_all}"
WORKSPACE_DIR="${OPENFLEX_WORKSPACE:-${OPENFLEX_ROOT}/openflex_ws}"
DRIVER_DIR="${OPENFLEX_ROOT}/openflex_drivers"
ROS_SETUP="/opt/ros/humble/setup.bash"
BUILD_TYPE="${BUILD_TYPE:-Release}"
PARALLEL_WORKERS="${PARALLEL_WORKERS:-1}"
PYPI_INDEX_URL="${OPENFLEX_PIP_INDEX_URL:-https://pypi.tuna.tsinghua.edu.cn/simple}"
KCAN_SDK_VERSION="${KCAN_SDK_VERSION:-1.2.2}"
KCAN_DKMS_VERSION="${KCAN_DKMS_VERSION:-8.20.0}"
KCAN_SDK_URL="${KCAN_SDK_URL:-https://gitee.com/ChengDu-KunHong/KH-UCANFD_Linux_SDK/releases/download/v${KCAN_SDK_VERSION}/KH-UCANFD_Linux_SDK.zip}"
KCAN_SDK_ZIP="${KCAN_SDK_ZIP:-${HOME}/KH-UCANFD_Linux_SDK.zip}"
KCAN_SDK_DIR="${KCAN_SDK_DIR:-${HOME}/KH-UCANFD_LinuxSDK-v${KCAN_SDK_VERSION}}"
KCAN_DKMS_NAME="${KCAN_DKMS_NAME:-kcan}"
KCAN_DKMS_SRC="${KCAN_DKMS_SRC:-/usr/src/${KCAN_DKMS_NAME}-${KCAN_DKMS_VERSION}}"
DRY_RUN=0
SKIP_DESKTOP=0
MODE=""

usage() {
  cat <<EOF
Usage:
  ./scripts/install_and_build_openflex.sh [options]

Options:
  --openflex       Install dependencies and build the workspace.
  --install-deps   Install system, driver, and Python dependencies only.
  --build          Build the workspace only.
  --desktop        Create the OpenFlex desktop launcher only.
  --vr             Install OpenFlex VR Android software only.
  --camera         Configure OpenFlex camera serial numbers only.
  --lidar          Configure OpenFlex MID360 network settings only.
  --kcan           Install KCAN Linux driver only.
  --dry-run        Print steps without executing them.
  --skip-desktop   Do not create the OpenFlex desktop launcher.
  --jobs N         Pass --parallel-workers N to colcon. Default: ${PARALLEL_WORKERS}.
  -h, --help       Show this help.

This script does not sync source code. Prepare ${OPENFLEX_ROOT} first with:
  ./scripts/sync_openflex_sources.sh
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --openflex)
      MODE="openflex"
      shift
      ;;
    --install-deps)
      MODE="install-deps"
      shift
      ;;
    --build)
      MODE="build"
      shift
      ;;
    --desktop)
      MODE="desktop"
      shift
      ;;
    --vr)
      MODE="vr"
      shift
      ;;
    --camera)
      MODE="camera"
      shift
      ;;
    --lidar)
      MODE="lidar"
      shift
      ;;
    --kcan)
      MODE="kcan"
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --skip-desktop)
      SKIP_DESKTOP=1
      shift
      ;;
    --jobs)
      [[ $# -ge 2 ]] || { echo "ERROR: --jobs requires a value" >&2; exit 2; }
      PARALLEL_WORKERS="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

run() {
  echo "+ $*"
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    "$@"
  fi
}

require_not_root() {
  if [[ "${EUID}" -eq 0 ]]; then
    echo "ERROR: do not run this script with sudo." >&2
    exit 1
  fi
}

request_sudo_for_install() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ sudo -v"
    return
  fi
  sudo -v
}

source_if_exists() {
  local setup_file="$1"
  if [[ -f "${setup_file}" ]]; then
    set +u
    # shellcheck source=/dev/null
    source "${setup_file}"
    set -u
  fi
}

source_required() {
  local setup_file="$1"
  require_file "${setup_file}"
  set +u
  # shellcheck source=/dev/null
  source "${setup_file}"
  set -u
}

require_file() {
  local path="$1"
  if [[ ! -f "${path}" ]]; then
    echo "ERROR: missing required file: ${path}" >&2
    exit 1
  fi
}

require_dir() {
  local path="$1"
  if [[ ! -d "${path}" ]]; then
    echo "ERROR: missing required directory: ${path}" >&2
    exit 1
  fi
}

trim_whitespace() {
  local value="$1"
  value="$(printf '%s' "${value}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  printf '%s' "${value}"
}

first_existing_file() {
  local candidate
  for candidate in "$@"; do
    if [[ -f "${candidate}" ]]; then
      printf '%s\n' "${candidate}"
      return 0
    fi
  done
  return 1
}

ensure_workspace() {
  require_dir "${WORKSPACE_DIR}/src"
  require_dir "${DRIVER_DIR}"
}

ensure_user_camera_config() {
  local user_config_dir="${HOME}/.openflex"
  local user_camera_config="${user_config_dir}/cameras_config.yaml"

  if [[ -f "${user_camera_config}" ]]; then
    return
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ mkdir -p ${user_config_dir}"
    echo "+ write ${user_camera_config}"
    return
  fi

  mkdir -p "${user_config_dir}"
  cat > "${user_camera_config}" <<'EOF'
cameras:
  right_wrist:
    serial_no: ""
  left_wrist:
    serial_no: ""
  head:
    serial_no: ""
  base:
    serial_no: ""
EOF
}

update_camera_serial() {
  local user_camera_config="$1"
  local camera_key="$2"
  local label="$3"
  local serial="$4"

  if [[ -z "${serial}" ]]; then
    return 1
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ update ${label} camera serial in ${user_camera_config}: ${serial}"
  else
    sed -i "/${camera_key}:/,/serial_no:/ s/serial_no: \".*\"/serial_no: \"${serial}\"/" "${user_camera_config}"
  fi
  echo "✓ 更新${label}相机: ${serial}"
  return 0
}

configure_cameras() {
  require_not_root
  local user_config_dir="${HOME}/.openflex"
  local user_camera_config="${user_config_dir}/cameras_config.yaml"
  local right_wrist_sn=""
  local left_wrist_sn=""
  local head_sn=""
  local base_sn=""
  local new_right_wrist=""
  local new_left_wrist=""
  local new_head=""
  local new_base=""
  local updated=0

  if [[ ! -f "${user_camera_config}" ]]; then
    ensure_user_camera_config
  fi
  if [[ ! -f "${user_camera_config}" ]]; then
    [[ "${DRY_RUN}" -eq 1 ]] && return 0
    echo "ERROR: failed to create camera config: ${user_camera_config}" >&2
    exit 1
  fi

  if command -v yq >/dev/null 2>&1; then
    right_wrist_sn=$(yq e '.cameras.right_wrist.serial_no' "${user_camera_config}" 2>/dev/null | tr -d '"')
    left_wrist_sn=$(yq e '.cameras.left_wrist.serial_no' "${user_camera_config}" 2>/dev/null | tr -d '"')
    head_sn=$(yq e '.cameras.head.serial_no' "${user_camera_config}" 2>/dev/null | tr -d '"')
    base_sn=$(yq e '.cameras.base.serial_no' "${user_camera_config}" 2>/dev/null | tr -d '"')
  else
    right_wrist_sn=$(grep -A2 "right_wrist:" "${user_camera_config}" | grep "serial_no:" | sed 's/.*"\(.*\)".*/\1/' || true)
    left_wrist_sn=$(grep -A2 "left_wrist:" "${user_camera_config}" | grep "serial_no:" | sed 's/.*"\(.*\)".*/\1/' || true)
    head_sn=$(grep -A2 "head:" "${user_camera_config}" | grep "serial_no:" | sed 's/.*"\(.*\)".*/\1/' || true)
    base_sn=$(grep -A2 "base:" "${user_camera_config}" | grep "serial_no:" | sed 's/.*"\(.*\)".*/\1/' || true)
  fi

  read -r -p "右腕相机 ID [当前: ${right_wrist_sn}]: " new_right_wrist
  read -r -p "左腕相机 ID [当前: ${left_wrist_sn}]: " new_left_wrist
  read -r -p "头部相机 ID [当前: ${head_sn}]: " new_head
  read -r -p "底盘相机 ID [当前: ${base_sn}]: " new_base

  new_right_wrist="$(trim_whitespace "${new_right_wrist}")"
  new_left_wrist="$(trim_whitespace "${new_left_wrist}")"
  new_head="$(trim_whitespace "${new_head}")"
  new_base="$(trim_whitespace "${new_base}")"

  update_camera_serial "${user_camera_config}" "right_wrist" "右腕" "${new_right_wrist}" && updated=1 || true
  update_camera_serial "${user_camera_config}" "left_wrist" "左腕" "${new_left_wrist}" && updated=1 || true
  update_camera_serial "${user_camera_config}" "head" "头部" "${new_head}" && updated=1 || true
  update_camera_serial "${user_camera_config}" "base" "底盘" "${new_base}" && updated=1 || true

  [[ "${updated}" -eq 1 ]] || echo "未做任何修改"
}

ensure_user_lidar_config() {
  local user_config_dir="${HOME}/.openflex"
  local user_lidar_config="${user_config_dir}/lidar_config.yaml"
  local mid360_json="${WORKSPACE_DIR}/src/openflex_chassis/hardware_sensor_layer/livox_ros_driver2/config/MID360_config.json"

  if [[ -f "${user_lidar_config}" ]]; then
    return
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ mkdir -p ${user_config_dir}"
    echo "+ write ${user_lidar_config}"
    return
  fi

  mkdir -p "${user_config_dir}"
  require_file "${mid360_json}"
  python3 - "${mid360_json}" "${user_lidar_config}" <<'PYTHON_EOF'
import json
import sys
from pathlib import Path

mid360_json = Path(sys.argv[1])
user_lidar_config = Path(sys.argv[2])

with mid360_json.open("r", encoding="utf-8") as f:
    config = json.load(f)

mid360_section = config.get("Mid360s") or config.get("MID360") or {}
host_info = mid360_section.get("host_net_info", {})
host_ip = (
    host_info.get("point_data_ip")
    or host_info.get("cmd_data_ip")
    or host_info.get("imu_data_ip")
    or "192.168.1.50"
)
lidar_configs = config.get("lidar_configs", [])
lidar_ip = "192.168.1.173"
if lidar_configs and isinstance(lidar_configs[0], dict):
    lidar_ip = lidar_configs[0].get("ip") or lidar_ip

user_lidar_config.write_text(
    "lidar_config_name: openflex_default_lidar\n"
    "version: 1\n\n"
    "host_network:\n"
    f"  ip: \"{host_ip}\"\n\n"
    "lidars:\n"
    "  mid360:\n"
    f"    device_ip: \"{lidar_ip}\"\n",
    encoding="utf-8",
)
PYTHON_EOF
}

configure_lidar() {
  require_not_root
  local user_config_dir="${HOME}/.openflex"
  local user_lidar_config="${user_config_dir}/lidar_config.yaml"
  local mid360_json="${WORKSPACE_DIR}/src/openflex_chassis/hardware_sensor_layer/livox_ros_driver2/config/MID360_config.json"
  local host_ip=""
  local lidar_ip=""
  local host_last=""
  local lidar_last=""
  local lidar_sn_suffix=""
  local new_host_last=""
  local new_lidar_last=""
  local updated=0

  [[ -f "${user_lidar_config}" ]] || ensure_user_lidar_config
  if [[ ! -f "${user_lidar_config}" ]]; then
    [[ "${DRY_RUN}" -eq 1 ]] && return 0
    echo "ERROR: failed to create lidar config: ${user_lidar_config}" >&2
    exit 1
  fi

  echo "请先把连接雷达的网口配置到 192.168.1.XX，再继续。"
  read -r -p "完成后按 Enter 继续..."

  if command -v yq >/dev/null 2>&1; then
    host_ip=$(yq e '.host_network.ip' "${user_lidar_config}" 2>/dev/null | tr -d '"')
    lidar_ip=$(yq e '.lidars.mid360.device_ip' "${user_lidar_config}" 2>/dev/null | tr -d '"')
  else
    host_ip=$(grep -A1 "host_network:" "${user_lidar_config}" | grep "ip:" | sed 's/.*"\(.*\)".*/\1/' || echo "192.168.1.50")
    lidar_ip=$(grep -A3 "mid360:" "${user_lidar_config}" | grep "device_ip:" | sed 's/.*"\(.*\)".*/\1/' || echo "192.168.1.173")
  fi

  host_last=$(echo "${host_ip}" | awk -F. '{print $4}')
  lidar_last=$(echo "${lidar_ip}" | awk -F. '{print $4}')
  lidar_sn_suffix="${lidar_last}"
  if [[ "${lidar_last}" =~ ^1([0-9]{2})$ ]]; then
    lidar_sn_suffix="${BASH_REMATCH[1]}"
  fi

  read -r -p "主机网口 IP 最后两位 [${host_last}]: " new_host_last
  read -r -p "雷达 SN 最后两位 [${lidar_sn_suffix}]: " new_lidar_last

  if [[ -n "${new_host_last}" && "${new_host_last}" =~ ^[0-9]+$ ]]; then
    host_ip="192.168.1.${new_host_last}"
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      echo "+ update host IP in ${user_lidar_config}: ${host_ip}"
    else
      sed -i "/host_network:/,/ip:/ s|ip: \".*\"|ip: \"${host_ip}\"|" "${user_lidar_config}"
    fi
    updated=1
  fi

  if [[ -n "${new_lidar_last}" && "${new_lidar_last}" =~ ^[0-9]{1,2}$ ]]; then
    local new_lidar_suffix
    printf -v new_lidar_suffix "%02d" "${new_lidar_last}"
    lidar_ip="192.168.1.1${new_lidar_suffix}"
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      echo "+ update lidar IP in ${user_lidar_config}: ${lidar_ip}"
    else
      sed -i "/mid360:/,/device_ip:/ s|device_ip: \".*\"|device_ip: \"${lidar_ip}\"|" "${user_lidar_config}"
    fi
    updated=1
  fi

  if [[ "${updated}" -eq 1 && -f "${mid360_json}" && "${DRY_RUN}" -eq 0 ]]; then
    python3 <<PYTHON_EOF
import json

json_file = "${mid360_json}"
host_ip = "${host_ip}"
lidar_ip = "${lidar_ip}"

with open(json_file, "r", encoding="utf-8") as f:
    config = json.load(f)

mid360_section = config.get("Mid360s") or config.get("MID360")
if isinstance(mid360_section, dict) and "host_net_info" in mid360_section:
    mid360_section["host_net_info"]["cmd_data_ip"] = host_ip
    mid360_section["host_net_info"]["point_data_ip"] = host_ip
    mid360_section["host_net_info"]["imu_data_ip"] = host_ip
    mid360_section["host_net_info"]["push_msg_ip"] = host_ip

if "lidar_configs" in config and config["lidar_configs"]:
    config["lidar_configs"][0]["ip"] = lidar_ip

with open(json_file, "w", encoding="utf-8") as f:
    json.dump(config, f, indent=2)
PYTHON_EOF
  fi
}

install_driver_debs() {
  local deb_files=()
  mapfile -t deb_files < <(find "${DRIVER_DIR}" -maxdepth 1 -type f -name "*.deb" | sort)
  [[ "${#deb_files[@]}" -gt 0 ]] || { echo "ERROR: no driver deb packages found in: ${DRIVER_DIR}" >&2; exit 1; }
  request_sudo_for_install
  run sudo apt install --allow-downgrades --reinstall -y "${deb_files[@]}"
  run sudo ldconfig
}

install_camera_dependencies() {
  request_sudo_for_install

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ sudo apt update"
    echo "+ sudo apt install -y curl gnupg apt-transport-https lsb-release v4l-utils"
    echo "+ sudo mkdir -p /etc/apt/keyrings"
    echo "+ curl -sSf https://librealsense.realsenseai.com/Debian/librealsenseai.asc | gpg --dearmor | sudo tee /etc/apt/keyrings/librealsenseai.gpg > /dev/null"
    echo "+ write /etc/apt/sources.list.d/librealsense.list"
    echo "+ sudo apt update"
    echo "+ sudo apt install -y librealsense2-dkms librealsense2-utils librealsense2-dev librealsense2-udev-rules ros-humble-realsense2-camera ros-humble-realsense2-description ros-humble-usb-cam"
    return
  fi

  run sudo apt update
  run sudo apt install -y curl gnupg apt-transport-https lsb-release v4l-utils
  run sudo mkdir -p /etc/apt/keyrings

  curl -sSf https://librealsense.realsenseai.com/Debian/librealsenseai.asc | gpg --dearmor | sudo tee /etc/apt/keyrings/librealsenseai.gpg > /dev/null
  echo "deb [signed-by=/etc/apt/keyrings/librealsenseai.gpg] https://librealsense.realsenseai.com/Debian/apt-repo $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/librealsense.list > /dev/null

  run sudo apt update
  run sudo apt install -y \
    librealsense2-dkms \
    librealsense2-utils \
    librealsense2-dev \
    librealsense2-udev-rules \
    ros-humble-realsense2-camera \
    ros-humble-realsense2-description \
    ros-humble-usb-cam
}

install_system_build_dependencies() {
  local apt_packages=(
    ros-humble-moveit
    ros-humble-gripper-controllers
    ros-humble-position-controllers
    ros-humble-joint-state-broadcaster
    ros-humble-joint-trajectory-controller
    ros-humble-xacro
    ros-humble-hardware-interface
    ros-humble-controller-manager
    ros-humble-moveit-plugins
    ros-humble-moveit-ros-perception
    ros-humble-pinocchio
    ros-humble-nav2-core
    ros-humble-nav2-planner
    ros-humble-nav2-controller
    ros-humble-nav2-bt-navigator
    ros-humble-nav2-lifecycle-manager
    ros-humble-nav2-map-server
    ros-humble-nav2-rviz-plugins
    ros-humble-pcl-ros
    libxcb-cursor0
    libxcb-xinerama0
    libxcb-icccm4
    libxcb-keysyms1
    libxcb-render-util0
    can-utils
    git
    python3-vcstool
    python3-pip
  )
  local python_packages=(
    python-can
    pyside6
    openarmx_arm_driver
    casadi
    numpy==1.26.4
  )

  request_sudo_for_install
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ sudo apt update -y"
    echo "+ sudo apt-get install -y ${apt_packages[*]}"
    echo "+ python3 -m pip install -i ${PYPI_INDEX_URL} ${python_packages[*]}"
    return
  fi

  run sudo apt update -y
  run sudo apt-get install -y "${apt_packages[@]}"
  python3 -m pip install -i "${PYPI_INDEX_URL}" "${python_packages[@]}"
}

install_python_drivers() {
  local whl_files=()
  local python_deps=(
    "numpy==1.26.4"
    "PyYAML==6.0.3"
    "python-can==4.6.1"
  )
  mapfile -t whl_files < <(find "${DRIVER_DIR}" -maxdepth 1 -type f -name "*.whl" | sort)

  [[ "${#whl_files[@]}" -gt 0 ]] || return 0

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ pip3 install --user -i ${PYPI_INDEX_URL} --prefer-binary --only-binary=:all: --no-deps ${python_deps[*]}"
    echo "+ pip3 install --user --force-reinstall --no-deps ${whl_files[*]}"
    return
  fi

  pip3 install --user -i "${PYPI_INDEX_URL}" --prefer-binary --only-binary=:all: --no-deps "${python_deps[@]}"
  pip3 install --user --force-reinstall --no-deps "${whl_files[@]}"
}

install_vr_software() {
  local apk_dir="${OPENFLEX_ROOT}/openflex_vr_apk/apk"
  local pico_apk="${apk_dir}/pico/OpenFlex.apk"
  local quest_apk="${apk_dir}/quest/openarmx-vr-quest.apk"
  local apk_path=""
  local answer
  local device_choice

  require_not_root
  echo "请选择要安装的 VR 软件:"
  echo "  1. Pico"
  echo "  2. Quest"
  read -r -p "请输入选项 [1/2]: " device_choice
  case "${device_choice}" in
    1|pico|Pico|PICO) apk_path="${pico_apk}" ;;
    2|quest|Quest|QUEST) apk_path="${quest_apk}" ;;
    *)
      echo "ERROR: invalid VR device option: ${device_choice}" >&2
      exit 2
      ;;
  esac
  require_file "${apk_path}"

  read -r -p "是否已经通过 USB 连接 VR 设备？[yes/no]: " answer
  case "${answer,,}" in
    yes|y) ;;
    *)
      echo "已取消 VR 软件安装。"
      exit 0
      ;;
  esac

  if ! command -v adb >/dev/null 2>&1; then
    request_sudo_for_install
    run sudo apt install -y adb
  fi
  run adb install "${apk_path}"
}

detect_kernel_gcc_binary() {
  local gcc_version=""
  local config_file="/boot/config-$(uname -r)"

  if [[ -f "${config_file}" ]]; then
    gcc_version="$(grep -E '^CONFIG_GCC_VERSION=' "${config_file}" | head -n1 | cut -d= -f2 || true)"
  fi

  case "${gcc_version}" in
    120300|12*) echo "gcc-12" ;;
    110*|11*) echo "gcc-11" ;;
    100*|10*) echo "gcc-10" ;;
    *) echo "gcc" ;;
  esac
}

install_kcan_dependencies() {
  local kernel_release
  local gcc_bin
  local apt_packages

  kernel_release="$(uname -r)"
  gcc_bin="$(detect_kernel_gcc_binary)"
  apt_packages=(build-essential g++ dkms wget unzip libpopt-dev "linux-headers-${kernel_release}")

  if [[ "${gcc_bin}" != "gcc" ]]; then
    apt_packages+=("${gcc_bin}")
  fi

  request_sudo_for_install
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ sudo apt update"
    echo "+ sudo apt install -y ${apt_packages[*]}"
    return
  fi

  run sudo apt update
  run sudo apt install -y "${apt_packages[@]}"
}

maybe_uninstall_pcan_driver() {
  local answer
  local pcan_dir=""

  read -r -p "是否需要卸载 PCAN 驱动？[yes/no]: " answer
  case "${answer,,}" in
    yes|y) ;;
    *) return ;;
  esac

  if lsmod | grep -q '^pcan\b'; then
    run sudo modprobe -r pcan
  fi

  pcan_dir="$(find "${HOME}" -maxdepth 2 -type d -name 'peak-linux-driver-*' | sort | tail -n1 || true)"
  [[ -n "${pcan_dir}" ]] || return
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ sudo make -C ${pcan_dir} uninstall"
    return
  fi
  run sudo make -C "${pcan_dir}" uninstall
}

prepare_kcan_sdk() {
  if [[ -d "${KCAN_SDK_DIR}" ]]; then
    return
  fi

  if [[ ! -f "${KCAN_SDK_ZIP}" ]]; then
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      echo "+ wget -O ${KCAN_SDK_ZIP} ${KCAN_SDK_URL}"
    else
      run wget -O "${KCAN_SDK_ZIP}" "${KCAN_SDK_URL}"
    fi
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ unzip -o ${KCAN_SDK_ZIP} -d ${HOME}"
    return
  fi

  run unzip -o "${KCAN_SDK_ZIP}" -d "${HOME}"
  require_dir "${KCAN_SDK_DIR}"
}

build_kcan_sdk_once() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ sudo sed -i 's/-ftrivial-auto-var-init=zero//g' /usr/src/linux-headers-$(uname -r)/Makefile"
    echo "+ chmod +x ${KCAN_SDK_DIR}/build.sh"
    echo "+ (cd ${KCAN_SDK_DIR} && ./build.sh)"
    return
  fi

  require_dir "${KCAN_SDK_DIR}"
  require_file "${KCAN_SDK_DIR}/build.sh"

  run sudo sed -i 's/-ftrivial-auto-var-init=zero//g' "/usr/src/linux-headers-$(uname -r)/Makefile"
  run chmod +x "${KCAN_SDK_DIR}/build.sh"
  (cd "${KCAN_SDK_DIR}" && ./build.sh)
}

write_kcan_dkms_conf() {
  local gcc_bin
  gcc_bin="$(detect_kernel_gcc_binary)"
  command -v "${gcc_bin}" >/dev/null 2>&1 || gcc_bin="gcc"

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ sudo tee ${KCAN_DKMS_SRC}/dkms.conf"
    return
  fi

  cat <<EOF | sudo tee "${KCAN_DKMS_SRC}/dkms.conf" >/dev/null
PACKAGE_NAME="${KCAN_DKMS_NAME}"
PACKAGE_VERSION="${KCAN_DKMS_VERSION}"
CLEAN="make clean"
MAKE[0]="cd \${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/source; sed -i 's/-ftrivial-auto-var-init=zero//g' /usr/src/linux-headers-\${kernelver}/Makefile 2>/dev/null || true; make CC=${gcc_bin} DKMS_KERNEL_DIR=\${kernel_source_dir} MOD=MODVERSIONS PAR=NO_PARPORT_SUBSYSTEM USB=USB_SUPPORT PCI=PCI_SUPPORT PCIEC=PCIEC_SUPPORT ISA=ISA_SUPPORT DNG=NO_DONGLE_SUPPORT PCC=NO_PCCARD_SUPPORT NET=NETDEV_SUPPORT RT=NO_RT"
BUILT_MODULE_NAME[0]="kcan"
BUILT_MODULE_LOCATION[0]="."
DEST_MODULE_LOCATION[0]="/updates"
AUTOINSTALL="yes"
EOF
}

install_kcan_dkms() {
  local driver_src="${KCAN_SDK_DIR}/driver"
  request_sudo_for_install

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ sudo mkdir -p ${KCAN_DKMS_SRC}"
    echo "+ sudo cp -r ${driver_src}/* ${KCAN_DKMS_SRC}/"
    write_kcan_dkms_conf
    echo "+ sudo dkms remove -m ${KCAN_DKMS_NAME} -v ${KCAN_DKMS_VERSION} --all || true"
    echo "+ sudo dkms add -m ${KCAN_DKMS_NAME} -v ${KCAN_DKMS_VERSION}"
    echo "+ sudo dkms build -m ${KCAN_DKMS_NAME} -v ${KCAN_DKMS_VERSION}"
    echo "+ sudo dkms install -m ${KCAN_DKMS_NAME} -v ${KCAN_DKMS_VERSION}"
    return
  fi

  require_dir "${driver_src}"
  run sudo mkdir -p "${KCAN_DKMS_SRC}"
  run sudo cp -r "${driver_src}/." "${KCAN_DKMS_SRC}/"
  write_kcan_dkms_conf
  sudo dkms remove -m "${KCAN_DKMS_NAME}" -v "${KCAN_DKMS_VERSION}" --all >/dev/null 2>&1 || true
  run sudo dkms add -m "${KCAN_DKMS_NAME}" -v "${KCAN_DKMS_VERSION}"
  run sudo dkms build -m "${KCAN_DKMS_NAME}" -v "${KCAN_DKMS_VERSION}"
  run sudo dkms install -m "${KCAN_DKMS_NAME}" -v "${KCAN_DKMS_VERSION}"
}

verify_kcan_loaded() {
  run sudo modprobe kcan
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ lsmod | grep kcan"
    echo "+ ip link show"
    return
  fi

  lsmod | grep '^kcan\b' >/dev/null || { echo "ERROR: KCAN module not loaded" >&2; exit 1; }
  ip link show
}

enable_kcan_autoload() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ echo kcan | sudo tee /etc/modules-load.d/kcan.conf"
    return
  fi
  echo "kcan" | sudo tee /etc/modules-load.d/kcan.conf >/dev/null
}

install_kcan_driver() {
  require_not_root
  maybe_uninstall_pcan_driver
  install_kcan_dependencies
  prepare_kcan_sdk
  build_kcan_sdk_once
  install_kcan_dkms
  verify_kcan_loaded
  enable_kcan_autoload
}

check_installed_driver_paths() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ check /opt/openflex/acados/include and /opt/openflex/acados/lib/libacados.so"
    echo "+ check /usr/local/include/livox_lidar_api.h and /usr/local/lib/liblivox_lidar_sdk_shared.so"
    echo "+ check openarmx_can/openflex_can CMake config under /usr"
    return
  fi

  [[ -d /opt/openflex/acados/include && -f /opt/openflex/acados/lib/libacados.so ]] || {
    echo "ERROR: acados not found. Expected /opt/openflex/acados from openflex-acados_*.deb." >&2
    exit 1
  }
  require_file /usr/local/include/livox_lidar_api.h
  require_file /usr/local/lib/liblivox_lidar_sdk_shared.so

  local openarmx_can_ok=0
  local openflex_can_ok=0
  local config_path

  for config_path in \
    /usr/share/openarmx_can/cmake/openarmx_canConfig.cmake \
    /usr/lib/cmake/openarmx_can/openarmx_canConfig.cmake \
    /usr/lib/x86_64-linux-gnu/cmake/OpenArmXCAN/OpenArmXCANConfig.cmake; do
    [[ -f "${config_path}" ]] && openarmx_can_ok=1
  done
  [[ "${openarmx_can_ok}" -eq 1 ]] || { echo "ERROR: openarmx_can CMake config not found under /usr." >&2; exit 1; }

  for config_path in \
    /usr/share/openflex_can/cmake/openflex_canConfig.cmake \
    /usr/lib/cmake/openflex_can/openflex_canConfig.cmake \
    /usr/lib/x86_64-linux-gnu/cmake/openflex_can/openflex_canConfig.cmake; do
    [[ -f "${config_path}" ]] && openflex_can_ok=1
  done
  [[ "${openflex_can_ok}" -eq 1 ]] || { echo "ERROR: openflex_can CMake config not found under /usr." >&2; exit 1; }
}

desktop_dir() {
  if [[ -n "${XDG_DESKTOP_DIR:-}" ]]; then
    printf '%s\n' "${XDG_DESKTOP_DIR}"
  elif [[ -d "${HOME}/桌面" ]]; then
    printf '%s\n' "${HOME}/桌面"
  else
    printf '%s\n' "${HOME}/Desktop"
  fi
}

create_desktop_launcher() {
  local icon_path="${WORKSPACE_DIR}/src/openflex_integrated/openflex_gui/openflex_gui/openflex_vr.svg"
  local desktop_path

  require_file "${icon_path}"
  desktop_path="$(desktop_dir)/OpenFlex控制台.desktop"

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "+ mkdir -p $(dirname "${desktop_path}")"
    echo "+ write ${desktop_path}"
    echo "+ chmod +x ${desktop_path}"
    return
  fi

  mkdir -p "$(dirname "${desktop_path}")"
  {
    printf '%s\n' '[Desktop Entry]'
    printf '%s\n' 'Version=1.0'
    printf '%s\n' 'Type=Application'
    printf '%s\n' 'Name=OpenFlex 控制台'
    printf 'Exec=bash -c "source %q && source %q && ros2 run openflex_gui openflex_gui"\n' "${ROS_SETUP}" "${WORKSPACE_DIR}/install/setup.bash"
    printf 'Icon=%s\n' "${icon_path}"
    printf '%s\n' 'Terminal=false'
    printf '%s\n' 'Categories=Robotics;'
  } > "${desktop_path}"
  chmod +x "${desktop_path}"
}

package_exists() {
  local package_name="$1"
  colcon list --base-paths src --names-only | grep -Fxq "${package_name}"
}

build_packages() {
  local label="$1"
  shift
  local packages=()
  local package_name

  for package_name in "$@"; do
    if package_exists "${package_name}"; then
      packages+=("${package_name}")
    else
      echo "WARN: package not found, skipping: ${package_name}" >&2
    fi
  done

  [[ "${#packages[@]}" -gt 0 ]] || return

  echo
  echo "==> ${label}: ${packages[*]}"
  run colcon build \
    --packages-select "${packages[@]}" \
    --parallel-workers "${PARALLEL_WORKERS}" \
    --cmake-args -DCMAKE_BUILD_TYPE="${BUILD_TYPE}"

  if [[ "${DRY_RUN}" -eq 0 ]]; then
    source_if_exists "${WORKSPACE_DIR}/install/setup.bash"
  fi
}

build_one_by_one() {
  local label="$1"
  shift
  local package_name
  for package_name in "$@"; do
    build_packages "${label}: ${package_name}" "${package_name}"
  done
}

build_optional_one_by_one() {
  local label="$1"
  shift
  local package_name
  for package_name in "$@"; do
    if package_exists "${package_name}"; then
      build_packages "${label}: ${package_name}" "${package_name}"
    fi
  done
}

build_openflex_workspace() {
  build_one_by_one "single base package" \
    lift_slide_msgs \
    lift_slide_description \
    interface \
    swerve_description \
    openarmx_description \
    openarmx_head_description \
    openflex_vr_bridge \
    pcd2pgm \
    pointcloud_to_laserscan

  build_one_by_one "single external-driver package" \
    openarmx_hardware \
    openarmx_head_hardware \
    livox_ros_driver2 \
    nmpc_controller

  build_packages "lift runtime group" \
    lift_slide_driver \
    lift_slide_panel \
    lift_slide_bringup

  build_packages "swerve runtime group" \
    swerve_hardware \
    swerve_controller \
    swerve_bringup

  build_packages "openarmx runtime group" \
    openarmx_bringup \
    openarmx \
    openarmx_gravity_comp \
    openarmx_bimanual_moveit_config

  build_packages "openarmx tool panels group" \
    openarmx_joint_slider_panel \
    openarmx_gripper_panel \
    openarmx_kp_kd_panel \
    openarmx_battery_monitor \
    openarmx_preview_bringup

  build_packages "head runtime group" \
    openarmx_head_bringup \
    openarmx_head_joint_slider_panel \
    openarmx_head_vision_h264

  build_one_by_one "single python/tool package" \
    openarmx_teach \
    openarmx_teleop_vr \
    openarmx_head_teleop_vr_pico \
    openflex_teleop_exo \
    openflex_teleop_exo_speed_panel \
    openflex_gui \
    vikit_py

  build_packages "vikit mapping support group" \
    vikit_common \
    vikit_ros

  build_one_by_one "single mapping package" \
    fastlio2 \
    icp_registration \
    hba \
    pgo \
    fast_livo

  build_optional_one_by_one "single optional VLA package" \
    lerobot_robot_openflex_follower_ros2 \
    lerobot_teleoperator_openflex_leader_ros2

  build_packages "integrated final group" \
    openarmx_integrated_description \
    swerve_navigation \
    openarmx_integrated_bringup
}

prepare_build_environment() {
  ensure_workspace
  cd "${WORKSPACE_DIR}"
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    source_required "${ROS_SETUP}"
    source_if_exists "${WORKSPACE_DIR}/install/setup.bash"
  else
    echo "+ source ${ROS_SETUP}"
    echo "+ source ${WORKSPACE_DIR}/install/setup.bash if it exists"
  fi
}

install_dependencies_only() {
  require_not_root
  ensure_workspace
  ensure_user_camera_config
  ensure_user_lidar_config
  install_camera_dependencies
  install_system_build_dependencies
  install_driver_debs
  install_python_drivers
}

build_only() {
  require_not_root
  prepare_build_environment
  check_installed_driver_paths
  build_openflex_workspace
}

install_openflex() {
  install_dependencies_only
  build_only
  if [[ "${SKIP_DESKTOP}" -eq 0 ]]; then
    create_desktop_launcher
  fi
}

install_desktop_gui() {
  require_not_root
  require_dir "${WORKSPACE_DIR}/src"
  create_desktop_launcher
}

choose_mode() {
  if [[ -n "${MODE}" ]]; then
    return
  fi

  cat <<'MENU'
Please choose an installation option:
  1. 初次安装 OpenFlex
  2. 仅安装依赖
  3. 编译
  4. 安装桌面 GUI
  5. 安装 VR 软件
  6. 配置相机
  7. 配置雷达
  8. 安装 KCAN 驱动
MENU

  local choice
  read -r -p "请输入选项 [1/2/3/4/5/6/7/8]: " choice
  case "${choice}" in
    1) MODE="openflex" ;;
    2) MODE="install-deps" ;;
    3) MODE="build" ;;
    4) MODE="desktop" ;;
    5) MODE="vr" ;;
    6) MODE="camera" ;;
    7) MODE="lidar" ;;
    8) MODE="kcan" ;;
    *)
      echo "ERROR: invalid option: ${choice}" >&2
      exit 2
      ;;
  esac
}

main() {
  choose_mode
  case "${MODE}" in
    openflex)
      install_openflex
      ;;
    install-deps)
      install_dependencies_only
      ;;
    build)
      build_only
      ;;
    desktop)
      install_desktop_gui
      ;;
    vr)
      install_vr_software
      ;;
    camera)
      configure_cameras
      ;;
    lidar)
      configure_lidar
      ;;
    kcan)
      install_kcan_driver
      ;;
    *)
      echo "ERROR: invalid mode: ${MODE}" >&2
      exit 2
      ;;
  esac
}

main "$@"
