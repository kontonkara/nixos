{ config, lib, pkgs, inputs, username, ... }:

let
  cfg = config.modules.home.yokoso;
  pkg = inputs.yokoso.packages.${pkgs.stdenv.hostPlatform.system}.default;

  hmConfig = config.home-manager.users.${username};
  hmStylix = hmConfig.stylix;
in
{
  options = {
    modules = {
      home = {
        yokoso = {
          enable = lib.mkEnableOption "yokoso desktop shell";
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    # yokoso is the polkit agent; two registered agents would race for every
    # prompt.
    systemd = {
      user = {
        services = {
          niri-flake-polkit = {
            enable = false;
          };
        };
      };
    };

    home-manager = {
      users = {
        ${username} = {
          imports = [
            inputs.yokoso.homeManagerModules.default
          ];

          home.packages = with pkgs; [
            brightnessctl
            playerctl
          ];

          programs = {
            yokoso = {
              enable = true;
              package = pkg;
              settings = lib.mkMerge [
                {
                  bar = {
                    right = [
                      "privacy"
                      "tray"
                      "layout"
                      "network"
                      "sound"
                      "battery"
                      "power"
                      "control"
                      "notifications"
                      "session"
                    ];
                    network = {
                      vpn = [ "yavpn" ];
                    };
                  };
                  shot = {
                    folder = "~/pictures/screenshots";
                    videos = "~/videos";
                  };
                  wallpaper = {
                    backdrop = true;
                    fit = "cover";
                    path = "${hmConfig.home.homeDirectory}/pictures/wallpapers/clouds-3.jpg";
                  };
                }
                (lib.mkIf hmStylix.enable {
                  look = {
                    palette = "stylix";
                    accent = config.modules.home.stylix.accent;
                    theme = if hmStylix.polarity == "light" then "light" else "dark";
                  };
                })
              ];
            };
          };

          systemd.user.services.yokoso = {
            Unit = {
              Description = "yokoso desktop shell";
              PartOf = [ "graphical-session.target" ];
              After = [ "graphical-session.target" ];
              Requisite = [ "graphical-session.target" ];
            };
            Service = {
              Type = "simple";
              ExecStart = "${lib.getExe pkg} shell";
              Restart = "on-failure";
              RestartSec = 1;
            };
            Install = {
              WantedBy = [ "graphical-session.target" ];
            };
          };
        };
      };
    };
  };
}
