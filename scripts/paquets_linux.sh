#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Paquets Linux .deb et .AppImage à partir de build/linux/x64/release/bundle (flutter build linux).
# Usage : scripts/paquets_linux.sh <version>   (outils : fpm, libfuse2 ou --appimage-extract)
set -euo pipefail
VERSION="${1:-1.0.0}"
VERSION="${VERSION#v}"
VERSION="${VERSION//-/_}"
BUNDLE=build/linux/x64/release/bundle
TMP="${RUNNER_TEMP:-$(mktemp -d)}"

STAGE="$TMP/linuxpkg"
mkdir -p "$STAGE/opt/t2decode" "$STAGE/usr/share/applications" "$STAGE/usr/bin"
cp -R "$BUNDLE"/* "$STAGE/opt/t2decode/"
cat > "$STAGE/usr/share/applications/t2decode.desktop" <<'EOF'
[Desktop Entry]
Name=T2DECODE
Comment=T2DECODE learning platform
Exec=/opt/t2decode/T2DECODE
Icon=/opt/t2decode/data/flutter_assets/assets/logo.png
Terminal=false
Type=Application
Categories=Education;Development;
EOF
cat > "$STAGE/usr/bin/t2decode" <<'EOF'
#!/usr/bin/env bash
exec /opt/t2decode/T2DECODE "$@"
EOF
chmod +x "$STAGE/usr/bin/t2decode"
fpm -s dir -t deb -n t2decode -v "$VERSION" --architecture amd64 \
  --description "T2DECODE learning platform" \
  --maintainer "T2DECODE <contact@tutodecode.org>" \
  -C "$STAGE" -p T2DECODE-Linux.deb .

curl -fsSL -o "$TMP/appimagetool" https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage
chmod +x "$TMP/appimagetool"
APPDIR="$TMP/AppDir"
mkdir -p "$APPDIR"
cp -R "$BUNDLE"/* "$APPDIR/"
cat > "$APPDIR/t2decode.desktop" <<'EOF'
[Desktop Entry]
Name=T2DECODE
Comment=T2DECODE learning platform
Exec=AppRun
Icon=t2decode
Terminal=false
Type=Application
Categories=Education;Development;
EOF
cp assets/logo.png "$APPDIR/t2decode.png"
ln -sf T2DECODE "$APPDIR/AppRun"
TOOL="$TMP/appimagetool"
if ! "$TOOL" --version >/dev/null 2>&1; then
  (cd "$TMP" && ./appimagetool --appimage-extract >/dev/null)
  TOOL="$TMP/squashfs-root/AppRun"
fi
ARCH=x86_64 "$TOOL" "$APPDIR" T2DECODE-Linux.AppImage
