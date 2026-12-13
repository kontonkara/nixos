{
  lib,
  stdenv,
  autoPatchelfHook,
  copyDesktopItems,
  electron,
  fetchFromGitHub,
  fetchPnpmDeps,
  jq,
  makeDesktopItem,
  makeWrapper,
  nodejs_22,
  pkg-config,
  pnpm_11,
  pnpmConfigHook,
  libGL,
  libgcc,
  libnotify,
  libpulseaudio,
  libsecret,
  libx11,
  libxext,
  libxfixes,
  libxrandr,
  libxscrnsaver,
  libxtst,
  pciutils,
  pipewire,
  systemd,
  vips,
  vulkan-loader,
  wayland,
  wayland-protocols,
  wayland-scanner,
  xdg-utils,
  xwininfo,
}:

let
  pname = "wfhelper";
  version = "2.1.1-unstable-2026-12-13";

  src = fetchFromGitHub {
    owner = "kontonkara";
    repo = "WFHelper";
    rev = "959814fb44e1ba901c75815813b23afa1e8cb8f3";
    hash = "sha256-m74hnLr/3Q+M/OcKcUDxADy6kq+KbRajMDrl1mHO6L4=";
  };

  dlopenLibraries = [
    libGL
    libnotify
    libpulseaudio
    libsecret
    libx11
    libxext
    libxfixes
    libxrandr
    libxscrnsaver
    libxtst
    pciutils
    pipewire
    systemd
    vulkan-loader
    wayland
  ];
