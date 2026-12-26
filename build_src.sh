#!/bin/bash
set -euo pipefail

rustdesk_VERSION=$1
BUILD_VERSION=$2

if [ -z "$rustdesk_VERSION" ] || [ -z "$BUILD_VERSION" ]; then
    echo "Usage: $0 <rustdesk_version> <build_version>"
    echo "Example: $0 1.5.5 1"
    exit 1
fi

PACKAGE_NAME="rustdesk"
ORIG_TARBALL="${PACKAGE_NAME}_${rustdesk_VERSION}.orig.tar.gz"
BUILD_DIR="${PACKAGE_NAME}-${rustdesk_VERSION}"

echo "Creating the source package for rustdesk ${rustdesk_VERSION}-${BUILD_VERSION}..."

# A rebuild of an upstream version already released here (a +N build bump)
# must ship the very same orig tarball: the pool holds one per upstream
# version and reprepro refuses a different one. Reuse the earlier release's copy.
if [ ! -f "$ORIG_TARBALL" ]; then
    for ((b = BUILD_VERSION - 1; b >= 1; b--)); do
        if wget -q "https://github.com/gaofengnan/rustdesk-debian/releases/download/${rustdesk_VERSION}%2B${b}/${ORIG_TARBALL}" -O "$ORIG_TARBALL"; then
            echo "  Reusing $ORIG_TARBALL from release ${rustdesk_VERSION}+${b}"
            break
        fi
        rm -f "$ORIG_TARBALL"
    done
fi

# RustDesk is AGPL-3.0, so the orig tarball is the complete source at the tag.
# GitHub's tag archive leaves out the hbb_common git submodule, and upstream's
# release build also fetches libdrmtap (the library shipped in
# /usr/lib/rustdesk) at a commit pinned in build.py. Both are added at the
# paths upstream's build uses: libs/hbb_common and third_party/libdrmtap.
# git archive stamps every file with the commit time, so the tarball is
# reproducible.
if [ ! -f "$ORIG_TARBALL" ]; then
    echo "Assembling upstream source from git..."
    SRC_TMP=$(mktemp -d)
    trap 'rm -rf "$SRC_TMP"' EXIT
    git clone -q --depth 1 --branch "${rustdesk_VERSION}" https://github.com/rustdesk/rustdesk.git "$SRC_TMP/rustdesk"
    git -C "$SRC_TMP/rustdesk" submodule -q update --init --depth 1 libs/hbb_common \
        || git -C "$SRC_TMP/rustdesk" submodule -q update --init libs/hbb_common

    DRMTAP_SHA=$(sed -n "s/^LIBDRMTAP_SHA_PINNED = '\([0-9a-f]\{40\}\)'$/\1/p" "$SRC_TMP/rustdesk/build.py")
    DRMTAP_REPO=$(sed -n "s/^LIBDRMTAP_REPO_PINNED = '\(https:\/\/github.com\/[^']*\)'$/\1/p" "$SRC_TMP/rustdesk/build.py")
    if [ -z "$DRMTAP_SHA" ] || [ -z "$DRMTAP_REPO" ]; then
        echo "❌ Could not read the libdrmtap pin (LIBDRMTAP_REPO_PINNED / LIBDRMTAP_SHA_PINNED) from build.py"
        exit 1
    fi
    echo "  libdrmtap: ${DRMTAP_REPO} @ ${DRMTAP_SHA}"
    git init -q "$SRC_TMP/libdrmtap"
    git -C "$SRC_TMP/libdrmtap" fetch -q --depth 1 "$DRMTAP_REPO" "$DRMTAP_SHA"

    git -C "$SRC_TMP/rustdesk" archive --format=tar --prefix="${BUILD_DIR}/" HEAD > "$SRC_TMP/all.tar"
    git -C "$SRC_TMP/rustdesk/libs/hbb_common" archive --format=tar \
        --prefix="${BUILD_DIR}/libs/hbb_common/" HEAD > "$SRC_TMP/hbb.tar"
    git -C "$SRC_TMP/libdrmtap" archive --format=tar \
        --prefix="${BUILD_DIR}/third_party/libdrmtap/" FETCH_HEAD > "$SRC_TMP/drmtap.tar"
    # One archive per --concatenate: GNU tar appends only the first of several
    tar --concatenate -f "$SRC_TMP/all.tar" "$SRC_TMP/hbb.tar"
    tar --concatenate -f "$SRC_TMP/all.tar" "$SRC_TMP/drmtap.tar"
    gzip -n -9 < "$SRC_TMP/all.tar" > "$ORIG_TARBALL"
    tar -tzf "$ORIG_TARBALL" "${BUILD_DIR}/libs/hbb_common/Cargo.toml" "${BUILD_DIR}/third_party/libdrmtap/LICENSE" >/dev/null
    echo "  Created $ORIG_TARBALL"
else
    echo "  Using existing $ORIG_TARBALL"
fi

build_source_package() {
    local FULL_VERSION="${rustdesk_VERSION}-${BUILD_VERSION}~gaofn"

    echo "  Building source package ${FULL_VERSION}..."

    # Clean and recreate build directory from orig tarball
    rm -rf "$BUILD_DIR"
    tar -xf "$ORIG_TARBALL"

    # Copy Debian packaging directory
    cp -r debian "$BUILD_DIR/"

    # Generate the changelog (overwrites placeholder)
    cat > "$BUILD_DIR/debian/changelog" << EOF2
rustdesk (${FULL_VERSION}) stable; urgency=medium

  * New upstream release ${rustdesk_VERSION}.

 -- Fengnan Gao <gao.fengnan@gmail.com>  $(date -R)
EOF2

    # Build source package (.dsc + .debian.tar.xz); reuses existing .orig.tar.gz
    dpkg-source -b "$BUILD_DIR"

    rm -rf "$BUILD_DIR"
    echo "    ${FULL_VERSION}"
}

echo ""
# One source package for every suite, as with the binaries (see build_debian.sh).
build_source_package

echo ""
echo "Source packages created successfully!"
echo ""
echo "Generated files:"
ls -la "${PACKAGE_NAME}_"*.dsc "${PACKAGE_NAME}_"*.orig.tar.gz "${PACKAGE_NAME}_"*.debian.tar.xz 2>/dev/null || true
