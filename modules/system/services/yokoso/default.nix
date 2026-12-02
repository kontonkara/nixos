{ config, lib, pkgs, inputs, username, ... }:

let
  cfg = config.modules.system.services.yokoso;

  niriOutputs = config.modules.home.niri.outputs;

  hm = config.home-manager.users.${username};
  hmStylix = hm.stylix;

  avatar = "${hm.home.homeDirectory}/pictures/.face.webp";
  icon = "/var/lib/AccountsService/icons/${username}";
  wallpaper = "${hm.home.homeDirectory}/pictures/wallpapers/clouds-3.jpg";
  backdrop = "/var/lib/yokoso/backdrop.jpg";
in
{
  imports = [
    inputs.yokoso.nixosModules.default
  ];

  options = {
    modules = {
      system = {
        services = {
          yokoso = {
            enable = lib.mkEnableOption "the yokoso greeter on greetd";
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      yokoso = {
        enable = true;
        greeter = {
          enable = true;
          paletteFile = lib.mkIf hmStylix.enable hm.xdg.configFile."stylix/palette.json".source;
          extraEnvironment = lib.mkIf (hmStylix.enable && hmStylix.cursor != null) {
            XCURSOR_PATH = "${hmStylix.cursor.package}/share/icons";
            XCURSOR_THEME = hmStylix.cursor.name;
            XCURSOR_SIZE = toString hmStylix.cursor.size;
          };
          settings = lib.mkMerge [
            {
              greeter = {
                session = "niri";
                show_users = true;
              };
              wallpaper = {
                path = backdrop;
              };
            }
            (lib.mkIf (config.modules.home.niri.enable && niriOutputs != { }) {
              greeter.scale = (lib.head (lib.attrValues niriOutputs)).scale or 1.0;
            })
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
    };

    # The avatar and wallpaper live in the user's 0700 home directory (which
    # `greeter` cannot read, and this repo is public), so copies are kept in
    # greeter-readable paths before greetd starts and whenever either changes.
    systemd = {
      services.yokoso-greeter-assets = {
        description = "Copy ${username}'s avatar and wallpaper for the login screen";
        wantedBy = [ "multi-user.target" ];
        before = [ "greetd.service" ];
        unitConfig.RequiresMountsFor = [ avatar wallpaper ];
        serviceConfig.Type = "oneshot";
        script = ''
          if [ ! -f ${lib.escapeShellArg avatar} ]; then
            rm -f ${icon}
          elif [ ! ${icon} -nt ${lib.escapeShellArg avatar} ]; then
            mkdir -p ${dirOf icon}
            ${lib.getExe' pkgs.imagemagick "magick"} ${lib.escapeShellArg avatar} -auto-orient \
              -resize '512x512^' -gravity center -extent 512x512 png:${icon}.new
            chmod 644 ${icon}.new
            mv ${icon}.new ${icon}
          fi

          if [ ! -f ${lib.escapeShellArg wallpaper} ]; then
            rm -f ${backdrop}
          elif [ ! ${backdrop} -nt ${lib.escapeShellArg wallpaper} ]; then
            mkdir -p ${dirOf backdrop}
            install -m 644 ${lib.escapeShellArg wallpaper} ${backdrop}.new
            mv ${backdrop}.new ${backdrop}
          fi
        '';
      };

      paths.yokoso-greeter-assets = {
        wantedBy = [ "multi-user.target" ];
        pathConfig.PathChanged = [ avatar wallpaper ];
      };
    };
  };
}
