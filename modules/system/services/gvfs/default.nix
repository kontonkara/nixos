{ config, lib, pkgs, username, ... }:

let
  cfg = config.modules.system.services.gvfs;
in
{
  options = {
    modules = {
      system = {
        services = {
          gvfs = {
            enable = lib.mkEnableOption "gvfs virtual filesystem backends";
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      gvfs = {
        enable = true;
        # NixOS's default is pkgs.gnome.gvfs (online accounts, GCR, OneDrive).
        # Plain pkgs.gvfs already disables GNOME support and comes from the
        # binary cache; unused afc/gphoto2 monitors are masked below.
        package = pkgs.gvfs;
      };
    };

    systemd = {
      user = {
        services = {
          gvfs-afc-volume-monitor.enable = false;
          gvfs-gphoto2-volume-monitor.enable = false;
        };
      };

      # home-manager-<user>.service runs at boot without XDG_RUNTIME_DIR. When
      # its dconfSettings step runs inside a temporary dbus-run-session, GIO
      # otherwise activates gvfsd -> gvfsd-fuse on ~/.gvfs; once the ephemeral
      # bus exits, gvfsd-fuse segfaults and leaves ~/.gvfs stuck as "Transport
      # endpoint is not connected" for the entire boot.
      services."home-manager-${username}".environment = {
        GIO_USE_VFS = "local";
        GVFS_DISABLE_FUSE = "1";
      };
    };
  };
}
