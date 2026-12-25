{ config, lib, pkgs, username, ... }:

let
  cfg = config.modules.home.artcraft;
in
{
  options = {
    modules = {
      home = {
        artcraft = {
          enable = lib.mkEnableOption "the ArtCraft app suite";
        };
      };
    };
  };

  # WordCraft, GridCraft and DeckCraft (DOCX/ODT, XLSX, PPTX), plus SoundCraft
  # (a multitrack DAW). Pre-alpha: open copies, not the originals.
  # Global VK_LOADER_DRIVERS_DISABLE keeps their wgpu adapter search off the RTX.
  config = lib.mkIf cfg.enable {
    home-manager = {
      users = {
        ${username} = {
          home = {
            packages = with pkgs; [
              wordcraft
              gridcraft
              deckcraft
              soundcraft
            ];
          };
        };
      };
    };
  };
}
