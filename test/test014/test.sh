#
# Test 014 - securenv --update (the binary replaces itself with a release).
#
# Purpose:
#   Releases are faked in a local directory (SECURENV_RELEASES), with the same layout github has:
#     <dir>/latest                    tag of the latest release (github: redirect)
#     <dir>/download/<tag>/<asset>
#     <dir>/download/<tag>/SHA256SUMS.txt
#
#   --update refuses to touch a local build (version "dev"), so this test builds two
#   binaries with real versions (v9.9.8 and v9.9.9) using cargo. That is why it is slower
#   than other tests and why it needs cargo (not only the binary from bin/).
#
#   Every case asserts the output, the exit code and that the "installed" file is
#   byte for byte what is expected, with no temporary files left next to it.
#
# Usage (from any directory, normally executed by test.sh from project root):
#   /bin/bash test/test014/test.sh
#
# Requires binary built with:
#   /bin/bash compile.sh
#
# NOTE: after this test target/ holds binary of version v9.9.9, bin/ is not touched.
#       The network path (redirect of github /releases/latest) is not covered here.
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

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) ASSET="securenv-darwin-arm64" ;;
  Linux-x86_64) ASSET="securenv-linux-x64" ;;
  Linux-aarch64 | Linux-arm64) ASSET="securenv-linux-arm64" ;;
  *)
    echo "  skipped: no released binaries for $(uname -s)-$(uname -m)"
    exit 0
    ;;
esac

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# fail <message>
function fail {
  echo "${0} error: ${1}"
  exit 1
}

# assert_contains <text> <expected part> <label>
function assert_contains {
  if [[ "${1}" != *"${2}"* ]]; then
    fail "${3}: expected to find >${2}< in output >${1}<"
  fi
}

# assert_eq <text> <expected> <label>
function assert_eq {
  if [[ "${1}" != "${2}" ]]; then
    fail "${3}: expected >${2}< got >${1}<"
  fi
}

function sha256 {
  if command -v sha256sum > /dev/null 2>&1; then
    sha256sum "${@}"
  else
    shasum -a 256 "${@}"
  fi
}

# build_version <version> <output file>
function build_version {
  local BUILT="${_ROOT}/target/release/securenv"
  local STATUS="0"
  if [[ -n "${TARGET}" ]]; then
    SECURENV_VERSION="${1}" cargo build --release --target "${TARGET}" --manifest-path "${_ROOT}/Cargo.toml" > "${WORK}/cargo.log" 2>&1
    STATUS="${?}"
    BUILT="${_ROOT}/target/${TARGET}/release/securenv"
  else
    SECURENV_VERSION="${1}" cargo build --release --manifest-path "${_ROOT}/Cargo.toml" > "${WORK}/cargo.log" 2>&1
    STATUS="${?}"
  fi
  if [[ "${STATUS}" != "0" ]]; then
    cat "${WORK}/cargo.log"
    fail "cargo build of version >${1}< failed with exit code >${STATUS}<"
  fi
  cp "${BUILT}" "${2}"
  assert_eq "$("${2}" --version)" "securenv ${1}" "version of the binary built for the test"
}

# release <directory of releases> <tag> <binary>
function release {
  local TARGET_DIR="${1}/download/${2}"
  mkdir -p "${TARGET_DIR}"
  cp "${3}" "${TARGET_DIR}/${ASSET}"
  (cd "${TARGET_DIR}" && sha256 "${ASSET}" > SHA256SUMS.txt)
}

build_version v9.9.8 "${WORK}/bin-v9.9.8"
build_version v9.9.9 "${WORK}/bin-v9.9.9"

REL="${WORK}/releases"
release "${REL}" v9.9.8 "${WORK}/bin-v9.9.8"
release "${REL}" v9.9.9 "${WORK}/bin-v9.9.9"
echo "v9.9.9" > "${REL}/latest"

# installed: v9.9.8
INSTALLED_DIR="${WORK}/installed"
INSTALLED="${INSTALLED_DIR}/securenv"
mkdir "${INSTALLED_DIR}"
cp "${REL}/download/v9.9.8/${ASSET}" "${INSTALLED}"
chmod 755 "${INSTALLED}"

export SECURENV_RELEASES="${REL}"

# run <args...> - output (stdout + stderr) and exit code of installed binary, no terminal on stdin
function run {
  "${INSTALLED}" "${@}" < /dev/null 2>&1
  echo "code=${?}"
}

# installed <tag> <label> - installed file is exactly the one from given release, nothing else left
function installed {
  if ! cmp -s "${INSTALLED}" "${REL}/download/${1}/${ASSET}"; then
    fail "${2}: installed binary is not the one from ${1}"
  fi
  assert_eq "$(ls -A "${INSTALLED_DIR}" | tr '\n' ' ')" "securenv " "${2}: no other files left in the directory"
  assert_eq "$("${INSTALLED}" --version)" "securenv ${1}" "${2}: --version"
}

