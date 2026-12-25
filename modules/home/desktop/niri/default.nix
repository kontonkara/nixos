{ config, lib, pkgs, username, inputs, ... }:

let
  cfg = config.modules.home.niri;

  hm = config.home-manager.users.${username};
  hmStylix = hm.stylix;

  # Layout colors come from stylix's palette like the rest of the desktop.
  palette = hm.lib.stylix.colors;
  colors = palette.withHashtag;
  accent = colors.${config.modules.home.stylix.accent};

  decoration = import ./decoration.nix {
    accentRgb = lib.concatMapStringsSep ", " (
      channel: palette."${config.modules.home.stylix.accent}-dec-${channel}"
    ) [ "r" "g" "b" ];
  };

  layout = import ./layout.nix { inherit colors accent; };

  # Track niri main on top of nixpkgs' packaging (which already builds against
  # libdisplay-info_0_3), plus our scaling-mode patch.
  niriDate =
    let
      raw = inputs.niri.lastModifiedDate or "19700101";
    in
    "${builtins.substring 0 4 raw}-${builtins.substring 4 2 raw}-${builtins.substring 6 2 raw}";
  niriRev = inputs.niri.shortRev or "dirty";

  niriPackage = pkgs.niri.overrideAttrs (old: {
    version = "unstable-${niriDate}-${niriRev}";
    src = inputs.niri;
    cargoHash = null;
    cargoDeps = pkgs.rustPlatform.importCargoLock {
      lockFile = "${inputs.niri}/Cargo.lock";
      allowBuiltinFetchGit = true;
    };
    # Adds the `scaling-mode` output option and `niri msg output <name> scaling-mode`.
    # Must be rebased when flake.lock bumps niri.
    patches = (old.patches or [ ]) ++ [ ./niri-scaling-mode.patch ];
    env = (old.env or { }) // {
      NIRI_BUILD_COMMIT = niriRev;
    };
    # versionCheckHook compares against Cargo.toml's release version, not the
    # unstable snapshot version string.
    doInstallCheck = false;
  });

  renderMode =
    mode:
    let
      refresh =
        if mode ? refresh && mode.refresh != null then "@${toString mode.refresh}" else "";
    in
    "${toString mode.width}x${toString mode.height}${refresh}";

  renderOutput =
    name: out:
    let
      lines =
        lib.optional (out ? scale) "scale ${toString out.scale}"
        ++ lib.optional (out ? transform) ''transform "${out.transform}"''
        ++ lib.optional (out ? position) "position x=${toString out.position.x} y=${toString out.position.y}"
        ++ lib.optional (out ? mode) ''mode "${renderMode out.mode}"''
        ++ lib.optional (out.variable-refresh-rate or false) "variable-refresh-rate"
        ++ lib.optional (cfg.stretch != null && cfg.stretch.output == name) ''scaling-mode "full"'';
    in
    ''
      output ${builtins.toJSON name} {
      ${lib.concatMapStringsSep "\n" (line: "    ${line}") lines}
      }
    '';

  cursorBlock = lib.optionalString (hmStylix.enable && hmStylix.cursor != null) ''
    cursor {
        xcursor-theme ${builtins.toJSON hmStylix.cursor.name}
        xcursor-size ${toString hmStylix.cursor.size}
    }
  '';

  stretchBinds = lib.optionalString (cfg.stretch != null) ''
        Mod+Shift+9 { spawn "niri" "msg" "output" ${builtins.toJSON cfg.stretch.output} "custom-mode" ${builtins.toJSON cfg.stretch.mode}; }
        Mod+Shift+0 { spawn "niri" "msg" "output" ${builtins.toJSON cfg.stretch.output} "mode" ${builtins.toJSON cfg.stretch.native}; }
  '';

  rawConfig = pkgs.writeText "niri-config-raw.kdl" ''
    ${builtins.readFile ./input.kdl}

    ${lib.concatStringsSep "\n" (lib.mapAttrsToList renderOutput cfg.outputs)}

    screenshot-path "~/pictures/screenshots/%Y-%m-%dT%H:%M:%S.png"

    ${layout}

    ${cursorBlock}

    hotkey-overlay {
        skip-at-startup
    }

    binds {
    ${builtins.readFile ./binds.kdl}
    ${stretchBinds}
    ${cfg.extraBinds}
    }

    ${builtins.readFile ./rules.kdl}

    ${decoration}

    debug {
        // Lets notification actions and tray clicks focus apps (Telegram,
        // Electron) that send activation tokens with invalid serials.
        honor-xdg-activation-with-invalid-serial
    }

    // Its highlight defaults to a flat gray. Urgent windows stay base03, as on
    // the borders; the corners match the bar.
    recent-windows {
        highlight {
            active-color "${accent}"
            urgent-color "${colors.base03}"
            corner-radius 4.0
        }
    }

    // Lighter Dual-Kawase blur tuned for the 2-CU Radeon 610M iGPU:
    // 1 pass cuts FBO switches 3x while offset 2.5 keeps glass readable.
    blur {
        passes 1
        offset 2.5
        noise 0.0
        saturation 1.2
    }

    // What yokoso needs of niri: the shell keeps this file itself.
    include "~/.local/state/yokoso/niri.kdl" optional=true
  '';

  validatedConfig = pkgs.runCommandLocal "niri-config.kdl"
    {
      nativeBuildInputs = [ config.programs.niri.package ];
    }
    ''
      niri validate -c ${rawConfig}
      cp ${rawConfig} "$out"
    '';
in
{
  options = {
    modules = {
      home = {
        niri = {
          enable = lib.mkEnableOption "niri home configuration";

          # The monitors are the host's: set both from hosts/<host>.
          outputs = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            default = { };
            example = {
              "eDP-1" = {
                mode = {
                  width = 2560;
                  height = 1440;
                  refresh = 240.0;
                };
              };
            };
            description = "niri output settings per connector.";
          };

          stretch = lib.mkOption {
            type = lib.types.nullOr (
              lib.types.submodule {
                options = {
                  output = lib.mkOption {
                    type = lib.types.str;
                    example = "eDP-1";
                    description = "Connector that gets scaling-mode \"full\".";
                  };

                  mode = lib.mkOption {
                    type = lib.types.str;
                    example = "1440x1080@240";
                    description = "4:3 custom mode Mod+Shift+9 switches to.";
                  };

                  native = lib.mkOption {
                    type = lib.types.str;
                    example = "2560x1440@240";
                    description = "Mode Mod+Shift+0 switches back to.";
                  };
                };
              }
            );
            default = null;
            description = "Stretched 4:3 on one output, scaled to the full panel.";
          };

          extraBinds = lib.mkOption {
            type = lib.types.lines;
            default = "";
            description = "Additional KDL bind lines appended to the binds block.";
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    programs = {
      niri = {
        enable = true;
        package = niriPackage;
        # Nautilus is not installed; the nixpkgs module maps FileChooser to
        # the gtk portal automatically when this is false.
        useNautilus = false;
      };
    };

    # nixpkgs' programs.niri + wayland-session already enable xdg.portal, add
    # both xdg-desktop-portal-gnome and xdg-desktop-portal-gtk, and configure
    # portals for niri (ScreenCast/Screenshot via gnome, FileChooser via gtk,
    # Secret via gnome-keyring).
    xdg = {
      portal = {
        xdgOpenUsePortal = true;
      };
    };

    home-manager = {
      users = {
        ${username} = {
          xdg = {
            configFile = {
              "niri/config.kdl" = {
                source = validatedConfig;
              };
            };
          };
        };
      };
    };
  };
}
