{ config, lib, pkgs, username, ... }:

let
  cfg = config.modules.programs.wfhelper;

  hmConfig = config.home-manager.users.${username};
  wfhelperUnwrapped = pkgs.callPackage ../../../pkgs/wfhelper { };

  # Keep Electron on the integrated GPU so launching WFHelper does not pull
  # the discrete NVIDIA GPU out of D3cold (global VK_LOADER_DRIVERS_DISABLE
  # already hides the NVIDIA Vulkan ICD), and skip the XWayland re-exec dance
  # on niri where layershell.node handles overlays and screen copy natively.
  wrapperArgs =
    [
      "--set"
      "__NV_PRIME_RENDER_OFFLOAD"
      "0"
      "--set-default"
      "WFHELPER_ENABLE_GPU"
      "1"
    ]
    ++ lib.optionals config.hardware.nvidia.prime.offload.enable [
      "--set"
      "__EGL_VENDOR_LIBRARY_FILENAMES"
      "/run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json"
    ]
    ++ lib.optionals config.modules.home.niri.enable [
      "--set-default"
      "WFHELPER_NATIVE_WAYLAND"
      "1"
    ]
    ++ lib.optionals (cfg.language != null) [
      "--set-default"
      "LANGUAGE"
      cfg.language
      "--add-flags"
      "--lang=${cfg.language}"
    ]
    ++ lib.optionals cfg.bottles.enable [
      "--run"
      ''export WFHELPER_PROTON_LOG="''${WFHELPER_PROTON_LOG:-''${XDG_STATE_HOME:-$HOME/.local/state}/wfhelper/warframe-debug.log}"''
    ];

  wfhelper = pkgs.symlinkJoin {
    name = "wfhelper-${wfhelperUnwrapped.version}";
    paths = [ wfhelperUnwrapped ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm $out/bin/wfhelper
      makeWrapper ${lib.getExe wfhelperUnwrapped} $out/bin/wfhelper ${lib.escapeShellArgs wrapperArgs}
    '';
    inherit (wfhelperUnwrapped) meta;
  };

  pythonWithYaml = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);

  bottlesPkg = pkgs.bottles.override { removeWarningPopup = true; };

  # Bottles invokes Proton's wine binary directly rather than the steam proton
  # script, so PROTON_LOG=1 is ignored and WFHelper falls back to buffered
  # EE.log polling (10-16s lag). Launching through this wrapper redirects Wine's
  # OutputDebugString stream into the log file WFHelper tails in real time.
  warframeLauncher = pkgs.writeShellApplication {
    name = "warframe";
    runtimeInputs = [
      bottlesPkg
      pkgs.coreutils
    ];
    text = ''
      bottle=${lib.escapeShellArg cfg.bottles.bottleName}
      bottles_root="''${XDG_DATA_HOME:-$HOME/.local/share}/bottles/bottles/$bottle"
      launcher="$bottles_root/drive_c/users/steamuser/AppData/Local/Warframe/Downloaded/Public/Tools/Launcher.exe"
      if [ ! -f "$launcher" ]; then
        echo "warframe: Launcher.exe not found at $launcher" >&2
        exit 1
      fi
      log_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/wfhelper"
      mkdir -p "$log_dir"
      log_file="$log_dir/warframe-debug.log"
      : > "$log_file"
      # Clear the session Vulkan filter so the game sees the RTX.
      unset VK_LOADER_DRIVERS_DISABLE
      exec bottles-cli run -b "$bottle" -e "$launcher" "$@" 2>>"$log_file"
    '';
  };

  warframeDesktopItem = pkgs.makeDesktopItem {
    name = "warframe";
    desktopName = "Warframe";
    comment = "Launch Warframe via Bottles with real-time WFHelper debug logging";
    exec = "warframe";
    icon = "applications-games";
    categories = [ "Game" ];
  };

  patchBottleYml = pkgs.writeText "patch-bottles-winedebug.py" ''
    import os
    import sys
    from pathlib import Path
    import yaml

    path = Path(sys.argv[1])
    if not path.is_file():
        sys.exit(0)

    data = yaml.safe_load(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        sys.exit(0)

    envs = data.setdefault("Environment_Variables", {})
    if not isinstance(envs, dict):
        sys.exit(0)

    desired = {
        "WINEDEBUG": "-all,warn+seh,+debugstr",
        "VK_LOADER_DRIVERS_DISABLE": "",
    }
    if all(envs.get(k) == v for k, v in desired.items()):
        sys.exit(0)

    envs.update(desired)
    tmp = path.with_suffix(".yml.tmp")
    tmp.write_text(yaml.safe_dump(data, sort_keys=False, allow_unicode=True), encoding="utf-8")
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)
  '';

  # Merged into ~/.config/WFHelper/overlay-settings.json on switch when
  # settings is non-empty, leaving runtime UI edits writable.
  overlaySettings = pkgs.writeText "wfhelper-overlay-settings.json" (builtins.toJSON cfg.settings);