in
stdenv.mkDerivation {
  inherit pname version src;

  pnpmDeps = fetchPnpmDeps {
    inherit pname version src;
    pnpm = pnpm_11;
    fetcherVersion = 5;
    hash = "sha256-0kzOQYKqpPMLcIrgMHhLRQ6YHMXmPtdvKy768wRj9CA=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    copyDesktopItems
    jq
    makeWrapper
    nodejs_22
    pkg-config
    pnpm_11
    pnpmConfigHook
    wayland-scanner
  ];

  buildInputs = [
    libgcc.lib
    stdenv.cc.cc.lib
    vips
    wayland
    wayland-protocols
  ];

  runtimeDependencies = map lib.getLib dlopenLibraries;

  env = {
    ELECTRON_SKIP_BINARY_DOWNLOAD = "1";
    ONNXRUNTIME_NODE_INSTALL = "skip";
  };

  dontStrip = true;

  desktopItems = [
    (makeDesktopItem {
      name = "wfhelper";
      desktopName = "WFHelper";
      comment = "Warframe companion: inventory, foundry, relic and riven scanning, market orders";
      exec = "wfhelper %U";
      icon = "wfhelper";
      startupWMClass = "wfhelper";
      categories = [
        "Game"
        "Utility"
      ];
    })
  ];

  buildPhase = ''
    runHook preBuild

    # Set package version and productName so Electron keeps userData at
    # ~/.config/WFHelper and WFM requests send the actual version.
    jq --arg v "${version}" '.version = $v | .productName = "WFHelper"' package.json > package.json.tmp
    mv package.json.tmp package.json

    pnpm run verify:onnx-models
    pnpm run build
    node scripts/build-layer-shell.mjs --require

    # Drop devDependencies before copying node_modules into the runtime tree.
    pnpm prune --prod --ignore-scripts

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    appdir="$out/libexec/wfhelper"
    mkdir -p "$appdir/native/layer-shell/build" "$appdir/resources" "$appdir/src/data" "$out/bin"

    cp -r .electron-build "$appdir/.electron-build"
    find "$appdir/.electron-build" -name '*.map' -delete

    cp -r renderer "$appdir/renderer"
    find "$appdir/renderer" -name '*.map' -delete

    cp -r assets "$appdir/assets"
    cp -r resources/riven-ocr "$appdir/resources/riven-ocr"
    cp -r src/data/itemNames "$appdir/src/data/itemNames"
    cp src/data/dojoResearch.json "$appdir/src/data/dojoResearch.json"
    cp native/layer-shell/build/layershell.node "$appdir/native/layer-shell/build/layershell.node"
    cp package.json "$appdir/package.json"
    cp -r node_modules "$appdir/node_modules"
    rm -rf "$appdir/node_modules/.bin"

    # Drop prebuilds for other platforms/architectures so autoPatchelfHook
    # only inspects x86_64-linux binaries.
    if [ -d "$appdir/node_modules/koffi/build/koffi" ]; then
      find "$appdir/node_modules/koffi/build/koffi" \
        -mindepth 1 -maxdepth 1 ! -name linux_x64 -exec rm -rf {} +
    fi
    if [ -d "$appdir/node_modules/onnxruntime-node/bin/napi-v6" ]; then
      find "$appdir/node_modules/onnxruntime-node/bin/napi-v6" \
        -mindepth 1 -maxdepth 1 ! -name linux -exec rm -rf {} +
      find "$appdir/node_modules/onnxruntime-node/bin/napi-v6/linux" \
        -mindepth 1 -maxdepth 1 ! -name x64 -exec rm -rf {} +
      rm -f "$appdir/node_modules/onnxruntime-node/bin/napi-v6/linux/x64/libonnxruntime_providers_cuda.so" \
            "$appdir/node_modules/onnxruntime-node/bin/napi-v6/linux/x64/libonnxruntime_providers_tensorrt.so"
    fi
    rm -rf "$appdir/node_modules/@napi-rs"

    # sharp's bundled libvips-cpp statically links its own GLib, which collides
    # with Electron's system libglib-2.0.so.0 and deadlocks on load. Use
    # nixpkgs' libvips-cpp so sharp and Electron share one GLib.
    rm -f "$appdir/node_modules/@img/sharp-libvips-linux-x64/lib"/libvips-cpp.so.*
    for node_bin in "$appdir/node_modules/@img/sharp-linux-x64/lib"/sharp-linux-x64-*.node; do
      [ -f "$node_bin" ] || continue
      needed_vips=$(patchelf --print-needed "$node_bin" | grep '^libvips-cpp\.so\.' || true)
      if [ -n "$needed_vips" ]; then
        patchelf --replace-needed "$needed_vips" libvips-cpp.so.42 "$node_bin"
      fi
    done

    # Trim unused @wfcd/items files matching package.json build.files.
    rm -rf "$appdir/node_modules/@wfcd/items/data/json/i18n" \
           "$appdir/node_modules/@wfcd/items/data/json/i18n.json"
    for unused in Enemy Glyphs Node Quests Railjack SentinelWeapons Sigils Skins; do
      rm -f "$appdir/node_modules/@wfcd/items/data/json/$unused.json"
    done

    # Non-standard 974x974 icon also goes into pixmaps so launchers without
    # custom hicolor size matching still pick it up.
    install -Dm644 assets/logo.png "$out/share/icons/hicolor/974x974/apps/wfhelper.png"
    install -Dm644 assets/logo.png "$out/share/pixmaps/wfhelper.png"

    makeWrapper ${lib.getExe electron} "$out/bin/wfhelper" \
      --add-flags "$appdir" \
      --prefix PATH : ${
        lib.makeBinPath [
          xdg-utils
          xwininfo
        ]
      } \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath dlopenLibraries}

    runHook postInstall
  '';

  preFixup = ''
    addAutoPatchelfSearchPath "$out/libexec/wfhelper/node_modules/onnxruntime-node/bin/napi-v6/linux/x64"
    addAutoPatchelfSearchPath "${lib.getLib vips}/lib"
  '';

  meta = {
    description = "Unofficial Warframe companion app with inventory, market and overlay support";
    homepage = "https://github.com/kontonkara/WFHelper";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "wfhelper";
  };
}
