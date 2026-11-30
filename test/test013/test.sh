#
# Test 013 - deterministic encryption.
#
# Purpose:
#   Encrypted value must depend only on password + variable name + plaintext.
#   No randomness - the same input always gives the same encrypted string.
#
#   Checks:
#     - encrypting the same file twice gives identical output
#     - changing one value changes only the line of that variable
#     - the same plaintext under different variable names gives different encrypted values
#     - different password gives different encrypted value
#     - round-trip restores the original file
#
# Usage (from any directory, normally executed by test.sh from project root):
#   /bin/bash test/test013/test.sh
#
# Requires binary built with:
#   /bin/bash compile.sh
#

_SHELL="$(ps -p $$ -o comm=)"; # bash || sh || zsh
_SHELL="$(basename ${_SHELL//-/})"
case ${_SHELL} in
  zsh)
    _DIR="$( cd "$( dirname "${(%):-%x}" )" && pwd -P )"
    _0="$( basename "${(%):-%N}" )"
    _SCRIPT="${(%):-%N}"
    _BINARY="/bin/zsh"
    ;;
  sh)
    # be carefull this will not work when sourcing this file in sh shell
    # will though work when called /bin/sh my_script.sh from any shell
    _DIR="$( cd "$( dirname "${0}" )" && pwd -P )"
    _0="$( basename "${0}" )"
    _SCRIPT="${0}"
    _BINARY="/bin/sh"
    ;;
  *)
    _DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd -P )"
    _0="$( basename "${BASH_SOURCE[0]}" )"
    _SCRIPT="${BASH_SOURCE[0]}"
    _BINARY="/bin/bash"
    ;;
esac
_PWD="$(pwd)"

_ROOT="$(cd "${_DIR}/../.." && pwd)"

source "${_ROOT}/bash/detect_arch.sh"
BIN="${SECURENV_BIN}"

if [[ ! -f "${BIN}" ]]; then
  echo "${0} error: binary not found at >${BIN}<"
  exit 1
fi

# --- encrypt the same file twice ---
CMD_ENC1="./bin/${ARCH_DIR}/securenv encrypt test/test013/.env.tmp test/test013/.env --password \"testpwd013\""
(cd "${_ROOT}" && eval "${CMD_ENC1}")
STATUS_ENC1=$?

if [[ "${STATUS_ENC1}" -ne 0 ]]; then
  echo "${0} error: first encrypt failed with exit code >${STATUS_ENC1}<"
  exit 1
fi

CMD_ENC2="./bin/${ARCH_DIR}/securenv encrypt test/test013/.env.tmp test/test013/.env.second --password \"testpwd013\""
(cd "${_ROOT}" && eval "${CMD_ENC2}")
STATUS_ENC2=$?

if [[ "${STATUS_ENC2}" -ne 0 ]]; then
  echo "${0} error: second encrypt failed with exit code >${STATUS_ENC2}<"
  exit 1
fi

if ! diff "${_DIR}/.env" "${_DIR}/.env.second"; then
  echo "${0} error: encrypting the same file twice produced different output"
  exit 1
fi

# --- whole encrypted file must match the snapshot exactly ---
source "${_ROOT}/test/assert_expected.sh"
if ! assert_expected "${_DIR}/.env" "${_DIR}/.env.expected"; then
  exit 1
fi

# --- all values really encrypted ---
if ! grep -q '^SECRET_A="securenv:' "${_DIR}/.env"; then
  echo "${0} error: SECRET_A was not encrypted with securenv: prefix"
  exit 1
fi

if ! grep -q '^## securenv:' "${_DIR}/.env"; then
  echo "${0} error: ## comment was not encrypted with securenv: prefix"
  exit 1
fi

# --- the same plaintext under different variable names must differ ---
VALUE_B="$(grep '^SECRET_B=' "${_DIR}/.env" | cut -d= -f2-)"
VALUE_C="$(grep '^SECRET_C=' "${_DIR}/.env" | cut -d= -f2-)"

if [[ "${VALUE_B}" == "${VALUE_C}" ]]; then
  echo "${0} error: SECRET_B and SECRET_C hold the same plaintext and got the same encrypted value >${VALUE_B}<"
  exit 1
fi

# --- change one value: only that line can change ---
sed 's/^SECRET_A=.*$/SECRET_A="value-a-changed"/' "${_DIR}/.env.tmp" > "${_DIR}/.env.tmp.changed"

CMD_ENC3="./bin/${ARCH_DIR}/securenv encrypt test/test013/.env.tmp.changed test/test013/.env.changed --password \"testpwd013\""
(cd "${_ROOT}" && eval "${CMD_ENC3}")
STATUS_ENC3=$?

if [[ "${STATUS_ENC3}" -ne 0 ]]; then
  echo "${0} error: encrypt of changed file failed with exit code >${STATUS_ENC3}<"
  exit 1
fi

if ! assert_expected "${_DIR}/.env.changed" "${_DIR}/.env.changed.expected"; then
  exit 1
fi

VALUE_A="$(grep '^SECRET_A=' "${_DIR}/.env" | cut -d= -f2-)"
VALUE_A_CHANGED="$(grep '^SECRET_A=' "${_DIR}/.env.changed" | cut -d= -f2-)"

if [[ "${VALUE_A}" == "${VALUE_A_CHANGED}" ]]; then
  echo "${0} error: SECRET_A plaintext changed but encrypted value stayed the same >${VALUE_A}<"
  exit 1
fi

REST="$(grep -v '^SECRET_A=' "${_DIR}/.env")"
REST_CHANGED="$(grep -v '^SECRET_A=' "${_DIR}/.env.changed")"

if [[ "${REST}" != "${REST_CHANGED}" ]]; then
  echo "${0} error: changing SECRET_A changed also other lines of encrypted file"
  exit 1
fi

# --- different password must give different encrypted value ---
CMD_ENC4="./bin/${ARCH_DIR}/securenv encrypt test/test013/.env.tmp test/test013/.env.otherpwd --password \"otherpwd013\""
(cd "${_ROOT}" && eval "${CMD_ENC4}")
STATUS_ENC4=$?

if [[ "${STATUS_ENC4}" -ne 0 ]]; then
  echo "${0} error: encrypt with other password failed with exit code >${STATUS_ENC4}<"
  exit 1
fi

if ! assert_expected "${_DIR}/.env.otherpwd" "${_DIR}/.env.otherpwd.expected"; then
  exit 1
fi

VALUE_A_OTHERPWD="$(grep '^SECRET_A=' "${_DIR}/.env.otherpwd" | cut -d= -f2-)"

if [[ "${VALUE_A}" == "${VALUE_A_OTHERPWD}" ]]; then
  echo "${0} error: different password gave the same encrypted value for SECRET_A >${VALUE_A}<"
  exit 1
fi

# --- round-trip ---
CMD_DEC="./bin/${ARCH_DIR}/securenv decrypt test/test013/.env test/test013/.env.dec --password \"testpwd013\""
(cd "${_ROOT}" && eval "${CMD_DEC}")
STATUS_DEC=$?

if [[ "${STATUS_DEC}" -ne 0 ]]; then
  echo "${0} error: decrypt failed with exit code >${STATUS_DEC}<"
  exit 1
fi

if ! diff "${_DIR}/.env.tmp" "${_DIR}/.env.dec"; then
  echo "${0} error: round-trip failed - decrypted output does not match original .env.tmp"
  exit 1
fi

cat <<EEE
  ${CMD_ENC1}
  ${CMD_ENC2}
  ${CMD_ENC3}
  ${CMD_ENC4}
  ${CMD_DEC}
EEE
exit 0