installed v9.9.8 "before"

# --check: only information
OUT="$(run --update --check)"
assert_eq "${OUT}" "installed: v9.9.8
latest: v9.9.9
to install it: securenv --update
code=0" "--update --check"
installed v9.9.8 "after --check"

# no terminal and no SECURENV_CONFIRM=false: error instead of hanging
OUT="$(run --update)"
assert_contains "${OUT}" "needs confirmation and there is no terminal, use SECURENV_CONFIRM=false" "no terminal"
assert_contains "${OUT}" "code=1" "no terminal: exit code"
installed v9.9.8 "after no terminal"

# answer "no"
OUT="$(SECURENV_TEST_ANSWER="n" run --update)"
assert_contains "${OUT}" "nothing changed" "answer no"
assert_contains "${OUT}" "code=0" "answer no: exit code"
installed v9.9.8 "after answer no"

# wrong arguments
OUT="$(run --update --check extra)"
assert_contains "${OUT}" "securenv error: wrong arguments of --update, usage:" "wrong arguments"
assert_contains "${OUT}" "code=1" "wrong arguments: exit code"
installed v9.9.8 "after wrong arguments"

# release with broken download: checksum doesn't match
BAD="${WORK}/releases-bad-checksum"
cp -R "${REL}" "${BAD}"
echo "x" >> "${BAD}/download/v9.9.9/${ASSET}"
OUT="$(SECURENV_RELEASES="${BAD}" SECURENV_CONFIRM=false run --update)"
assert_contains "${OUT}" "checksum of downloaded >${ASSET}< doesn't match" "broken download"
assert_contains "${OUT}" "code=1" "broken download: exit code"
installed v9.9.8 "after broken download"

# release where checksum is fine, but the binary reports other version: caught by executing it
BAD="${WORK}/releases-bad-version"
cp -R "${REL}" "${BAD}"
cp "${WORK}/bin-v9.9.8" "${BAD}/download/v9.9.9/${ASSET}"
(cd "${BAD}/download/v9.9.9" && sha256 "${ASSET}" > SHA256SUMS.txt)
OUT="$(SECURENV_RELEASES="${BAD}" SECURENV_CONFIRM=false run --update)"
assert_contains "${OUT}" "downloaded binary doesn't work here, nothing was changed" "binary of other version"
assert_contains "${OUT}" "code=1" "binary of other version: exit code"
installed v9.9.8 "after binary of other version"

# release which doesn't exist
OUT="$(SECURENV_CONFIRM=false run --update v1.2.3)"
assert_contains "${OUT}" "is >v1.2.3< a published release with all files?" "not existing release"
assert_contains "${OUT}" "code=1" "not existing release: exit code"
installed v9.9.8 "after not existing release"

# the update, confirmed with default answer (Enter)
OUT="$(SECURENV_TEST_ANSWER="y" run --update)"
assert_contains "${OUT}" "checksum ok: ${ASSET}" "update: checksum"
assert_contains "${OUT}" "test ok: installed binary reports securenv v9.9.9" "update: tested after replacing"
assert_contains "${OUT}" "securenv updated: v9.9.8 -> v9.9.9" "update"
assert_contains "${OUT}" "code=0" "update: exit code"
installed v9.9.9 "after update"

# nothing to do
OUT="$(run --update)"
assert_eq "${OUT}" "installed: v9.9.9
latest: v9.9.9
securenv is up to date
code=0" "up to date"
installed v9.9.9 "after up to date"

# given release, also older one
OUT="$(SECURENV_CONFIRM=false run --update v9.9.8)"
assert_contains "${OUT}" "requested: v9.9.8" "downgrade: requested"
assert_contains "${OUT}" "securenv updated: v9.9.9 -> v9.9.8" "downgrade"
assert_contains "${OUT}" "code=0" "downgrade: exit code"
installed v9.9.8 "after downgrade"

# local build is not a release
OUT="$(SECURENV_CONFIRM=false "${BIN}" --update < /dev/null 2>&1; echo "code=${?}")"
assert_contains "${OUT}" "this binary is a local build (version dev)" "local build"
assert_contains "${OUT}" "code=1" "local build: exit code"

cat <<EEE
  SECURENV_RELEASES=<local dir> securenv --update --check
  SECURENV_RELEASES=<local dir> securenv --update
  SECURENV_RELEASES=<local dir> SECURENV_CONFIRM=false securenv --update v9.9.8
EEE
exit 0
