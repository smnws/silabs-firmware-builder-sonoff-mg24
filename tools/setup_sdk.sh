#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SDK_DIR="${REPO_ROOT}/sdks"
SDK_VERSION="2026.12.0"
RREV="f3dcb0d3c8db71848b5945069ba12e78"
PKG="7eec8f2599d624df918f68fe5463ed3246202c6e"
PREV="5b2587fbedd567620c7c300bcf47e597"
SDK_URL="https://conan.silabs.net/v2/conans/simplicity-sdk/${SDK_VERSION}/silabs/_/revisions/${RREV}/packages/${PKG}/revisions/${PREV}/files/conan_package.tgz"
SDK_SHA256="80b2c48599659ae3062355aa8b589123da6b58206f2d2d57ce0513ae5cfd6a35"

BASE_NAME="simplicity_sdk_${SDK_VERSION}"
ARCHIVE_NAME="conan_package.tgz"
STAMP_FILE="${SDK_DIR}/.${BASE_NAME}.sha256"

has_sdk_sentinel() {
    local dir="$1"
    for f in "${dir}"/*_sdk.slcs; do
        if [ -f "${f}" ]; then
            return 0
        fi
    done
    return 1
}

has_matching_stamp() {
    [ -f "${STAMP_FILE}" ] && [ "$(cat "${STAMP_FILE}")" = "${SDK_SHA256}" ]
}

FORCE=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --force)
            FORCE=1
            shift
            ;;
        -h|--help)
            echo "Usage: $0 [--force]"
            exit 0
            ;;
        *)
            echo "Error: unknown argument '$1'. Usage: $0 [--force]" >&2
            exit 1
            ;;
    esac
done

mkdir -p "${SDK_DIR}"

if [ "${FORCE}" -ne 1 ] && has_sdk_sentinel "${SDK_DIR}/${BASE_NAME}" && has_matching_stamp; then
    echo "SDK ${BASE_NAME} is already downloaded and configured."
    exit 0
fi

if { [ -e "${SDK_DIR}/${BASE_NAME}" ] || [ -L "${SDK_DIR}/${BASE_NAME}" ]; } \
   && [ ! -f "${STAMP_FILE}" ] && [ "${FORCE}" -ne 1 ]; then
    echo "Error: ${SDK_DIR}/${BASE_NAME} exists without a managed checksum stamp; refusing to overwrite. Pass --force to replace it." >&2
    exit 1
fi

TMP_DIR="$(mktemp -d "${SDK_DIR}/.${BASE_NAME}.tmp.XXXXXX")"
cleanup() {
    rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

CURL_OPTS=(-fsSL --retry 5 --retry-delay 2)
if curl --help all 2>/dev/null | grep -F -- --retry-all-errors >/dev/null; then
    CURL_OPTS+=(--retry-all-errors)
else
    CURL_OPTS+=(--retry-connrefused)
fi

echo "Downloading Simplicity SDK ${SDK_VERSION}..."
curl "${CURL_OPTS[@]}" -o "${TMP_DIR}/${ARCHIVE_NAME}" "${SDK_URL}"

echo "Verifying SHA-256 checksum..."
(cd "${TMP_DIR}" && sha256sum -c <<EOF
${SDK_SHA256}  ${ARCHIVE_NAME}
EOF
)

echo "Extracting Simplicity SDK ${SDK_VERSION}..."
mkdir -p "${TMP_DIR}/${BASE_NAME}"
tar -xzf "${TMP_DIR}/${ARCHIVE_NAME}" -C "${TMP_DIR}/${BASE_NAME}"
rm -f "${TMP_DIR}/${ARCHIVE_NAME}"

if ! has_sdk_sentinel "${TMP_DIR}/${BASE_NAME}"; then
    echo "Error: extracted ${BASE_NAME} does not contain a *_sdk.slcs file." >&2
    exit 1
fi

printf '%s\n' "${SDK_SHA256}" > "${TMP_DIR}/stamp"

OLD_PARENT=""
OLD_DIR=""
if [ -e "${SDK_DIR}/${BASE_NAME}" ] || [ -L "${SDK_DIR}/${BASE_NAME}" ]; then
    OLD_PARENT="$(mktemp -d "${SDK_DIR}/.${BASE_NAME}.old.XXXXXX")"
    OLD_DIR="${OLD_PARENT}/${BASE_NAME}"
    if ! mv "${SDK_DIR}/${BASE_NAME}" "${OLD_DIR}"; then
        rmdir "${OLD_PARENT}" 2>/dev/null || true
        echo "Error: failed to move existing ${BASE_NAME} aside." >&2
        exit 1
    fi
fi

restore_old_sdk() {
    if [ -e "${SDK_DIR}/${BASE_NAME}" ] || [ -L "${SDK_DIR}/${BASE_NAME}" ]; then
        if ! rm -rf "${SDK_DIR:?}/${BASE_NAME:?}"; then
            [ -n "${OLD_DIR}" ] && echo "Error: rollback failed; previous ${BASE_NAME} preserved at ${OLD_DIR}." >&2
            return 0
        fi
    fi
    if [ -n "${OLD_DIR}" ] && { [ -e "${OLD_DIR}" ] || [ -L "${OLD_DIR}" ]; }; then
        if mv "${OLD_DIR}" "${SDK_DIR}/${BASE_NAME}"; then
            rmdir "${OLD_PARENT}" 2>/dev/null || true
        else
            echo "Error: rollback failed; previous ${BASE_NAME} preserved at ${OLD_DIR}." >&2
        fi
    fi
}

if ! mv "${TMP_DIR}/${BASE_NAME}" "${SDK_DIR}/${BASE_NAME}"; then
    restore_old_sdk
    echo "Error: failed to move extracted ${BASE_NAME} into place." >&2
    exit 1
fi

if ! mv "${TMP_DIR}/stamp" "${STAMP_FILE}"; then
    restore_old_sdk
    echo "Error: failed to write checksum stamp ${STAMP_FILE}." >&2
    exit 1
fi

if [ -n "${OLD_PARENT}" ]; then
    rm -rf "${OLD_PARENT}"
fi

echo "SDK setup complete at ${SDK_DIR}/${BASE_NAME}"
