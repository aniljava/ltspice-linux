#!/bin/bash
# =============================================================================
# Build script for LTspice AppImage (Wine + LTspice bundled)
# =============================================================================
# Prerequisites:
#   - Run this ON the Docker container (or a similar Debian/Ubuntu system)
#     where Wine and LTspice are already installed and working.
#   - Needs: wget, file, binutils (for strip), patchelf (optional)
#
# Usage:
#   chmod +x build.sh
#   ./build.sh
# =============================================================================

set -e

export APPDIR="$PWD/appdir"
export WINE_PREFIX="/opt/wine-stable"          # Adjust if your wine is elsewhere
export WINEPREFIX_SRC="/workspace/appdir/wineprefix"          # The configured wineprefix with LTspice
export ARCH="x86_64"
export WINEPREFIX="/workspace/appdir/wineprefix"
export WINEDEBUG="-all"
export WINEDLLOVERRIDES="winemenubuilder.exe=d"
export XDG_RUNTIME_DIR=/tmp/runtime-0

mkdir -p "$WINEPREFIX"
mkdir -p /tmp/runtime-0

wineboot --init
msiexec /i /tmp/LTspice64.msi /q





echo "============================================="
echo " Building LTspice AppImage"
echo "============================================="

# ─── 1. Clean & create AppDir skeleton ───────────────────────────────────────
# rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin"
mkdir -p "$APPDIR/usr/lib"
mkdir -p "$APPDIR/usr/share/applications"
mkdir -p "$APPDIR/usr/share/icons/hicolor/256x256/apps"
mkdir -p "$APPDIR/wineprefix"
mkdir -p "$APPDIR/wine"

