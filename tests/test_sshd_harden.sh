#!/bin/sh
# POSIX test suite for sshd-harden (runs cleanly under dash, bash --posix, ash, OpenBSD sh)

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SCRIPT_PATH="${SCRIPT_DIR}/sshd-harden"

PASS_COUNT=0
FAIL_COUNT=0
TEST_TMP=""

cleanup_tests() {
    [ -n "${TEST_TMP}" ] && rm -rf "${TEST_TMP}" 2>/dev/null || true
}
trap cleanup_tests EXIT INT TERM HUP

TEST_TMP=$(mktemp -d "${TMPDIR:-/tmp}/sshd_harden_test.XXXXXX")

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    printf '  [PASS] %s\n' "$1"
}

fail() {
    FAIL_COUNT=$((FAIL_COUNT + 1))
    printf '  [FAIL] %s\n' "$1" >&2
}

assert_eq() {
    _desc="$1"
    _expected="$2"
    _actual="$3"
    if [ "${_expected}" = "${_actual}" ]; then
        pass "${_desc}"
    else
        fail "${_desc} (expected: '${_expected}', actual: '${_actual}')"
    fi
}

assert_contains() {
    _desc="$1"
    _needle="$2"
    _haystack="$3"
    if printf '%s\n' "${_haystack}" | grep -Fq -- "${_needle}"; then
        pass "${_desc}"
    else
        fail "${_desc} (missing: '${_needle}')"
    fi
}

assert_not_contains() {
    _desc="$1"
    _needle="$2"
    _haystack="$3"
    if printf '%s\n' "${_haystack}" | grep -Fq -- "${_needle}"; then
        fail "${_desc} (unexpectedly found: '${_needle}')"
    else
        pass "${_desc}"
    fi
}

assert_exit_nonzero() {
    _desc="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        fail "${_desc} (expected non-zero exit, got 0)"
    else
        pass "${_desc}"
    fi
}

printf 'Running sshd-harden test suite...\n\n'

# ==============================================================================
# 1. CLI Argument Parsing & Validation Tests
# ==============================================================================
printf '1. CLI argument parsing & validation:\n'

_ver_out=$("${SCRIPT_PATH}" --version)
assert_contains "--version prints script name and version" "sshd-harden " "${_ver_out}"

_help_out=$("${SCRIPT_PATH}" --help)
assert_contains "--help prints usage line" "Usage:" "${_help_out}"
assert_contains "--help documents --version" "--version" "${_help_out}"

assert_exit_nonzero "rejects non-numeric --port" "${SCRIPT_PATH}" --port abc
assert_exit_nonzero "rejects out-of-range --port 0" "${SCRIPT_PATH}" --port 0
assert_exit_nonzero "rejects out-of-range --port 70000" "${SCRIPT_PATH}" --port 70000
assert_exit_nonzero "rejects missing value for --port" "${SCRIPT_PATH}" --port --dry-run
assert_exit_nonzero "rejects invalid --max-sessions 0" "${SCRIPT_PATH}" --max-sessions 0
assert_exit_nonzero "rejects invalid --max-sessions 101" "${SCRIPT_PATH}" --max-sessions 101
assert_exit_nonzero "rejects conflicting --regen-keys and --no-regen-keys" "${SCRIPT_PATH}" --regen-keys --no-regen-keys
assert_exit_nonzero "rejects unknown CLI option" "${SCRIPT_PATH}" --definitely-not-a-flag

# ==============================================================================
# 2. Unit Tests (sourcing sshd-harden with SSHD_HARDEN_TEST=1)
# ==============================================================================
printf '\n2. Unit tests (sourced functions):\n'