in
{
  options = {
    modules = {
      programs = {
        wfhelper = {
          enable = lib.mkEnableOption "WFHelper Warframe companion app";

          liveInventory = {
            enable = lib.mkEnableOption "reading Warframe process memory for live inventory sync (sets kernel.yama.ptrace_scope = 0)";
          };

          language = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = "ru";
            description = "Default UI language passed to Chromium (still overridable in Settings).";
          };

          overlayToggleKey = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = "Mod+Alt+O";
            description = "niri keybind that toggles overlay click-through (null disables the bind).";
          };

          bottles = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Enable real-time OutputDebugString logging for the Warframe Bottles prefix and install a warframe launcher.";
            };

            bottleName = lib.mkOption {
              type = lib.types.str;
              default = "Warframe";
              description = "Name of the Bottles prefix containing Warframe.";
            };
          };

          settings = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            default = { };
            description = "Keys merged into ~/.config/WFHelper/overlay-settings.json on Home Manager activation.";
          };

          package = lib.mkOption {
            type = lib.types.package;
            readOnly = true;
            default = wfhelper;
            description = "The wrapped WFHelper package.";
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    environment = {
      systemPackages =
        [ cfg.package ]
        ++ lib.optionals cfg.bottles.enable [
          warframeLauncher
          warframeDesktopItem
        ];
    };

    # WFHelper reads Warframe's session token from process memory (read-only)
    # for live inventory sync and mission tracking; ptrace_scope = 1 blocks
    # non-ancestor reads between user processes.
    boot = {
      kernel = {
        sysctl = lib.mkIf cfg.liveInventory.enable {
          "kernel.yama.ptrace_scope" = 0;
        };
      };
    };

    # Warframe peer-to-peer squad traffic and NAT-PMP/UPnP port mapping use
    # UDP 4950 and 4955 by default.
    networking = {
      firewall = {
        allowedUDPPorts = [
          4950
          4955
        ];
      };
    };

    # Native Wayland has no global hotkeys, so bind the overlay interaction
    # toggle directly in niri.
    modules.home.niri.extraBinds =
      lib.mkIf (config.modules.home.niri.enable && cfg.overlayToggleKey != null) ''
        ${cfg.overlayToggleKey} repeat=false hotkey-overlay-title="Toggle Overlay Interaction: WFHelper" { spawn "wfhelper" "--toggle-overlay-interaction"; }
      '';

    home-manager = {
      users = {
        ${username} = { lib, ... }: {
          home = {
            activation = {
              wfhelperSettings = lib.mkIf (cfg.settings != { }) (
                lib.hm.dag.entryAfter [ "writeBoundary" ] ''
                  wfhelperDir="${hmConfig.xdg.configHome}/WFHelper"
                  settingsFile="$wfhelperDir/overlay-settings.json"
                  run mkdir -p "$wfhelperDir"
                  current="$settingsFile"
                  [ -f "$current" ] || current=${pkgs.writeText "empty.json" "{}"}
                  merged="$(mktemp)"
                  ${lib.getExe pkgs.jq} --slurpfile managed ${overlaySettings} '. * $managed[0]' \
                    "$current" > "$merged"
                  run install -m644 "$merged" "$settingsFile"
                  rm -f "$merged"
                ''
              );

              wfhelperBottlesDebug = lib.mkIf cfg.bottles.enable (
                lib.hm.dag.entryAfter [ "writeBoundary" ] ''
                  bottleYml="${hmConfig.xdg.dataHome}/bottles/bottles/${cfg.bottles.bottleName}/bottle.yml"
                  if [ -f "$bottleYml" ]; then
                    run ${lib.getExe pythonWithYaml} ${patchBottleYml} "$bottleYml"
                  fi
                ''
              );
            };
          };
        };
      };
    };
  };
}
