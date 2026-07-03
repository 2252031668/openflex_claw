#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

assert_dir() {
  local path="$1"
  if [[ ! -d "${path}" ]]; then
    echo "missing directory: ${path}" >&2
    exit 1
  fi
}

assert_file() {
  local path="$1"
  if [[ ! -f "${path}" ]]; then
    echo "missing file: ${path}" >&2
    exit 1
  fi
}

assert_contains() {
  local file="$1"
  local pattern="$2"
  if ! grep -Fq -- "${pattern}" "${file}"; then
    echo "missing pattern in ${file}: ${pattern}" >&2
    exit 1
  fi
}

assert_file "${ROOT_DIR}/scripts/install_and_build_openflex.sh"
assert_file "${ROOT_DIR}/README.md"
assert_file "${ROOT_DIR}/.gitmodules"

assert_dir "${ROOT_DIR}/openflex_all"
assert_dir "${ROOT_DIR}/openflex_all/openflex_drivers"
assert_dir "${ROOT_DIR}/openflex_all/openflex_vr_apk"
assert_dir "${ROOT_DIR}/openflex_all/openflex_maps"
assert_dir "${ROOT_DIR}/openflex_all/openflex_models"
assert_dir "${ROOT_DIR}/openflex_all/openflex_ws/src"
assert_dir "${ROOT_DIR}/openflex_all/openflex_ws/src/OpenFleX/.git"

assert_contains "${ROOT_DIR}/scripts/install_and_build_openflex.sh" "--openflex"
assert_contains "${ROOT_DIR}/scripts/install_and_build_openflex.sh" "--build"
assert_contains "${ROOT_DIR}/scripts/install_and_build_openflex.sh" "--install-deps"

if grep -Fq -- "--sync-source" "${ROOT_DIR}/scripts/install_and_build_openflex.sh"; then
  echo "install/build script must not expose --sync-source" >&2
  exit 1
fi

submodule_count="$(git config -f "${ROOT_DIR}/.gitmodules" --get-regexp '^submodule\..*\.path$' | wc -l | tr -d ' ')"
if [[ "${submodule_count}" != "32" ]]; then
  echo "expected 32 submodules, got ${submodule_count}" >&2
  exit 1
fi

echo "smoke layout checks passed"
