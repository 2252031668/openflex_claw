#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GITMODULES="${ROOT_DIR}/.gitmodules"
README_FILE="${ROOT_DIR}/README.md"

if [[ ! -f "${GITMODULES}" ]]; then
  echo "missing .gitmodules" >&2
  exit 1
fi

submodule_count="$(git config -f "${GITMODULES}" --get-regexp '^submodule\..*\.path$' | wc -l | tr -d ' ')"
if [[ "${submodule_count}" != "32" ]]; then
  echo "expected 32 submodules, got ${submodule_count}" >&2
  exit 1
fi

git config -f "${GITMODULES}" --get-regexp '^submodule\..*\.url$' >/dev/null

grep -Fq "git clone --recurse-submodules <你的外层仓库地址>" "${README_FILE}" || {
  echo "README is missing recurse-submodules clone flow" >&2
  exit 1
}

grep -Fq "git submodule update --init --recursive" "${README_FILE}" || {
  echo "README is missing recursive submodule update flow" >&2
  exit 1
}

if grep -Fq "sync_openflex_sources.sh" "${README_FILE}"; then
  echo "README still mentions removed sync script" >&2
  exit 1
fi

echo "submodule layout checks passed"
