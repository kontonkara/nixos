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
        # NixOS's default is the full GNOME build (online accounts, GCR,
        # OneDrive). alpha needs only disks, MTP and trash; afc (iPhone) and
        # gphoto2 (cameras) monitors are not needed either.
        package = pkgs.gvfs.overrideAttrs (old: {
          mesonFlags = (old.mesonFlags or [ ]) ++ [
            "-Dafc=false"
            "-Dgphoto2=false"
          ];
        });
      };
    };

    # home-manager-<user>.service runs at boot without XDG_RUNTIME_DIR. When
    # its dconfSettings step runs inside a temporary dbus-run-session, GIO
    # otherwise activates gvfsd -> gvfsd-fuse on ~/.gvfs; once the ephemeral
    # bus exits, gvfsd-fuse segfaults and leaves ~/.gvfs stuck as "Transport
    # endpoint is not connected" for the entire boot.
    systemd.services."home-manager-${username}".environment = {
      GIO_USE_VFS = "local";
      GVFS_DISABLE_FUSE = "1";
    };
  };
}
