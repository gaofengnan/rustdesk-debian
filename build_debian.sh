#!/bin/bash
# Builds the rustdesk .deb (RustDesk client) for one or all architectures by
# repackaging upstream's own Flutter .deb from its GitHub release.

rustdesk_VERSION=$1
BUILD_VERSION=$2
ARCH=${3:-amd64}  # Default to amd64 if no architecture specified

if [ -z "$rustdesk_VERSION" ] || [ -z "$BUILD_VERSION" ]; then
    echo "Usage: $0 <rustdesk_version> <build_version> [architecture]"
    echo "Example: $0 1.5.5 1 arm64"
    echo "Example: $0 1.5.5 1 all    # Build for all architectures"
    echo "Supported architectures: amd64, arm64, riscv64, all"
    exit 1
fi

# Runtime dependencies, measured on upstream's binaries (readelf -d NEEDED,
# dpkg-shlibdeps in bookworm) plus the libraries librustdesk.so dlopen()s
# (libxdo, VA-API, libXi, libX11-xcb, libxkbcommon-x11, libXcursor) and the
# GStreamer PipeWire plugin used for Wayland screen capture. procps provides
# the pkill in the service's ExecStop and the pgrep/w the service runs.
# amd64 and arm64 need glibc 2.34 (the bundled libdrmtap) and run on every
# suite. riscv64 is built on Ubuntu 24.04 (glibc 2.38, GCC 13 libstdc++) and
# links opus, libyuv and libsodium 23 dynamically, so the mirror excludes it
# from bookworm and jammy (too old) and from forky, sid and stonking (they
# ship libsodium26, no libsodium23).
COMMON_DEPENDS="libgcc-s1, libgtk-3-0t64 | libgtk-3-0, libglib2.0-0t64 | libglib2.0-0, libatk1.0-0t64 | libatk1.0-0, libcairo2, libcairo-gobject2, libpango-1.0-0, libpangocairo-1.0-0, libgdk-pixbuf-2.0-0 | libgdk-pixbuf2.0-0, libepoxy0, libfontconfig1, libwayland-client0, libx11-6, libx11-xcb1, libxcb1, libxcb-shm0, libxcb-randr0, libxfixes3, libxtst6, libxi6, libxcursor1, libxkbcommon0, libxkbcommon-x11-0, libdbus-1-3, libpulse0, libgstreamer1.0-0, libgstreamer-plugins-base1.0-0, gstreamer1.0-pipewire, zlib1g, libdrm2 (>= 2.4.101), libxdo3 | libxdo4, libva2, libva-drm2, libva-x11-2, procps"

# Function to map Debian architecture to upstream's .deb asset name
get_rustdesk_release() {
    local arch=$1
    case "$arch" in
        "amd64")   echo "rustdesk-${rustdesk_VERSION}-x86_64" ;;
        "arm64")   echo "rustdesk-${rustdesk_VERSION}-aarch64" ;;
        "riscv64") echo "rustdesk-${rustdesk_VERSION}-riscv64" ;;
        *)         echo "" ;;
    esac
}

get_rustdesk_depends() {
    local arch=$1
    case "$arch" in
        "riscv64")
            echo "libc6 (>= 2.38), libstdc++6 (>= 13), ${COMMON_DEPENDS}, libharfbuzz0b, libopus0, libyuv0, libsodium23"
            ;;
        *)
            echo "libc6 (>= 2.34), libstdc++6 (>= 5.2), ${COMMON_DEPENDS}"
            ;;
    esac
}

# Function to build for a specific architecture
build_architecture() {
    local build_arch=$1
    local rustdesk_release

    rustdesk_release=$(get_rustdesk_release "$build_arch")
    if [ -z "$rustdesk_release" ]; then
        echo "❌ Unsupported architecture: $build_arch"
        echo "Supported architectures: amd64, arm64, riscv64"
        return 1
    fi

    echo "Building for architecture: $build_arch using $rustdesk_release"

    # Clean up any previous builds for this architecture
    rm -rf "$rustdesk_release" || true
    rm -f "${rustdesk_release}.deb" || true

    # Download upstream's .deb for this architecture
    if ! wget -q "https://github.com/rustdesk/rustdesk/releases/download/${rustdesk_VERSION}/${rustdesk_release}.deb"; then
        echo "❌ Failed to download ${rustdesk_release}.deb (upstream uploads its .debs up to an hour after publishing)"
        return 1
    fi

    if [ "$(dpkg-deb -f "${rustdesk_release}.deb" Package)" != "rustdesk" ]; then
        echo "❌ ${rustdesk_release}.deb is not upstream's rustdesk package"
        return 1
    fi

    # Unpack only the payload; the control data and maintainer scripts are replaced by ours
    if ! dpkg-deb -x "${rustdesk_release}.deb" "$rustdesk_release"; then
        echo "❌ Failed to extract RustDesk .deb for $build_arch"
        return 1
    fi

    rm -f "${rustdesk_release}.deb"

    for f in usr/share/rustdesk/rustdesk usr/share/rustdesk/lib/librustdesk.so \
             usr/share/rustdesk/files/systemd/rustdesk.service \
             usr/share/applications/rustdesk.desktop; do
        if [ ! -f "$rustdesk_release/$f" ]; then
            echo "❌ Unexpected package layout: $rustdesk_release/$f not found"
            return 1
        fi
    done
    if [ -e "$rustdesk_release/usr/share/rustdesk/libsciter-gtk.so" ]; then
        echo "❌ $rustdesk_release bundles the proprietary Sciter library; refusing to package it"
        return 1
    fi

    # One package for every suite, versioned <ver>-<build>~gaofn: the ~ keeps
    # it below a distro's own build of the same version, and it still sorts
    # above upstream's own .deb (version <ver>, no revision).
    FULL_VERSION="$rustdesk_VERSION-${BUILD_VERSION}~gaofn_${build_arch}"
    echo "  Building $FULL_VERSION"

    if ! docker build . -t "rustdesk-$build_arch" \
        --build-arg rustdesk_VERSION="$rustdesk_VERSION" \
        --build-arg BUILD_VERSION="$BUILD_VERSION" \
        --build-arg FULL_VERSION="$FULL_VERSION" \
        --build-arg ARCH="$build_arch" \
        --build-arg RUSTDESK_RELEASE="$rustdesk_release" \
        --build-arg RUSTDESK_DEPENDS="$(get_rustdesk_depends "$build_arch")"; then
        echo "❌ Failed to build Docker image for $build_arch"
        return 1
    fi

    id="$(docker create "rustdesk-$build_arch")"
    if ! docker cp "$id:/rustdesk_$FULL_VERSION.deb" - > "./rustdesk_$FULL_VERSION.deb"; then
        echo "❌ Failed to extract .deb package for $build_arch"
        return 1
    fi
    docker rm "$id" >/dev/null || true

    if ! tar -xf "./rustdesk_$FULL_VERSION.deb"; then
        echo "❌ Failed to extract .deb contents for $build_arch"
        return 1
    fi

    # Clean up extracted directory
    rm -rf "$rustdesk_release" || true

    echo "✅ Successfully built for $build_arch"
    return 0
}

# Main build logic
if [ "$ARCH" = "all" ]; then
    echo "🚀 Building rustdesk $rustdesk_VERSION-$BUILD_VERSION for all supported architectures..."
    echo ""

    # Upstream publishes Flutter .debs for these three. Its armv7 .deb is the
    # legacy Sciter UI, which bundles the proprietary libsciter-gtk.so: not packaged.
    ARCHITECTURES=("amd64" "arm64" "riscv64")

    for build_arch in "${ARCHITECTURES[@]}"; do
        echo "==========================================="
        echo "Building for architecture: $build_arch"
        echo "==========================================="

        if ! build_architecture "$build_arch"; then
            echo "❌ Failed to build for $build_arch"
            exit 1
        fi

        echo ""
    done

    echo "🎉 All architectures built successfully!"
    echo "Generated packages:"
    ls -la rustdesk_*.deb
else
    # Build for single architecture
    if ! build_architecture "$ARCH"; then
        exit 1
    fi
fi
