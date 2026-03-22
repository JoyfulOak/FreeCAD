#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
BUILD_TYPE="${BUILD_TYPE:-RelWithDebInfo}"
APP_NAME="${APP_NAME:-FreeCAD MacOS}"
APP_OUTPUT_DIR="${APP_OUTPUT_DIR:-$ROOT_DIR}"
BREW_PREFIX="$(brew --prefix)"
QT_PREFIX="$(brew --prefix qt@6 2>/dev/null || brew --prefix qt)"
ICU_PREFIX="$(brew --prefix icu4c@78 2>/dev/null || true)"
GENERATOR="${CMAKE_GENERATOR:-Ninja}"
PIXI_PREFIX="${PIXI_PREFIX:-$ROOT_DIR/.pixi/envs/default}"

PREFIX_PATH="$QT_PREFIX;$BREW_PREFIX"
if [[ -n "$ICU_PREFIX" ]]; then
  PREFIX_PATH="$PREFIX_PATH;$ICU_PREFIX"
fi

cmake -S "$ROOT_DIR" -B "$BUILD_DIR" -G "$GENERATOR" \
  -DBUILD_GUI=ON \
  -DFREECAD_CREATE_MAC_APP=ON \
  -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
  -DCMAKE_PREFIX_PATH="$PREFIX_PATH" \
  "${@}"

cmake --build "$BUILD_DIR" --parallel
cmake --install "$BUILD_DIR"

APP_BUILD_PATH="$BUILD_DIR/$APP_NAME.app"
if [[ ! -d "$APP_BUILD_PATH" ]]; then
  echo "Expected app bundle at $APP_BUILD_PATH but it was not created." >&2
  exit 1
fi

APP_PATH="$APP_BUILD_PATH"

LIB_DIR="$APP_PATH/Contents/lib"
PLUGINS_DIR="$APP_PATH/Contents/PlugIns"

remove_stale_rpaths() {
  local file="$1"
  local rpath
  while IFS= read -r rpath; do
    case "$rpath" in
      "$PIXI_PREFIX"/*|"$BUILD_DIR"/debug/*)
        install_name_tool -delete_rpath "$rpath" "$file" 2>/dev/null || true
        ;;
    esac
  done < <(
    otool -l "$file" | awk '
      $1 == "cmd" && $2 == "LC_RPATH" { in_rpath=1; next }
      in_rpath && $1 == "path" { print $2; in_rpath=0 }
    '
  )
}

fix_exec_rpaths() {
  local file="$1"
  remove_stale_rpaths "$file"
  install_name_tool -add_rpath @executable_path/../lib "$file" 2>/dev/null || true
  install_name_tool -add_rpath @executable_path/../Frameworks "$file" 2>/dev/null || true
}

fix_dylib_rpaths() {
  local file="$1"
  remove_stale_rpaths "$file"
  install_name_tool -add_rpath @loader_path "$file" 2>/dev/null || true
  install_name_tool -add_rpath @loader_path/../lib "$file" 2>/dev/null || true
  install_name_tool -add_rpath @loader_path/../Frameworks "$file" 2>/dev/null || true
}

create_install_name_symlinks() {
  while IFS= read -r -d '' file; do
    local install_name base_name file_name
    install_name="$(otool -D "$file" 2>/dev/null | tail -n +2 | head -n1 || true)"
    [[ -n "$install_name" ]] || continue
    base_name="$(basename "$install_name")"
    file_name="$(basename "$file")"
    if [[ "$base_name" != "$file_name" && ! -e "$LIB_DIR/$base_name" ]]; then
      ln -s "$file_name" "$LIB_DIR/$base_name"
    fi
  done < <(find "$LIB_DIR" -maxdepth 1 -type f -name '*.dylib' -print0)
}

copy_qt_plugins() {
  local subdir
  for subdir in imageformats styles iconengines; do
    [[ -d "$LIB_DIR/qtplugins/$subdir" ]] || continue
    mkdir -p "$PLUGINS_DIR/$subdir"
    find "$LIB_DIR/qtplugins/$subdir" -maxdepth 1 -type f -name '*.dylib' \
      -exec cp -f {} "$PLUGINS_DIR/$subdir/" \;
  done
}

remove_conflicting_framework_copies() {
  rm -f "$APP_PATH/Contents/Frameworks/libFreeCADGui.dylib"
}

copy_blas_runtime() {
  [[ -d "$PIXI_PREFIX/lib" ]] || return 0

  local pattern
  for pattern in 'libblas*.dylib' 'libcblas*.dylib' 'liblapack*.dylib' 'libopenblas*.dylib'; do
    find "$PIXI_PREFIX/lib" -maxdepth 1 -type f -name "$pattern" -exec cp -n {} "$LIB_DIR/" \;
  done

  if [[ -f "$LIB_DIR/libopenblas.0.dylib" ]]; then
    local link_name
    for link_name in \
      libblas.3.dylib libblas.dylib \
      libcblas.3.dylib libcblas.dylib \
      liblapack.3.dylib liblapack.dylib \
      liblapacke.3.dylib liblapacke.dylib \
      libopenblas_armv8p-r0.3.30.dylib \
      libopenblas_vortexp-r0.3.30.dylib \
      libopenblasp-r0.3.30.dylib; do
      [[ -e "$LIB_DIR/$link_name" ]] || ln -s libopenblas.0.dylib "$LIB_DIR/$link_name"
    done
  fi
}

codesign_bundle() {
  while IFS= read -r -d '' file; do
    codesign --force --sign - "$file"
  done < <(find "$APP_PATH/Contents" -type f \( -path '*/MacOS/*' -o -name '*.dylib' -o -name '*.so' \) -print0)
  codesign --force --sign - "$APP_PATH"
}

fix_exec_rpaths "$APP_PATH/Contents/MacOS/FreeCAD"
fix_exec_rpaths "$APP_PATH/Contents/MacOS/FreeCADCmd"

while IFS= read -r -d '' file; do
  fix_dylib_rpaths "$file"
done < <(find "$APP_PATH/Contents" -type f \( -name '*.dylib' -o -name '*.so' \) -print0)

create_install_name_symlinks
copy_blas_runtime
copy_qt_plugins
remove_conflicting_framework_copies
codesign_bundle

FINAL_APP_PATH="$APP_OUTPUT_DIR/$APP_NAME.app"
if [[ "$FINAL_APP_PATH" != "$APP_BUILD_PATH" ]]; then
  if [[ -e "$FINAL_APP_PATH" && ! -L "$FINAL_APP_PATH" ]]; then
    mv "$FINAL_APP_PATH" "${FINAL_APP_PATH}.previous"
  fi

  mv "$APP_BUILD_PATH" "$FINAL_APP_PATH"

  if [[ -L "$APP_BUILD_PATH" ]]; then
    rm "$APP_BUILD_PATH"
  fi

  if [[ ! -e "$APP_BUILD_PATH" ]]; then
    ln -s "../$APP_NAME.app" "$APP_BUILD_PATH"
  fi

  APP_PATH="$FINAL_APP_PATH"
fi

echo "Standalone app bundle ready at: $APP_PATH"
echo "Qt tools resolved from: $QT_PREFIX"