# Source inside a subshell per group so cleanup traps stay isolated from the runner
if (
    SSHD_HARDEN_TEST=1
    # shellcheck source=../sshd-harden
    . "${SCRIPT_PATH}"
    trap - EXIT INT TERM HUP

    _sup=$(printf '%s\n' "curve25519-sha256" "mlkem768x25519-sha256" "diffie-hellman-group16-sha512")
    _got=$(filter_algorithms "mlkem768x25519-sha256 sntrup761x25519-sha512 curve25519-sha256" "${_sup}")
    [ "${_got}" = "mlkem768x25519-sha256,curve25519-sha256" ] || exit 11

    _got=$(strip_algorithm_token "ssh-mldsa44-ed25519,ssh-ed25519,rsa-sha2-512" "ssh-mldsa44-ed25519")
    [ "${_got}" = "ssh-ed25519,rsa-sha2-512" ] || exit 12

    _got=$(strip_algorithm_token "ssh-ed25519,rsa-sha2-512" "missing-alg")
    [ "${_got}" = "ssh-ed25519,rsa-sha2-512" ] || exit 13

    _list=""
    _list=$(append_unique_word "${_list}" "alice")
    _list=$(append_unique_word "${_list}" "bob")
    _list=$(append_unique_word "${_list}" "alice")
    _list=$(append_unique_word "${_list}" "al")
    [ "${_list}" = "alice bob al" ] || exit 14

    _empty_keys="${TEST_TMP}/empty_keys"
    printf '# comment only\n   \n# another\n' > "${_empty_keys}"
    if file_has_ssh_keys "${_empty_keys}"; then
        exit 15
    fi

    _valid_keys="${TEST_TMP}/valid_keys"
    printf '# comment\nssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKey user@host\n' > "${_valid_keys}"
    if ! file_has_ssh_keys "${_valid_keys}"; then
        exit 16
    fi

    _custom_tmp="${TEST_TMP}/custom_tmp"
    mkdir -p "${_custom_tmp}"
    _got_tmp=$(TMPDIR="${_custom_tmp}" select_scratch_tmp_dir)
    [ "${_got_tmp}" = "${_custom_tmp}" ] || exit 17
); then
    pass "filter_algorithms, strip_algorithm_token, append_unique_word, file_has_ssh_keys, select_scratch_tmp_dir"
else
    fail "core pure helper unit tests failed"
fi

# Test detect_existing_settings against fixture configs
_fx_dir="${TEST_TMP}/fx_ssh"
mkdir -p "${_fx_dir}/sshd_config.d"
cat << 'EOF' > "${_fx_dir}/sshd_config"
# Sample existing config
Port=2222
ListenAddress 10.0.0.5
Match User backup
    Port 9999
EOF
cat << 'EOF' > "${_fx_dir}/sshd_config.d/50-cloud-init.conf"
AuthorizedKeysCommand /usr/bin/ec2-keys
EOF

if (
    SSHD_HARDEN_TEST=1
    # shellcheck source=../sshd-harden
    . "${SCRIPT_PATH}"
    trap - EXIT INT TERM HUP

    SSHD_CONFIG="${_fx_dir}/sshd_config"
    SSH_DIR="${_fx_dir}"
    SSHD_BIN=""
    CLI_PORT=""
    CLI_LISTEN_ADDRS=""
    detect_existing_settings

    [ "${SSH_PORT}" = "2222" ] || exit 21
    [ "${LISTEN_ADDRS}" = "10.0.0.5" ] || exit 22
    [ "${HAS_AUTH_KEYS_CMD}" -eq 1 ] || exit 23
    case "${DROPIN_FILES}" in
        *50-cloud-init.conf*) ;;
        *) exit 24 ;;
    esac

    # Test wildcard pair omission (0.0.0.0 + :: -> empty ListenAddress)
    cat << 'EOF' > "${_fx_dir}/sshd_config"
Port 22
ListenAddress 0.0.0.0
ListenAddress ::
EOF
    detect_existing_settings
    [ -z "${LISTEN_ADDRS}" ] || exit 25
); then
    pass "detect_existing_settings (Port=N, Match boundary, ListenAddress, wildcard omission, drop-ins, AuthorizedKeysCommand)"
else
    fail "detect_existing_settings fixture test failed"
fi

