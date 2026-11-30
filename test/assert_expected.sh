#
# Helper for test/test*/test.sh scripts - compares file produced by securenv with
# committed snapshot (exact expected content).
#
# Possible because encryption is deterministic: the same password + variable name +
# value always gives the same encrypted string, so encrypted files can be compared
# byte for byte.
#
# This file is designed to be sourced (it only defines function), not executed:
#
#   source "${ROOT}/test/assert_expected.sh"
#
#   if ! assert_expected "${DIR}/.env" "${DIR}/.env.expected"; then
#     exit 1
#   fi
#
# Normal run (from project root) - fails when produced file differs from snapshot
# or when snapshot is missing:
#
#   /bin/bash test.sh
#
# (Re)generate all snapshots - use it first time and every time when encryption format
# or test input (.env.tmp, password, mask) changes. Review the git diff of
# test/test*/.env*.expected before committing:
#
#   UPDATE_EXPECTED=1 /bin/bash test.sh
#

# assert_expected <produced file> <snapshot file>
# returns 0 when identical (or when snapshot was written in UPDATE_EXPECTED=1 mode), 1 otherwise
function assert_expected {
  local ACTUAL="${1}"
  local EXPECTED="${2}"

  if [[ ! -f "${ACTUAL}" ]]; then
    echo "${0} error: produced file ACTUAL=>${ACTUAL}< does not exist"
    return 1
  fi

  if [[ "${UPDATE_EXPECTED:-}" == "1" ]]; then
    cp "${ACTUAL}" "${EXPECTED}"
    return $?
  fi

  if [[ -f "${EXPECTED}" ]]; then
    if diff "${EXPECTED}" "${ACTUAL}"; then
      return 0
    fi
    echo "${0} error: produced file ACTUAL=>${ACTUAL}< differs from snapshot EXPECTED=>${EXPECTED}<"
    return 1
  fi

  echo "${0} error: snapshot EXPECTED=>${EXPECTED}< does not exist. Generate it with: UPDATE_EXPECTED=1 /bin/bash test.sh"
  return 1
}
