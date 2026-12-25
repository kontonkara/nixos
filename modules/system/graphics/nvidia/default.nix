{ config, lib, pkgs, ... }:

let
  cfg = config.modules.system.graphics.nvidia;

  # hardware.nvidia.prime bus IDs are "PCI:bus:device:function" in decimal,
  # optionally "PCI:bus@domain:device:function"; sysfs and /dev/dri/by-path
  # want hex "dddd:bb:dd.f".
  busIdToPciAddress =
    busId:
    let
      parts = lib.splitString ":" busId;
      busAndDomain = lib.splitString "@" (lib.elemAt parts 1);
      bus = lib.head busAndDomain;
      domain = if lib.length busAndDomain > 1 then lib.elemAt busAndDomain 1 else "0";
      hex =
        width: value:
        lib.fixedWidthString width "0" (lib.toLower (lib.toHexString (lib.toInt value)));
    in
    "${hex 4 domain}:${hex 2 bus}:${hex 2 (lib.elemAt parts 2)}.${hex 1 (lib.elemAt parts 3)}";
in
{
  options = {
    modules = {
      system = {
        graphics = {
          nvidia = {
            enable = lib.mkEnableOption "nvidia hybrid graphics";

            dynamicBoost = {
              enable = lib.mkEnableOption "nvidia dynamic boost power balancing";
            };

            # No defaults: bus IDs differ per machine (lspci, in decimal).
            prime = {
              amdgpuBusId = lib.mkOption {
                type = lib.types.str;
                example = "PCI:6:0:0";
                description = "PCI bus ID of the AMD iGPU that drives the panel.";
              };

              nvidiaBusId = lib.mkOption {
                type = lib.types.str;
                example = "PCI:1:0:0";
                description = "PCI bus ID of the NVIDIA dGPU used for offload.";
              };

              igpuRenderNode = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                internal = true;
                readOnly = true;
                default =
                  if cfg.enable && cfg.prime.amdgpuBusId != "" then
                    "/dev/dri/by-path/pci-${busIdToPciAddress cfg.prime.amdgpuBusId}-render"
                  else
                    null;
                description = "Deterministic /dev/dri/by-path render node of the PRIME iGPU.";
              };

              nvidiaPciAddress = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                internal = true;
                readOnly = true;
                default =
                  if cfg.enable && cfg.prime.nvidiaBusId != "" then
                    busIdToPciAddress cfg.prime.nvidiaBusId
                  else
                    null;
                description = "Hex PCI sysfs address (dddd:bb:dd.f) of the PRIME NVIDIA dGPU.";
              };
            };
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      xserver = {
        videoDrivers = [
          "nvidia"
        ];
      };
    };

    # Whenever niri renders on the RTX (MUX in dGPU mode, outputs wired to
    # it) the driver keeps freed VRAM pooled and niri grows by gigabytes. The
    # 615 driver ships this profile for KWin/mutter/wlroots/Hyprland but not
    # niri (niri wiki, Nvidia).
    environment = {
      etc = {
        "nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json" = {
          text = builtins.toJSON {
            rules = [
              {
                pattern = {
                  feature = "procname";
                  matches = "niri";
                };
                profile = "Limit Free Buffer Pool On Wayland Compositors";
              }
            ];
            profiles = [
              {
                name = "Limit Free Buffer Pool On Wayland Compositors";
                settings = [
                  {
                    key = "GLVidHeapReuseRatio";
                    value = 0;
                  }
                ];
              }
            ];
          };
        };
      };
    };

    hardware = {
      nvidia = {
        open = true;
        # X11 GTK tool; unusable on Wayland/niri with PRIME offload.
        nvidiaSettings = false;
        # 615 opened the device's sysfs config from its probe kthread, where
        # Linux 7.3+ gives no real root, and runtime D3 turned "Not
        # supported"; the CachyOS patch opened it from the userspace root.
        # 620 no longer probes sysfs (nv_pm_runtime_available only checks the
        # kernel), so the patch is gone.
        dynamicBoost = {
          enable = cfg.dynamicBoost.enable;
        };
        moduleParams = {
          nvidia = {
            NVreg_EnableResizableBar = 1;
            # PreserveVideoMemoryAllocations (set by powerManagement) dumps used
            # VRAM here on suspend; the default /tmp is a RAM-backed tmpfs now,
            # which NVIDIA's README warns against.
            NVreg_TemporaryFilePath = "/var/tmp";
          };
        };
        modesetting = {
          enable = true;
        };
        powerManagement = {
          enable = true;
          finegrained = true;
        };
        prime = {
          offload = {
            enable = true;
            # Replaced below with a wrapper that also clears
            # VK_LOADER_DRIVERS_DISABLE set by modules.system.environment.
            enableOffloadCmd = false;
          };
          inherit (cfg.prime) amdgpuBusId nvidiaBusId;
        };
      };
    };

    environment.systemPackages = [
      (pkgs.writeShellScriptBin "nvidia-offload" ''
        unset VK_LOADER_DRIVERS_DISABLE
        export __NV_PRIME_RENDER_OFFLOAD=1
        export __NV_PRIME_RENDER_OFFLOAD_PROVIDER=NVIDIA-G0
        export __GLX_VENDOR_LIBRARY_NAME=nvidia
        export __VK_LAYER_NV_optimus=NVIDIA_only
        exec "$@"
      '')
    ];
  };
}