# Test generate_config_file output
_gen_cfg="${TEST_TMP}/generated_sshd_config"
(
    SSHD_HARDEN_TEST=1
    # shellcheck source=../sshd-harden
    . "${SCRIPT_PATH}"
    trap - EXIT INT TERM HUP

    SSH_PORT="2222"
    LISTEN_ADDRS="192.0.2.10"
    HOSTKEY_DIR="${_fx_dir}"
    SUPPORT_MLDSA_HOSTKEY=0
    PERMIT_ROOT_LOGIN="no"
    HAS_AUTH_KEYS2=0
    MAX_SESSIONS="3"
    ALLOW_TCP_FORWARDING="yes"
    ALLOW_AGENT_FORWARDING="no"
    ALLOW_GROUP="wheel"
    KBD_KEYWORD="KbdInteractiveAuthentication"
    SUPPORT_GSSAPI=1
    SUPPORT_USE_PAM=1
    SUPPORT_VERSION_ADDENDUM=1
    SUPPORT_PER_SOURCE_PENALTIES=1
    HOSTKEY_ALGORITHMS="ssh-ed25519,rsa-sha2-512"
    KEX_ALGORITHMS="mlkem768x25519-sha256"
    CIPHERS="aes256-gcm@openssh.com"
    MACS="hmac-sha2-512-etm@openssh.com"

    generate_config_file "${_gen_cfg}" 1
)
_gen_content=$(cat "${_gen_cfg}")
assert_contains "generated config includes custom Port" "Port 2222" "${_gen_content}"
assert_contains "generated config includes ListenAddress" "ListenAddress 192.0.2.10" "${_gen_content}"
assert_contains "generated config includes AllowGroups" "AllowGroups wheel" "${_gen_content}"
assert_contains "generated config includes AllowTcpForwarding yes" "AllowTcpForwarding yes" "${_gen_content}"
assert_contains "generated config includes PerSourcePenalties" "PerSourcePenalties yes" "${_gen_content}"
assert_contains "generated config includes script version header" "Generated by " "${_gen_content}"
assert_not_contains "generated config omits sshd_config.d Include" "Include " "${_gen_content}"

# ==============================================================================
# 3. End-to-End Non-Destructive CLI Tests
# ==============================================================================
printf '\n3. End-to-end non-destructive CLI tests:\n'

# --list-backups against fixture backup directory
_bak_root="${TEST_TMP}/bak_fixture"
mkdir -p "${_bak_root}/backups"
printf 'Port 22\n' > "${_bak_root}/sshd_config"
printf 'Port 22\n' > "${_bak_root}/backups/sshd_config.bak.20260101-120000"
printf 'Port 22\n' > "${_bak_root}/backups/sshd_config.bak.20260102-120000"
printf 'dummy\n' > "${_bak_root}/backups/ssh_host_ed25519_key.bak.20260102-120000"

_lb_out=$("${SCRIPT_PATH}" --no-color -c "${_bak_root}/sshd_config" --list-backups)
assert_contains "--list-backups lists config-only backup" "20260101-120000    (config only)" "${_lb_out}"
assert_contains "--list-backups lists config+host-keys backup" "20260102-120000    (config + host keys)" "${_lb_out}"

# --firewall-guide with custom Port in fixture config
printf 'Port 2244\n' > "${_bak_root}/sshd_config"
_fw_out=$("${SCRIPT_PATH}" --no-color -c "${_bak_root}/sshd_config" --firewall-guide)
assert_contains "--firewall-guide uses detected port 2244" "2244" "${_fw_out}"

# --dry-run and --dry-run --diff (when sshd is installed on the host)
if [ -x /usr/sbin/sshd ] || [ -x /usr/local/sbin/sshd ] || [ -x /sbin/sshd ] || command -v sshd >/dev/null 2>&1; then
    _before_cksum=$(cksum "${_bak_root}/sshd_config")
    _dry_out=$("${SCRIPT_PATH}" --dry-run --diff --no-color -c "${_bak_root}/sshd_config" 2>&1)
    _after_cksum=$(cksum "${_bak_root}/sshd_config")
    assert_contains "--dry-run --diff passes sshd -t syntax validation" "Syntax validation passed" "${_dry_out}"
    assert_contains "--dry-run --diff prints unified diff header" "Configuration Diff" "${_dry_out}"
    assert_eq "--dry-run --diff does not modify target sshd_config" "${_before_cksum}" "${_after_cksum}"
else
    printf '  [SKIP] sshd binary not found; skipping live --dry-run sshd -t check\n'
fi

printf '\nSummary: %d passed, %d failed\n' "${PASS_COUNT}" "${FAIL_COUNT}"
[ "${FAIL_COUNT}" -eq 0 ]