# ─── 2. Copy Wine installation ──────────────────────────────────────────────
echo "[1/6] Copying Wine installation from $WINE_PREFIX ..."
cp -a "$WINE_PREFIX"/* "$APPDIR/wine/"

# ─── 3. Copy the configured Wine prefix (contains LTspice) ──────────────────
# echo "[2/6] Copying Wine prefix (with LTspice) from $WINEPREFIX_SRC ..."
# cp -a "$WINEPREFIX_SRC"/* "$APPDIR/wineprefix/"

# ─── 4. Bundle shared library dependencies ───────────────────────────────────
echo "[3/6] Bundling shared library dependencies ..."

# Collect library directories wine depends on
# We bundle the key 32-bit and 64-bit libs that Wine needs at runtime.
# This list covers the most common deps; adjust as needed.

LIB_DIRS="$APPDIR/usr/lib"
mkdir -p "$LIB_DIRS/x86_64-linux-gnu"
mkdir -p "$LIB_DIRS/i386-linux-gnu"

# Function: copy a library and its symlinks
copy_lib() {
    local src="$1"
    local dst_dir="$2"
    if [ -f "$src" ] || [ -L "$src" ]; then
        cp -aL "$src"* "$dst_dir/" 2>/dev/null || true
    fi
}

# Gather all .so files that Wine binaries link against
collect_deps() {
    local binary="$1"
    ldd "$binary" 2>/dev/null | grep "=> /" | awk '{print $3}' | sort -u
}

echo "    Scanning wine64 dependencies..."
for lib in $(collect_deps "$APPDIR/wine/bin/wine64" 2>/dev/null); do
    # Skip core system libs that should NOT be bundled (glibc, ld-linux, etc.)
    base=$(basename "$lib")
    case "$base" in
        libc.so*|libm.so*|libdl.so*|librt.so*|libpthread.so*|ld-linux*|libstdc++*) continue ;;
    esac
    cp -nL "$lib" "$APPDIR/usr/lib/x86_64-linux-gnu/" 2>/dev/null || true
done

echo "    Scanning wine (32-bit) dependencies..."
for lib in $(collect_deps "$APPDIR/wine/bin/wine" 2>/dev/null); do
    base=$(basename "$lib")
    case "$base" in
        libc.so*|libm.so*|libdl.so*|librt.so*|libpthread.so*|ld-linux*|libstdc++*) continue ;;
    esac
    # 32-bit libs typically live in i386 paths
    if echo "$lib" | grep -q "i386\|lib32\|x86"; then
        cp -nL "$lib" "$APPDIR/usr/lib/i386-linux-gnu/" 2>/dev/null || true
    else
        cp -nL "$lib" "$APPDIR/usr/lib/x86_64-linux-gnu/" 2>/dev/null || true
    fi
done

# Also grab critical multimedia / graphics libs Wine often needs
echo "    Copying additional common Wine dependencies..."
for pattern in \
    libfreetype libfontconfig libXrender libXrandr libXcursor libXfixes \
    libXi libXext libXcomposite libXdamage libXinerama libXxf86vm \
    libGL libEGL libvulkan libdrm \
    libasound libpulse libpulsecommon \
    libgnutls libp11-kit libnettle libhogweed libtasn1 libidn2 \
    libpng libjpeg libtiff libwebp \
    libz libexpat libxml2 libxslt libpcre2 \
    libdbus libglib libgio libgobject libgmodule \
    libudev libusb libcups \
    libmpg123 libopenal libldap liblber libsasl2 \
    libgmp libunwind libbrotli libffi libzstd liblzma \
    libxcb libXau libXdmcp; do

    # 64-bit
    for f in /usr/lib/x86_64-linux-gnu/${pattern}*; do
        [ -e "$f" ] && cp -nL "$f" "$APPDIR/usr/lib/x86_64-linux-gnu/" 2>/dev/null || true
    done
    # 32-bit
    for f in /usr/lib/i386-linux-gnu/${pattern}*; do
        [ -e "$f" ] && cp -nL "$f" "$APPDIR/usr/lib/i386-linux-gnu/" 2>/dev/null || true
    done
done

# ─── 5. Create the AppRun script ────────────────────────────────────────────
echo "[4/6] Creating AppRun entry point ..."

cat > "$APPDIR/AppRun" << 'APPRUN_EOF'
#!/bin/bash
# AppRun for LTspice AppImage
# This sets up the environment so the bundled Wine + LTspice works.

HERE="$(dirname "$(readlink -f "$0")")"

# --- Wine paths ---
export WINEDIR="$HERE/wine"
export PATH="$WINEDIR/bin:$PATH"

# --- Library paths ---
export LD_LIBRARY_PATH="$HERE/usr/lib/x86_64-linux-gnu:$HERE/usr/lib/i386-linux-gnu:$WINEDIR/lib/wine/x86_64-unix:$WINEDIR/lib/wine/i386-unix:${LD_LIBRARY_PATH:-}"

# --- Wine prefix ---
# Use a per-user copy so the AppImage stays read-only.
# On first run, copy the bundled prefix to ~/.local/share/ltspice-appimage/
USER_WINEPREFIX="${LTSPICE_WINEPREFIX:-$HOME/.local/share/ltspice-appimage/wineprefix}"

if [ ! -d "$USER_WINEPREFIX" ]; then
    echo "[LTspice AppImage] First run — copying Wine prefix to $USER_WINEPREFIX ..."
    mkdir -p "$(dirname "$USER_WINEPREFIX")"
    cp -a "$HERE/wineprefix" "$USER_WINEPREFIX"
    echo "[LTspice AppImage] Done."
fi

export WINEPREFIX="$USER_WINEPREFIX"

# --- Disable Mono/Gecko install prompts ---
export WINEDLLOVERRIDES="mscoree=d;mshtml=d"

# --- Launch LTspice ---
LTSPICE_EXE="$WINEPREFIX/drive_c/Program Files/ADI/LTspice/LTspice.exe"

if [ ! -f "$LTSPICE_EXE" ]; then
    echo "[ERROR] LTspice.exe not found at: $LTSPICE_EXE"
    echo "        You may need to reset the prefix: rm -rf $USER_WINEPREFIX"
    exit 1
fi

# Pass any CLI args (e.g., a .asc schematic file) to LTspice
exec "$WINEDIR/bin/wine" "$LTSPICE_EXE" "$@"
APPRUN_EOF

chmod +x "$APPDIR/AppRun"

# ─── 6. Desktop entry & icon ────────────────────────────────────────────────
echo "[5/6] Creating .desktop entry and icon ..."

cat > "$APPDIR/ltspice.desktop" << 'DESKTOP_EOF'
[Desktop Entry]
Type=Application
Name=LTspice
Comment=LTspice Circuit Simulator (via Wine)
Exec=AppRun %F
Icon=ltspice
Categories=Science;Electronics;Engineering;
MimeType=application/x-ltspice-schematic;
Terminal=false
DESKTOP_EOF

# Copy the desktop file into the standard location too
cp "$APPDIR/ltspice.desktop" "$APPDIR/usr/share/applications/"

# Try to extract an icon from the LTspice exe, or use a placeholder
LTSPICE_EXE_PATH="$APPDIR/wineprefix/drive_c/Program Files/ADI/LTspice/LTspice.exe"
if command -v wrestool &>/dev/null && [ -f "$LTSPICE_EXE_PATH" ]; then
    wrestool -x -t 14 "$LTSPICE_EXE_PATH" 2>/dev/null | \
        convert ico:- -resize 256x256 "$APPDIR/ltspice.png" 2>/dev/null || true
fi

# If no icon was extracted, create a simple placeholder
if [ ! -f "$APPDIR/ltspice.png" ]; then
    # Create a minimal 1x1 red PNG as placeholder (you should replace this)
    printf '\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x01\x00\x00\x00\x01\x00\x08\x02\x00\x00\x00\xd3\x10\xa6\x91\x00\x00\x00\x12IDATx\x9cc\xfc\x0f\x00\x00\x01\x01\x00\x05\x18\xd8N\x00\x00\x00\x00IEND\xaeB`\x82' \
        > "$APPDIR/ltspice.png" 2>/dev/null || touch "$APPDIR/ltspice.png"
    echo "    [WARN] Could not extract icon. Using placeholder. Replace ltspice.png manually."
fi

cp "$APPDIR/ltspice.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/ltspice.png"

# ─── 7. Download appimagetool & build ───────────────────────────────────────
echo "[6/6] Building AppImage ..."

APPIMAGETOOL="./appimagetool-x86_64.AppImage"
if [ ! -f "$APPIMAGETOOL" ]; then
    echo "    Downloading appimagetool ..."
    wget -q "https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage" \
        -O "$APPIMAGETOOL"
    chmod +x "$APPIMAGETOOL"
fi

# appimagetool may need FUSE; if not available, extract and run
if ! "$APPIMAGETOOL" --version &>/dev/null 2>&1; then
    echo "    FUSE not available, extracting appimagetool..."
    "$APPIMAGETOOL" --appimage-extract &>/dev/null
    APPIMAGETOOL="./squashfs-root/AppRun"
fi

ARCH=$ARCH "$APPIMAGETOOL" "$APPDIR" "LTspice-${ARCH}.AppImage"

echo ""
echo "============================================="
echo " SUCCESS: LTspice-${ARCH}.AppImage created!"
echo "============================================="
echo ""
echo "Usage:"
echo "  chmod +x LTspice-${ARCH}.AppImage"
echo "  ./LTspice-${ARCH}.AppImage"
echo ""
echo "To open a schematic:"
echo "  ./LTspice-${ARCH}.AppImage /path/to/circuit.asc"
echo ""
echo "The Wine prefix will be copied to:"
echo "  ~/.local/share/ltspice-appimage/wineprefix"
echo "on first launch. Delete that folder to reset."
echo ""