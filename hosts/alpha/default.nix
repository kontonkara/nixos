{ ... }:

{
  networking = {
    hostName = "alpha";
  };

  # The release alpha was installed with; never bump it.
  system = {
    stateVersion = "26.05";
  };

  # Up to 4 builds at once with 16 threads each: a lone big one (kernel,
  # Zed) still gets half of the 32 threads, several fill the CPU. The
  # daemon runs at idle priority, so the desktop stays responsive. RAM (60
  # GiB) is what caps max-jobs: Rust and LTO links take several GiB each.
  nix = {
    settings = {
      max-jobs = 4;
      cores = 16;
    };
  };

  # With the RAM overclocked to 5600 (or 5200) in the BIOS, s2idle resets the
  # machine instead of resuming; at the stock 4800 it sleeps fine. So the lid
  # and the sleep key only lock (yokoso answers logind's Lock), and systemd
  # refuses every sleep that starts with suspend, whoever asks for it.
  systemd = {
    sleep = {
      settings = {
        Sleep = {
          AllowSuspend = false;
          AllowHybridSleep = false;
          AllowSuspendThenHibernate = false;
        };
      };
    };
  };

  services = {
    logind = {
      settings = {
        Login = {
          HandleLidSwitch = "lock";
          HandleLidSwitchExternalPower = "lock";
          HandleSuspendKey = "lock";
        };
      };
    };
  };

  modules = {
    home = {
      apps.enable = true;
      git.enable = true;
      gh.enable = true;
      ssh.enable = true;
      fish.enable = true;
      firefox.enable = true;
      kitty.enable = true;
      starship.enable = true;
      yazi.enable = true;
      thunar.enable = true;
      imv.enable = true;
      zoxide.enable = true;
      eza.enable = true;
      vivid.enable = true;
      bat.enable = true;
      fd.enable = true;
      fzf.enable = true;
      ripgrep.enable = true;
      htop.enable = true;
      procs.enable = true;
      tealdeer.enable = true;
      k9s.enable = true;
      claude-code.enable = true;
      codex.enable = true;
      qwen-code.enable = true;
      keepassxc.enable = true;
      telegram-desktop.enable = true;
      vesktop.enable = true;
      spotify.enable = true;
      obsidian.enable = true;
      vscode.enable = true;
      zed.enable = true;
      prismlauncher.enable = true;
      niri.enable = true;
      yokoso.enable = true;
      xdg.enable = true;
      gtk.enable = true;
      dconf.enable = true;
      nix-index.enable = true;
      direnv.enable = true;
      kubecolor.enable = true;
      opentofu.enable = true;
      shellcheck.enable = true;
      mangohud.enable = true;
      obs-studio.enable = true;
      davinci-resolve.enable = true;
      artcraft.enable = true;
      stylix.enable = true;
    };

    programs = {
      fish.enable = true;
      gamemode.enable = true;
      nh.enable = true;
      nix-ld.enable = true;
      steam.enable = true;
      virt-manager.enable = true;
      wfhelper = {
        enable = true;
        liveInventory.enable = true;
      };
      yandex-browser-corporate.enable = true;
      yandex-vpn.enable = true;
    };

    system = {
      audio = {
        enable = true;
        speakers = {
          enable = true;
          card = "alsa_card.pci-0000_06_00.6";
          sink = "alsa_output.pci-0000_06_00.6.analog-stereo";
          # MSI's own tuning of these speakers: the FIR Nahimic runs on them
          # on Windows (Devices/146213ED_InternalSpeakers.nsx in its
          # NH3ProductSettings0.cab), 2048 taps per channel at 48 kHz.
          impulseResponse = ./speakers-fir.wav;
        };
      };
      # /home to the second NVMe (data.nix).
      backup = {
        enable = true;
        device = "/dev/mapper/system";
        subvolumes = [ "@home" ];
        target = "/data/backups/alpha";
        # Caches and games that come back by themselves; Steam's compatdata
        # (Proton saves) stays in the snapshots.
        homeSubvolumes = [
          ".cache"
          ".local/share/Steam/steamapps/common"
          ".local/share/Steam/steamapps/shadercache"
        ];
      };
      bluetooth.enable = true;

      boot.enable = true;

      ccache.enable = true;
      core.enable = true;

      environment = {
        enable = true;
        gaming.enable = true;
      };

      graphics = {
        amd = {
          enable = true;
          mesa = {
            cpuArch = "znver4";
            optimizationLevel = 3;
            disableAssertions = true;
          };
        };
        nvidia = {
          enable = true;
          dynamicBoost.enable = true;
          # Radeon 610M iGPU / RTX 4070 Laptop on this MSI chassis.
          prime = {
            amdgpuBusId = "PCI:6:0:0";
            nvidiaBusId = "PCI:1:0:0";
          };
        };
      };

      services = {
        gvfs.enable = true;
        power-profiles-daemon.enable = true;
        searxng.enable = true;
        smartd.enable = true;
        sing-box.enable = true;
        sunshine.enable = true;
        syncthing.enable = true;
        tailscale.enable = true;
        udev.enable = true;
        udisks2.enable = true;
        upower.enable = true;
        yokoso.enable = true;

        # RTX undervolt, tested with FurMark 2026-11-18: +300 hangs, +250
        # held, +200 kept for margin. The cap stops the curve at 2400 MHz /
        # 890 mV (stock: up to 2655 MHz / 1.1 V); a game-like load drew 95 W
        # at 61 °C instead of 116 W at 73 °C with thermal throttling, 2% fps
        # less. Survives runtime D3. Stop lactd to return to stock.
        lact = {
          enable = true;
          gpus = {
            "10DE:2820-1462:13ED-0000:01:00.0" = {
              fan_control_enabled = false;
              min_core_clock = 210;
              max_core_clock = 2400;
              gpu_clock_offsets = {
                "0" = 200;
              };
            };
          };
        };

        strata = {
          enable = true;
          models = {
            swift = {
              gguf = "/data/models/Swift-1.5-Qwen3.8-Flash-Next-GSQ-RCO-IQ3_XXS/Swift-Qwen3.8-Flash-Next-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf";
              pack = "/data/models/strata/data/packs/swift-iq3_xxs";
              mtp = "/data/models/strata/data/mtp/rt";
              servedName = "swift-1.5-iq3_xxs";
            };
          };
          default = "swift";
        };

        ryukaze = {
          enable = true;
          chargeLimit = 80;
        };
      };

      kernel = {
        enable = true;
        # Either one means a local clang thinlto kernel build instead of
        # nyx-cache.
        lean.enable = true;
        amdgpu.builtIn.enable = true;
      };

      locale.enable = true;
      memory.enable = true;

      msi-ec.enable = true;

      network = {
        enable = true;
        iwlwifi.enable = true;
      };

      nix-optimized.enable = true;

      packages = {
        enable = true;
        lab.enable = true;
      };

      scx.enable = true;
      secrets.enable = true;

      storage = {
        enable = true;
        btrfs = {
          mountPoints = [
            "/"
            "/home"
            "/nix"
            "/var/log"
            "/data"
          ];
          scrub.fileSystems = [
            "/"
            "/data"
          ];
        };
        luks.discardDevices = [ "system" ];
      };

      virtualisation = {
        docker.enable = true;
        libvirtd.enable = true;
      };

      watchdog.enable = true;
    };

    users = {
      kontonkara.enable = true;
    };
  };
}
