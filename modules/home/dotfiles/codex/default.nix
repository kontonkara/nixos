{ config, lib, pkgs, inputs, username, ... }:

let
  cfg = config.modules.home.codex;
in
{
  options = {
    modules = {
      home = {
        codex = {
          enable = lib.mkEnableOption "Codex coding agent";
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager = {
      users = {
        ${username} = {
          programs = {
            codex = {
              enable = true;

              # Nixpkgs' default package is built from source and keeps the
              # daemon in the store, so it does not copy itself into ~/.codex
              # and self-update.
            };
          };
        };
      };
    };
  };
}
