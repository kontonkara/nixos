{ config, lib, pkgs, ... }:

let
  cfg = config.modules.system.ccache;

  # Btrfs already compresses /var/cache/ccache with zstd:1, so skip ccache's
  # own compression to avoid double-compressing every object file.
  cacheConfig = pkgs.writeText "ccache.conf" ''
    max_size = ${cfg.maxSize}
    compression = false
    compiler_check = content
    umask = 007
  '';

  # Pass CCACHE_CONFIGPATH explicitly so the Nix store file is inside the
  # build sandbox (the tmpfiles symlink in cacheDir would dangle there).
  wrapperConfig = ''
    export CCACHE_DIR=${lib.escapeShellArg (toString cfg.cacheDir)}
    export CCACHE_CONFIGPATH=${cacheConfig}

    if [ ! -d "$CCACHE_DIR" ] || [ ! -w "$CCACHE_DIR" ]; then
      export CCACHE_DISABLE=1
    fi
  '';
in
{
  options = {
    modules = {
      system = {
        ccache = {
          enable = lib.mkEnableOption "a persistent compiler cache for selected packages";

          cacheDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/cache/ccache";
            description = "Persistent ccache directory exposed to Nix build sandboxes.";
          };

          maxSize = lib.mkOption {
            type = lib.types.strMatching "[0-9]+([.][0-9]+)?[KMGTP]?";
            default = "50G";
            description = "Maximum size of the persistent compiler cache.";
          };

          wrapStdenv = lib.mkOption {
            type = lib.types.raw;
            internal = true;
            readOnly = true;
            description = "Function wrapping a selected stdenv compiler with the configured ccache instance.";
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    modules = {
      system = {
        ccache = {
          wrapStdenv =
            stdenv:
            pkgs.ccacheStdenv.override {
              inherit stdenv;
              extraConfig = wrapperConfig;
            };
        };
      };
    };

    programs = {
      ccache = {
        enable = true;
        inherit (cfg) cacheDir;
        owner = "root";
        group = "nixbld";
      };
    };

    systemd = {
      tmpfiles = {
        rules = [
          "L+ ${toString cfg.cacheDir}/ccache.conf - - - - ${cacheConfig}"
        ];
      };
    };

    nix = {
      settings = {
        extra-sandbox-paths = [ "${toString cfg.cacheDir}?" ];
      };
    };
  };
}
