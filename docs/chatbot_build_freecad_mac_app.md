# FreeCAD macOS Standalone App Build Notes

You are working in the `FreeCAD` source tree on macOS.

Your goal is to turn a local source build into a standalone `FreeCAD MacOS.app` that:

1. launches by double-clicking in Finder
2. does not require `pixi` at runtime
3. bundles Qt, Python, and third-party dylibs inside the app
4. works with local source modifications and add-ons

## Project assumptions

- Project root: `/Users/justin/Documents/GitHub/FreeCAD`
- Platform: macOS
- Build system: CMake + Ninja
- Qt: Homebrew-installed Qt 6
- Primary output: `FreeCAD MacOS.app` in the repo root

## Supported standalone bundle flow

The repo now includes a helper script:

- `/Users/justin/Documents/GitHub/FreeCAD/build-macos-app.sh`

That script drives:

1. CMake configure with `FREECAD_CREATE_MAC_APP=ON`
2. normal CMake build
3. `cmake --install`, which creates a bundle that the helper script publishes as `FreeCAD MacOS.app` in the repo root
4. `macdeployqt` during install
5. the existing relocatability pass in:
   - `src/Tools/MakeMacBundleRelocatable.py`
6. post-install bundle fixups for:
   - bundle-relative `rpath` entries
   - Qt plugin copies into `Contents/PlugIns`
   - compatibility symlinks for versioned dylib install names
   - OpenBLAS / CBLAS / LAPACK runtime aliases used by bundled NumPy
   - ad-hoc signing of the final app bundle

Use:

```sh
cd /Users/justin/Documents/GitHub/FreeCAD
./build-macos-app.sh
```

## Verified local workflow

On this machine, the fully working standalone bundle was produced from the
existing Pixi build tree and then packaged into:

- `/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app`

That means:

- Pixi is still useful for compile-time dependencies
- the finished app bundle does not require Pixi at runtime

The runtime verification that passed was:

```sh
env -i HOME="$HOME" PATH="/usr/bin:/bin:/usr/sbin:/sbin" '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/MacOS/FreeCADCmd' -v
```

And the bundled Python runtime was verified with:

```sh
cd /tmp
env -i HOME="$HOME" PATH="/usr/bin:/bin:/usr/sbin:/sbin" '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/MacOS/FreeCADCmd' -c "import numpy; print(numpy.__file__)"
```

## Expected result

After a successful run, the main deliverable is:

- `/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app`

Important bundle contents:

- `Contents/MacOS/FreeCAD`
- `Contents/MacOS/FreeCADCmd`
- `Contents/Frameworks`
- `Contents/Resources`
- `Contents/PlugIns`
- `Contents/lib`
- `Contents/lib/pythonX.Y`

Expected app metadata:

- the macOS menu bar name should appear as `FreeCAD MacOS`
- `CFBundleName` and `CFBundleDisplayName` should both be `FreeCAD MacOS`

## Important repo-specific macOS behavior

Standalone app creation is now integrated into the CMake install flow on macOS:

- `FREECAD_CREATE_MAC_APP` defaults to `ON`
- the default install prefix becomes the build directory when creating the app
- `cmake --install` assembles the bundle in the build tree
- `build-macos-app.sh` then moves the finished app to `/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app`
- a compatibility symlink is left behind at `build/FreeCAD MacOS.app`

Key implementation files:

- `cMake/FreeCAD_Helpers/InitializeFreeCADBuildOptions.cmake`
- `src/MacAppBundle/CMakeLists.txt`
- `src/Main/CMakeLists.txt`
- `src/App/CMakeLists.txt`
- `src/Gui/CMakeLists.txt`

## Python and runtime path behavior

The app should prefer bundled Python over any active shell environment.

The macOS launchers now:

- detect when they are running inside an app bundle
- set `PYTHONHOME` to `FreeCAD MacOS.app/Contents`
- set `PYTHONPATH` to bundled Python and FreeCAD module locations
- set `DYLD_LIBRARY_PATH` to the bundle's `Frameworks` and `lib` directories

This is implemented in:

- `src/Main/MainGui.cpp`
- `src/Main/MainCmd.cpp`

The bundle metadata used for the macOS app name is stored in:

- `src/MacAppBundle/FreeCAD.app/Contents/Info.plist`

and the install-time macOS plist fixups are applied in:

- `cMake/FreeCAD_Helpers/InitializeFreeCADBuildOptions.cmake`

## User profile locations

The standalone app now uses a dedicated macOS profile namespace so it does not
share settings or add-ons with the normal `FreeCAD` profile.

On this machine, the active paths are:

