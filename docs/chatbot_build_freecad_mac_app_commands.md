# FreeCAD macOS Standalone App Commands

## Quick path

```sh
cd /Users/justin/Documents/GitHub/FreeCAD
```

```sh
brew install qt yaml-cpp pybind11 xerces-c vtk
```

```sh
./build-macos-app.sh
```

## Equivalent manual commands

```sh
cd /Users/justin/Documents/GitHub/FreeCAD
cmake -S /Users/justin/Documents/GitHub/FreeCAD -B /Users/justin/Documents/GitHub/FreeCAD/build -G Ninja \
  -DBUILD_GUI=ON \
  -DFREECAD_CREATE_MAC_APP=ON \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DCMAKE_PREFIX_PATH="$(brew --prefix qt@6 2>/dev/null || brew --prefix qt)"
```

```sh
cmake --build /Users/justin/Documents/GitHub/FreeCAD/build --parallel
```

```sh
cmake --install /Users/justin/Documents/GitHub/FreeCAD/build
```

The install step now creates:

```sh
/Users/justin/Documents/GitHub/FreeCAD/FreeCAD\ MacOS.app
```

The helper also leaves a compatibility symlink at:

```sh
/Users/justin/Documents/GitHub/FreeCAD/build/FreeCAD\ MacOS.app
```

## Troubleshooting installs

If configure fails on missing package config files, these are the first packages
to check:

```sh
brew info qt
brew info yaml-cpp
brew info pybind11
brew info xerces-c
brew info vtk
brew info icu4c@78
```

If the build still fails on `med.h` / `MEDFile` / SMESH-related configure
checks, use the existing Pixi build environment for compilation and then package
the result into `/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app`. That is the workflow that was verified
successfully on this machine.

## App verification

```sh
open '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app'
```

```sh
/usr/bin/defaults read '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/Info' CFBundleName
```

```sh
/usr/bin/defaults read '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/Info' CFBundleDisplayName
```

```sh
'/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/MacOS/FreeCADCmd' -v
```

```sh
cd /tmp && env -i HOME="$HOME" PATH="/usr/bin:/bin:/usr/sbin:/sbin" '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/MacOS/FreeCADCmd' -c "import numpy; print(numpy.__file__)"
```

```sh
otool -L '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/MacOS/FreeCAD'
```

```sh
find '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app' -type f \( -name "*.dylib" -o -name "*.so" -o -perm +111 \) -print0 | xargs -0 otool -L | rg 'pixi|conda'
```

## User profile paths

```sh
find "$HOME/Library/Application Support/FreeCAD MacOS" -maxdepth 3 | sed -n '1,80p'
```

```sh
find "$HOME/Library/Preferences/FreeCAD MacOS" -maxdepth 3 | sed -n '1,80p'
```

```sh
find "$HOME/Library/Caches/FreeCAD MacOS" -maxdepth 3 | sed -n '1,80p'
```

## Runtime warning debugging

If Report View shows repeated Spreadsheet color-picker warnings like:

- `qt.core.qobject.connect ... signal not found in QtColorPicker`
- `qt.core.qobject.connect ... signal not found in ColorPickerItem`
- `qt.core.qobject.connect ... signal not found in ColorPickerPopup`
- `qt.core.qobject.connect ... signal not found in ColorPickerButton`

rebuild and republish the Spreadsheet GUI library:

```sh
cd /Users/justin/Documents/GitHub/FreeCAD
pixi run cmake --build /Users/justin/Documents/GitHub/FreeCAD/build/debug --parallel --target SpreadsheetGui
cp /Users/justin/Documents/GitHub/FreeCAD/build/debug/Mod/Spreadsheet/SpreadsheetGui.so '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/lib/SpreadsheetGui.so'
codesign --force --sign - '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/lib/SpreadsheetGui.so'
codesign --deep --force --sign - '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app'
```

To trap the exact failing Qt warning with a backtrace:

```sh
/usr/bin/lldb --batch \
  -o 'settings set target.env-vars QT_FATAL_WARNINGS=1 QT_LOGGING_RULES=qt.qpa.fonts=false;qt.text.font.db=false' \
  -o 'run' \
  -k 'thread backtrace all' \
  -- '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/MacOS/FreeCAD'
```

Known harmless warnings:

```sh
qt.qpa.fonts ... missing font family "Sans"
```

```sh
Error: Failed to open library "/Library/Frameworks/3DconnexionNavlib.framework/3DconnexionNavlib"
```

## Optional signing

```sh
codesign --deep --force --options runtime --sign - '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app'
```

```sh
codesign --verify --deep --strict --verbose=2 '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app'
```
