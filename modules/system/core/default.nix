{ config, lib, ... }:

let
  cfg = config.modules.system.core;
  useNyxCache = config.modules.system.kernel.enable && !config.modules.system.kernel.localBuild;
in
{
  options = {
    modules = {
      system = {
        core = {
          enable = lib.mkEnableOption "core NixOS configuration";
        };
      };
    };
  };

  # system.stateVersion and the build limits (nix.settings.cores, max-jobs)
  # belong to each host: the release it was installed with and its CPU.
  config = lib.mkIf cfg.enable {
    nixpkgs = {
      config = {
        allowUnfree = true;
      };
    };

    nix = {
      # Flake-only: drops the installer's stale nixos-26.05 channel from
      # NIX_PATH; <nixpkgs> keeps resolving to the flake's nixpkgs.
      channel = {
        enable = false;
      };

      # Periodic hardlink deduplication on AC at idle priority instead of
      # synchronous auto-optimise-store on every build/download.
      optimise = {
        automatic = true;
        dates = [ "weekly" ];
      };

      settings = {
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        extra-substituters =
          [
            "https://nix-community.cachix.org"
          ]
          ++ lib.optional useNyxCache "https://nyx-cache.chaotic.cx";
        extra-trusted-public-keys =
          [
            "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
          ]
          ++ lib.optional useNyxCache "nyx-cache.chaotic.cx:dJxTrgMC3V3cFfyIiBQDQorG6k1LsqurH/srpMSq7qk=";
        trusted-users = [
          "root"
          "@wheel"
        ];
        # The legacy CLI's ~/.nix-profile and ~/.nix-defexpr go under
        # $XDG_STATE_HOME/nix. Nothing installs into either: Home Manager uses
        # /etc/profiles/per-user (useUserPackages) and channels are off.
        use-xdg-base-directories = true;
      };

      # Local mesa/niri/kernel-module builds shouldn't stutter the desktop.
      # The IO class is left alone: NVMe here uses the `none` scheduler,
      # which ignores ioprio.
      daemonCPUSchedPolicy = "idle";
    };
  };
}