- app data, macros, add-ons, logs:
  - `/Users/justin/Library/Application Support/FreeCAD MacOS`
- preferences:
  - `/Users/justin/Library/Preferences/FreeCAD MacOS/user.cfg`
  - `/Users/justin/Library/Preferences/FreeCAD MacOS/system.cfg`
- cache/temp:
  - `/Users/justin/Library/Caches/FreeCAD MacOS`

FreeCAD reports the user app-data directory as:

- `/Users/justin/Library/Application Support/FreeCAD MacOS/`

The standalone macOS launcher explicitly sets:

- `FREECAD_USER_HOME=/Users/justin/Library/Preferences/FreeCAD MacOS`
- `FREECAD_USER_DATA=/Users/justin/Library/Application Support/FreeCAD MacOS`
- `FREECAD_USER_TEMP=/Users/justin/Library/Caches/FreeCAD MacOS`

so this branded app does not create or use a `v1-2` subfolder.

## Splash and startup branding

The branded app uses `FreeCAD MacOS` as the app name while still reusing the
normal FreeCAD splash artwork.

The macOS customization currently does this:

- suppresses the red development warning box on the splash for `FreeCAD MacOS`
- avoids drawing the full app name over the existing `FreeCAD` logo
- draws a smaller `MacOS` subtitle under the built-in `FreeCAD` wordmark instead

This behavior is implemented in:

- `src/Gui/SplashScreen.cpp`

## Workbench warning fixes

Two runtime warning fixes are part of this custom branch:

1. Assembly workbench command registration
   - `src/Mod/Assembly/InitGui.py` now imports `AssemblyGui` before building the menu and toolbars
   - this prevents `Assembly_SelectJointsOfComponent` / `Assembly_LinkSelectLinked` from showing up as unknown commands at startup

2. Spreadsheet color-picker warning cleanup
   - repeated `qt.core.qobject.connect ... signal not found in QtColorPicker / ColorPickerItem / ColorPickerPopup / ColorPickerButton` warnings were traced to the Spreadsheet color picker setup
   - the patched files are:
     - `src/Mod/Spreadsheet/Gui/qtcolorpicker.cpp`
     - `src/Mod/Spreadsheet/Gui/Workbench.cpp`
   - `lldb` with `QT_FATAL_WARNINGS=1` was used to capture the real call sites before patching

## What this replaces

Older local instructions in this repo described a Finder wrapper app in:

- `dist/FreeCAD Local.app`

that launched the Pixi build. That wrapper approach is no longer the preferred
developer workflow for packaging a local app bundle. The supported path is now a
standalone `/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app` published by the helper script.

## Verification checklist

You are done only when all of the following are true:

1. `./build-macos-app.sh` succeeds
2. `FreeCAD MacOS.app` exists at the repo root
3. Finder can open `FreeCAD MacOS.app`
4. `FreeCAD MacOS.app/Contents/MacOS/FreeCADCmd -v` succeeds
5. the macOS menu bar name appears as `FreeCAD MacOS`, not a placeholder
6. `otool -L` on the app binaries does not show Pixi runtime paths
7. bundled Python imports work, including `numpy`
8. the app still loads local FreeCAD add-ons from the normal user profile

## Manual validation commands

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
otool -L '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app/Contents/MacOS/FreeCAD'
```

```sh
find '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app' -type f \( -name "*.dylib" -o -name "*.so" -o -perm +111 \) -print0 | xargs -0 otool -L | rg 'pixi|conda'
```

```sh
find "$HOME/Library/Application Support/FreeCAD MacOS" -maxdepth 3 | sed -n '1,80p'
```

```sh
find "$HOME/Library/Preferences/FreeCAD MacOS" -maxdepth 3 | sed -n '1,80p'
```

## Optional signing

For local ad-hoc signing:

```sh
codesign --deep --force --options runtime --sign - '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app'
```

Verify:

```sh
codesign --verify --deep --strict --verbose=2 '/Users/justin/Documents/GitHub/FreeCAD/FreeCAD MacOS.app'
```

## Troubleshooting

If `./build-macos-app.sh` fails during CMake configure, the most common cause is
missing Homebrew dependencies rather than a problem in the app bundle logic.

Known missing packages we hit while validating this workflow:

- `qt`
- `yaml-cpp`
- `pybind11`
- `xerces-c`
- `vtk`

Useful install command:

```sh
brew install qt yaml-cpp pybind11 xerces-c vtk
```

If CMake still cannot find Homebrew libraries, make sure the Homebrew prefix is
included in `CMAKE_PREFIX_PATH`. The helper script already does this for:

- the Qt prefix
- the main Homebrew prefix
- `icu4c@78` when installed

Typical configure-time errors you may see:
