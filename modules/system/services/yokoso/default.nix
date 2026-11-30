{ config, lib, inputs, username, ... }:

let
  cfg = config.modules.system.services.yokoso;

  hm = config.home-manager.users.${username};
  hmStylix = hm.stylix;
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
            XCURSOR_THEME = hmStylix.cursor.name;
            XCURSOR_SIZE = toString hmStylix.cursor.size;
          };
          settings = lib.mkMerge [
            {
              greeter = {
                session = "niri";
                show_users = true;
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
    };
  };
}
