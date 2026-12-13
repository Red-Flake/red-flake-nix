{ config
, lib
, pkgs
, ...
}:
{
  # TUXEDO driver compatibility with Linux 6.19+. Firmware comes from the
  # flake-pinned linux-firmware package: its MTL GuC/HuC/GSC binaries match
  # the previously overridden versions byte for byte (verified 2026-09-22).
  #
  # Gen7 needs no source patch: tuxedo_io matches this machine by
  # DMI_PRODUCT_SKU "STELLARIS16I07" (TDP table x6ar5xx).
  nixpkgs.overlays = [
    # Update tuxedo-drivers to 4.25.2 (nixpkgs 26.11 ships 4.25.0):
    # 4.25.1 fixes keyboard backlights on kernel >= 7.2, 4.25.2 fixes fan
    # control after hibernate. nixpkgs' no-cp-usr.patch already swaps the
    # Makefile's `make ... $(MAKEFLAGS)` for $(MAKE) (kernel 7.3 cmd_sign
    # flags) and its postInstall installs the udev rules.
    (final: prev: {
      linuxKernel = prev.linuxKernel // {
        packagesFor = kernel:
          (prev.linuxKernel.packagesFor kernel).extend (_: lpPrev: {
            tuxedo-drivers = lpPrev.tuxedo-drivers.overrideAttrs (old: {
              version = "4.25.2";
              src = final.fetchFromGitLab {
                group = "tuxedocomputers";
                owner = "development/packages";
                repo = "tuxedo-drivers";
                rev = "v4.25.2";
                hash = "sha256-Ph1MFLITpdEM2i3GjvIivYdzYorwmZDsV5HmxYCNa18=";
              };

              postInstall = (old.postInstall or "") + ''
                # modules_install now also runs depmod; its index files clash
                # with the kernel's when NixOS merges modules (it reruns depmod).
                rm -f $out/lib/modules/*/modules.*
              '';
            });
          });
      };
    })
  ];

  custom = {
    # set Kernel options
    kernel = {
      flavor = "cachyos";
      cachyos.variant = "bore";
      cachyos.lto = true; # both lto and non-lto have matching ZFS
      cachyos.target = "x86_64-v3";
    };

    # enable ZFS encryption
    zfs.encryption = true;

    # set display resolution to 1600p
    display.resolution = "1600p";

    # Keep the kernel's NVMe queue depth; no measured benefit from overriding it.
    storage.nvmeQueueRequests = null;
  };

  # Builds run SCHED_IDLE: full speed on an otherwise idle machine, but they only get
  # CPU time that games and interactive apps leave unused.
  nix.daemonCPUSchedPolicy = "idle";

  nix.settings = {
    # Up to 4 builds at once, each allowed all 24 threads (cores = 0), so a
    # single big build such as the kernel is not throttled to a fraction of the
    # CPU. Oversubscription is harmless here because builds run SCHED_IDLE
    # (daemonCPUSchedPolicy above). The real limit is RAM: if several heavy
    # C++/LTO builds ever run together and memory gets tight, lower max-jobs
    # rather than cores.
    max-jobs = lib.mkForce 4;
    cores = lib.mkForce 0;

    # Enable system features for better performance based on the CPU features
    system-features = [
      "nixos-test"
      "benchmark"
      "kvm"
      "big-parallel"
      "gccarch-arrowlake"
      "gccarch-x86-64-v3"
    ];
  };

  boot = {
    initrd.availableKernelModules = [
      "zfs" # ZFS root with encryption
      "nvme" # NVMe boot drive
      "xhci_pci" # USB 3.x controller
      "usbhid" # USB keyboard (backup for ZFS password entry)
    ];
    initrd.kernelModules = [
      # MEI modules for i915 HuC authentication and GSC firmware (hardware video accel)
      # Load before i915 so GSC is ready when i915 initializes
      "mei"
      "mei_me"
      "mei_gsc_proxy"
      "i915"
    ];
    blacklistedKernelModules = [
      # NVIDIA conflicts
      "nouveau" # prevent conflicts with nvidia driver
      "nvidiafb"
      "rivafb"

      # TUXEDO platform conflicts
      "uniwill_laptop" # prevent conflicts with tuxedo_keyboard and tuxedo_io
      "asus_wmi" # prevent conflicts with tuxedo_keyboard and tuxedo_io
      "eeepc_wmi" # gets autoloaded by WMI GUIDs; spams "Unknown symbol ... asus_wmi_*" if asus_wmi is blocked

      # Hardware-specific issues
      "spd5118" # causes resume errors: spd5118_resume returns -6

      # Retain i915 for the existing display/suspend workarounds.
      "xe"

      # Not needed on Intel systems
      "qrtr" # Qualcomm IPC Router - not needed on Intel

      # Legacy/unused ACPI modules
      "acpi_pad" # legacy processor aggregator - not needed on modern Intel

      # Unused subsystems
      "mac_hid" # HID emulation for non-HID devices - not needed
      "intel_vpu" # Arrow Lake NPU - not using AI acceleration
      "snd_seq_dummy" # ALSA sequencer dummy - not doing MIDI
      "autofs4" # automounting - not using autofs service
      "dmi_sysfs" # DMI sysfs interface - not needed

      # Input: legacy emulation (optional)
      "joydev" # joystick/gamepad events via /dev/input/js*
      "mousedev" # PS/2 mouse emulation via /dev/input/mouse*

      # CPU thermal: aggressive idle injection (optional)
      "intel_powerclamp"

      # Device mapper: not needed (using ZFS, not LVM/LUKS)
      "dm_mod"

      # Hardware watchdog: systemd never arms it (RuntimeWatchdogSec=0)
      "iTCO_wdt"
    ];
    kernelModules = [
      "kvm-intel"
      "msr" # /dev/cpu/CPUNUM/msr provides an interface to read and write the model-specific registers (MSRs) of an x86 CPU
      "intel_rapl_msr" # help UCCD see TDP hardware
      "tuxedo_keyboard"
      "tuxedo_io"
    ];
    extraModulePackages = with config.boot.kernelPackages; [
      tuxedo-drivers # TUXEDO-specific drivers
      # r8125 removed - r8169 (in-kernel) works fine for RTL8125 2.5GbE
    ];

    # TUXEDO-specific: kernel parameters
    kernelParams = [
      # ACPI / keyboard
      "acpi_enforce_resources=lax" # Allow legacy driver access to ACPI resources; fixes non-compliant SW_LID implementations on some laptops

      # Modern standby / suspend
      # Use s2idle (S0ix / modern standby) instead of deep (S3).
      # The silicon could do S3: Intel's 200S/200HX datasheet (doc 832586) lists
      # S0ix, S3, S4, S5, and this BIOS advertises _S3 ("ACPI: PM: (supports S0 S3 S4 S5)",
      # mem_sleep offers deep). But TUXEDO only validates s2idle on Core Ultra, and the
      # whole NVIDIA suspend setup (NVreg_EnableS0ixPowerManagement etc.) is built for S0ix.
      # See: https://www.tuxedocomputers.com/en/Power-management-with-suspend-for-current-hardware.tuxedo
      "mem_sleep_default=s2idle"

      # Intel Xe / i915 binding for Meteor Lake / Arrow Lake
      #"i915.force_probe=!7d67" # Prevent old i915 driver from binding this GPU
      #"xe.force_probe=7d67" # Force the new xe driver to bind the Meteor Lake device (PCI ID 7d67)

      # Intel i915 params:
      #"i915.enable_fbc=0"   # FBC compresses static regions of the framebuffer so the display engine reads less from main memory each refresh. At 2560x1600@300Hz that's non-trivial bandwidth shared with everything else on RAM. Mature on MTL, no errors in dmesg.
      "i915.enable_psr=0"
      "i915.enable_dc=0"
      # "i915.enable_sagv=0"    # Did not help with PHY refclk error. It governs iGPU memory bandwidth allocation.
      # DMC wakelock is a no-op on this GPU: intel_dmc_wl_sanitize_param() forces it to 0
      # for DISPLAY_VER < 20 (Arrow Lake uses the MTL display IP, ver 14), and it only acts
      # while dynamic DC states are on, which enable_dc=0 already turns off. Setting it
      # just tainted the kernel ("Setting dangerous option enable_dmc_wl").
      #"i915.enable_dmc_wl=1"
      "i915.enable_panel_replay=0" # Disable Panel Replay / PSR2 selective fetch. Some panels/firmware combos misbehave here. Can cause flicker or timing issues.
      "i915.enable_psr2_sel_fetch=0" # Disable PSR2 selective fetch. Some panels/firmware combos misbehave here. Can cause flicker or timing issues.

      # Intel i915: GuC submission + HuC load. This is already the default (-1) here:
      # uc_expand_default_options() picks 3 for every Gen12+ platform except TGL/RKL/ADL-S.
      # Setting it explicitly only tainted the kernel ("Setting dangerous option enable_guc").
      #"i915.enable_guc=3"

      # Kernel log buffer (2MB is enough for reduced logging)
      "log_buf_len=2M"

      # Intel Hybrid Performance: Enable 'active' mode to use Hardware P-States (HWP).
      # This offloads frequency scaling to the CPU's internal Thread Director for 
      # microsecond-fast P/E-core switching. Userspace (UCCD) now influences behavior 
      # via Energy Performance Preference (EPP) hints rather than direct scaling.
      "intel_pstate=active"

      # Select full kernel preemption via PREEMPT_DYNAMIC: lets higher‑prio tasks preempt most kernel code -> lower latency/better interactivity, small throughput/overhead cost.
      "preempt=full"

      # zswap is on by default in this kernel. With zram as the only swap it would
      # compress pages a second time before they reach zram.
      "zswap.enabled=0"

      # Prefer THP madvise for desktop/gaming workloads.
      "transparent_hugepage=madvise"

      # Disable split lock detection - some games/apps trigger split locks causing micro-stutter
      "split_lock_detect=off"

      # TEO (Timer Events Oriented) cpuidle governor: better idle-state predictions
      # than `menu` on tickless kernels — wakes faster from shallow C-states,
      # reducing interactive/gaming latency.
      "cpuidle.governor=teo"

      # PCIe ASPM: prioritize latency over power saving while awake.
      # This blocks S0ix, so stellaris-aspm-sleep / stellaris-aspm-resume (below)
      # switch to powersupersave for the duration of each suspend.
      "pcie_aspm.policy=performance"

      # NVMe: force PS0-only (disable APST sleep states) for zero-latency IO.
      #
      # Power states on this drive (Samsung 9100 PRO), via
      #   sudo nvme id-ctrl /dev/nvme0 | grep -E "^ps |^ +(en|ex)_lat"
      #   ps0-2  operational      8.70W max   exit  0.6ms
      #   ps3    non-operational  0.05W       exit 12.5ms
      #   ps4    non-operational  0.005W      exit   46ms
      #
      # ps4 costs 46ms on the first IO after idle for essentially no extra
      # saving over ps3 (0.045W). Allowing ps3 only (=20000) would reclaim
      # roughly 1W of idle draw at a 12.5ms worst case — but this machine is a
      # desktop replacement that runs on AC ~99% of the time, so that saving is
      # never collected and the latency is not worth trading for it.
      #
      # NOTE: an earlier revision of this comment justified the setting with
      # "fixes IO PSI spikes". That was wrong — /proc/pressure/io "full" reads
      # ~97% on this host even with a completely idle disk; see the PSI caveat
      # in nixos/modules/services.nix. The real justification is the ps4 exit
      # latency above.
      #
      # Does not affect suspend/lid-close (S0ix/S3 uses a separate sequence).
      "nvme_core.default_ps_max_latency_us=0"

      # Boot / quiet
      "quiet"

      # Lockup watchdogs off: the hard lockups they were kept for came from NVIDIA
      # RTD3 and the xe driver, both disabled. Frees a perf counter and stops the
      # periodic NMI on every core.
      "nowatchdog"
      "nmi_watchdog=0"

      # Security mitigations off for performance (use only on trusted single-user systems)
      "mitigations=off"

      # Enable SysRq key for debugging/recovery
      "sysrq_always_enabled=1"

      # Disable audit subsystem
      "audit=0"

      # Classic network interface naming (eth0, wlan0)
      "net.ifnames=0"

      # Timer/clock optimizations
      #"tsc=reliable"
      #"clocksource=tsc"

      # Workqueue: disable power-efficient mode for lower latency
      #"workqueue.power_efficient=0"

      # RCU: expedited grace periods for faster synchronization
      #"rcupdate.rcu_expedited=1"
    ];

    # --- extra kernel module options (goes into /etc/modprobe.d/nixos.conf) ---#
    # Keep this minimal: ONLY 'options' lines and no stray prose (avoid multi-line comment blocks that might confuse parsing).
    extraModprobeConfig = ''
      # Virtualization
      options kvm_intel nested=1

      # Wi-Fi / power
      options iwlmvm power_scheme=1
      options iwlwifi power_save=0 uapsd_disable=1

      # i915: ensure MEI is up before i915 tries to authenticate HuC via GSC
      softdep i915 pre: mei mei_me mei_gsc_proxy

      # TUXEDO keyboard module: set these as module options (NOT kernel cmdline)
      options tuxedo_keyboard kbd_backlight_mode=0

      # asus_wmi is being autoloaded via a WMI GUID match from the ACPI tables. Prevent it from loading.
      # Note: /bin/true doesn't exist in NixOS, use /run/current-system/sw/bin/true
      install asus_wmi /run/current-system/sw/bin/true
      install eeepc_wmi /run/current-system/sw/bin/true

      # ZFS ARC tuning for 96GB RAM
      # Cap ARC at 32GB, leaving ~64GB for apps/games.
      #
      # Was 16GB. Measured with that cap: ARC sat pinned at exactly c_max
      # (arcstats size == c_max) with a 96.4% hit rate, while ~42GB of RAM was
      # free and ZRAM usage was 0B — a saturated cache next to idle memory.
      #
      # This is a modest cache-hit improvement, not a fix for IO stalls: the
      # device is only ~0.2% busy under normal use. See the PSI caveat in
      # nixos/modules/services.nix before "optimising" IO on this host.
      #
      # Verify headroom after changing:
      #   awk '/^size|^c_max/ {print $1, $3}' /proc/spl/kstat/zfs/arcstats
      options zfs zfs_arc_max=34359738368

      # ZFS vdev queue limits for the Samsung 9100 Pro, picked with fio on uncached data
      # (2026-10-16). sync_read 10->32: 4K random reads at 64 threads 261K->640K IOPS,
      # 128K at 64 threads +18%, no change at low thread counts; 64 adds nothing.
      # async_read (prefetch) 3->32: sequential reads +24% (1 stream) / +23% (4 streams).
      # Left at default on purpose: async_write 40 cut random reads under a 500 MB/s
      # background writer by 14% and doubled their p99, and showed no write gain (writes
      # are CPU-bound); sync_write 32 lowered fsync IOPS at 32 threads; zfetch_max_distance
      # 256M and aggregation_limit_non_rotating 1M changed nothing.
      options zfs zfs_vdev_sync_read_min_active=32 zfs_vdev_sync_read_max_active=32 zfs_vdev_async_read_max_active=32
    '';
  };

  hardware = {
    # enable firmware with a license allowing redistribution
    enableRedistributableFirmware = lib.mkForce true;

    # enable all firmware regardless of license
    enableAllFirmware = lib.mkForce true;

    # enable CPU microcode updates
    cpu.intel.updateMicrocode = lib.mkForce true;

    # Enable general graphics acceleration (required for hybrid setups)
    graphics = {
      enable = true;
      enable32Bit = true; # For Steam and other 32-bit apps
      extraPackages = with pkgs; [
        intel-media-driver # LIBVA_DRIVER_NAME=iHD
        vpl-gpu-rt # For Intel QSV (Quick Sync Video)
        libvdpau-va-gl # VDPAU -> Intel VA-API for VDPAU_DRIVER=va_gl
      ];
      extraPackages32 = [
        pkgs.driversi686Linux.intel-media-driver
        pkgs.pkgsi686Linux.libvdpau-va-gl
      ];
    };

    # Enable Bluetooth
    bluetooth.enable = true;

    # TUXEDO-specific: drivers, Keyboard lighting and fan control (from nixpkgs)
    tuxedo-drivers.enable = true;
    tuxedo-rs = {
      # Important: disable tuxedo-rs and tailor-gui to avoid conflict with tuxedo-drivers and ucc
      enable = lib.mkForce false;
      tailor-gui.enable = lib.mkForce false; # GUI for TUXEDO Control Center equivalent
    };
  };

  # Use Wayland SDDM with kwin_wayland compositor
  # X11 mode has NixOS module bugs (empty CompositorCommand causes sddm-helper-start-wayland crash)
  # Force Intel GPU for the greeter to avoid NVIDIA issues
  services.displayManager.sddm.wayland.enable = lib.mkForce true;

  # Enable Uniwill Control Center
  # https://github.com/nanomatters/ucc
  services.uccd = {
    enable = true;
  };

  boot.loader.timeout = lib.mkForce 1;

  services.xserver = {
    # Enable Intel & NVIDIA driver in XServer
    videoDrivers = [
      "modesetting"
      "nvidia"
    ];

    # Set DPI to 147
    dpi = 147; # Stellaris 16 2560x1600 ~188PPI logical 147 @150%
  };

  services.thermald.enable = lib.mkForce false; # Thermal management

  services.auto-cpufreq.enable = lib.mkForce false; # Disable if using TLP / TCCD / UCCD

  # Make sure nothing else fights TLP
  # default is `on` on Gnome / KDE, and prevents using tlp:
  # https://discourse.nixos.org/t/cant-enable-tlp-when-upgrading-to-21-05/13435
  services.power-profiles-daemon.enable = lib.mkForce false;

  powerManagement = {
    enable = lib.mkForce true;
    powertop.enable = lib.mkForce false;
  };

  # Prevent double-suspend race after resume.
  # Problem: On resume, user.slice thaws before nvidia-resume completes. KWin tries
  # atomic modeset immediately, gets "Permission denied", DPMS-on fails. PowerDevil
  # sees no display activity and re-suspends within 1 second — freezing the Plasma panel.
  # Fix: Hold a block sleep inhibitor for 15s after resume, giving GPU time to reinitialize.
  systemd.services.post-resume-inhibit = {
    description = "Block sleep for 15s after resume to prevent double-suspend race";
    after = [ "suspend.target" "hibernate.target" "hybrid-sleep.target" ];
    wantedBy = [ "suspend.target" "hibernate.target" "hybrid-sleep.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "post-resume-inhibit" ''
        exec ${pkgs.systemd}/bin/systemd-inhibit \
          --what=sleep \
          --who="post-resume-inhibit" \
          --why="Stabilizing GPU after resume" \
          --mode=block \
          ${pkgs.coreutils}/bin/sleep 15
      '';
    };
  };

  # Recover KWin display output after suspend resume.
  # Even with the inhibitor above, KWin's initial modeset attempt fails because the
  # NVIDIA driver isn't ready yet. KWin doesn't retry automatically, leaving the
  # display in a broken DRM state (panel frozen, DPMS stuck off).
  # Fix: After nvidia-resume completes, force DPMS on and tell KWin to reconfigure.
  systemd.services.kwin-resume-recovery = {
    description = "Recover KWin display output after suspend resume";
    after = [
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
      "nvidia-resume.service"
    ];
    wantedBy = [ "suspend.target" "hibernate.target" "hybrid-sleep.target" ];
    path = with pkgs; [ systemd util-linux gawk procps kdePackages.libkscreen ];
    serviceConfig = {
      Type = "oneshot";
      ExecStartPre = "${pkgs.coreutils}/bin/sleep 3";
      ExecStart = pkgs.writeShellScript "kwin-resume-recovery" ''
        # Find the graphical user session (seat0 = local display)
        read -r _ uid user _ <<< "$(loginctl list-sessions --no-legend | awk '/seat0/ {print; exit}')"
        [ -z "$user" ] && { echo "No graphical session found"; exit 0; }

        # Only KWin can be recovered this way. Skip other sessions (e.g. Hyprland),
        # where kscreen-doctor aborts and leaves a coredump.
        kwin_pid=$(pgrep -u "$uid" -f '/bin/kwin_wayland( |$)' | head -n1)
        [ -z "$kwin_pid" ] && { echo "KWin not running for user=$user, skipping"; exit 0; }

        # Use the socket KWin was started with instead of assuming wayland-0
        socket=$(tr '\0' '\n' < "/proc/$kwin_pid/cmdline" | awk 'prev == "--socket" { print; exit } { prev = $0 }')
        socket=''${socket:-wayland-0}
        [ -S "/run/user/$uid/$socket" ] || { echo "Wayland socket $socket missing, skipping"; exit 0; }

        env_args=(
          "XDG_RUNTIME_DIR=/run/user/$uid"
          "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus"
          "WAYLAND_DISPLAY=$socket"
          "QT_QPA_PLATFORM=wayland"
        )

        echo "Recovering KWin display for user=$user uid=$uid"

        # Force DPMS on (display may be stuck off after failed modeset)
        if runuser -u "$user" -- env "''${env_args[@]}" kscreen-doctor --dpms on 2>&1; then
          echo "kscreen-doctor --dpms on succeeded"
        else
          echo "kscreen-doctor --dpms on failed (non-fatal)"
        fi

        # Tell KWin to re-read and re-apply output configuration
        if runuser -u "$user" -- env "''${env_args[@]}" busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure 2>&1; then
          echo "KWin reconfigure succeeded"
        else
          echo "KWin reconfigure failed (non-fatal)"
        fi
      '';
    };
  };

  # On hybrid CPUs (P/E-cores), irqbalance can be a win or a loss depending on workload/power goals.
  # Keep it off by default for laptop power behavior, but make it easy to A/B test via a specialisation.
  services.irqbalance.enable = lib.mkDefault false;

  # Retain the existing earlyoom policy for 96 GB RAM + 25% logical ZRAM.
  services.earlyoom = {
    enable = lib.mkForce false;
  };

  # Enable the usbmuxd ("USB multiplexing daemon") service. This daemon is in charge of multiplexing connections over USB to an iOS device.
  services.usbmuxd.enable = true;

  # Enable printing
  services.printing = {
    enable = true;
    drivers = with pkgs; [
      cups-filters
      cups-browsed
    ];
  };

  # Network printer in the basement. The MFC-J5955DW speaks BR-Script3 (PostScript)
  # natively, so CUPS' built-in generic PostScript PPD is enough; jobs go to the
  # raw JetDirect socket since IPP (631) is disabled on the device.
  hardware.printers = {
    ensureDefaultPrinter = "Brother_MFC-J5955DW";
    ensurePrinters = [
      {
        name = "Brother_MFC-J5955DW";
        description = "Brother MFC-J5955DW";
        location = "basement";
        deviceUri = "socket://192.168.2.249:9100";
        model = "drv:///sample.drv/generic.ppd";
        ppdOptions = {
          PageSize = "A4";
          Option1 = "True"; # duplexer installed
          Duplex = "None";
        };
      }
    ];
  };

  # Disable VirtualBox service to avoid hardware related stability issues
  virtualisation.virtualbox.host.enable = lib.mkForce false;
  virtualisation.virtualbox.host.enableExtensionPack = lib.mkForce false;

  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "iHD"; # Force intel-media-driver; Quick Sync decode/encode
    VDPAU_DRIVER = "va_gl"; # Forces Intel via VAAPI; VDPAU → VAAPI fallback
    __GLX_VENDOR_LIBRARY_NAME = "mesa"; # Mesa GLX (avoid Nouveau/NVIDIA proprietary)
    ANV_ENABLE_PIPELINE_CACHE = "1"; # Intel Vulkan pipeline cache
    # NIXOS_OZONE_WL is set system-wide in nixos/modules/kde.nix
    # mesa_glthread = "true"; # Disabled: causes KWin CPU spikes with Intel Xe driver
    # Don't set PRIME/NVIDIA variables globally - let apps default to Intel
    # Steam and other apps can override these as needed

    # KWin Wayland fixes for Intel Xe (Arrow Lake)
    # https://bugs.kde.org/show_bug.cgi?id=513296
    # Increase safety margin to give Xe driver more time for atomic commits (default 1000µs)
    # Higher value = more latency but fewer "Device or resource busy" errors
    #KWIN_DRM_OVERRIDE_SAFETY_MARGIN = "3000";
    # KWIN_DRM_DEVICES is set via the Plasma session env directory below, not here.
  };

  # KWin GPU priority: Intel first, so the iGPU is the primary render device and
  # the dGPU is only used on demand via PRIME offload (nvidia-offload / Steam).
  # NVIDIA is still listed so outputs wired to it can scan out, and so a GPU
  # hot-plugged after login is not filtered out (KWin gates hot-plugged GPUs on
  # this list too; see KWin MR !1270). A device that cannot be opened is only a
  # warning in KWin's DRM backend - init fails only when no device opens at all.
  #
  # This must NOT be a systemd.user.services drop-in: NixOS gives every unit a
  # default `path`, so the generated drop-in emits Environment="PATH=..." that
  # replaces the user manager's PATH. kwin_wayland_wrapper resolves the
  # kwin_wayland binary by bare name, so it then never spawns the compositor and
  # hangs holding wayland-0.lock, breaking every subsequent login.
  #
  # startplasma sources $XDG_CONFIG_DIRS/plasma-workspace/env/*.sh before
  # launching kwin and imports the result into the systemd user manager, so this
  # is applied to the compositor without going stale.
  environment.etc."xdg/plasma-workspace/env/10-kwin-drm-devices.sh".text = ''
    export KWIN_DRM_DEVICES=/dev/dri/card-intel:/dev/dri/card-nvidia
  '';

  # Keep DRM warnings visible while investigating the missing 300 Hz mode and
  # suspend behavior. The 300 Hz panel currently exposes only 240 Hz via i915.

  # HiDPI fixes => https://github.com/NixOS/nixos-hardware/blob/3f7d0bca003eac1a1a7f4659bbab9c8f8c2a0958/common/hidpi.nix
  console.font = lib.mkDefault "${pkgs.terminus_font}/share/consolefonts/ter-v32n.psf.gz";
  console.earlySetup = lib.mkDefault true;

  # Host-specific device and wake policy. Include bind because the NHI driver
  # enables wakeup during probe, after the device add event.
  services.udev.extraRules = lib.mkAfter ''
    # Tell ModemManager to ignore WiFi interfaces (fixes "Missing port probe" warnings)
    ACTION=="add|change", SUBSYSTEM=="net", KERNEL=="wlan*", ENV{ID_MM_DEVICE_IGNORE}="1"

    # Disable barrel-jack AC adapter wake without disabling EC wake events globally.
    # Lid-open resume depends on EC events, so do not use acpi.ec_no_wakeup=1.
    ACTION=="add|change", SUBSYSTEM=="power_supply", KERNEL=="AC0", ATTR{type}=="Mains", ATTR{power/wakeup}="disabled"

    # Same for USB-C PD chargers: ucsi_acpi registers one power supply per USB-C
    # connector with wakeup enabled, so plugging a charger in (or out) during
    # s2idle woke the laptop via power_supply_changed() -> pm_stay_awake().
    ACTION=="add|change", SUBSYSTEM=="power_supply", KERNEL=="ucsi-source-psy-*", ATTR{power/wakeup}="disabled"

    # Disable Thunderbolt wakeup to prevent spurious S0ix wakes (GPE46)
    # TB4 USB Controller and NHI
    ACTION=="add|bind|change", SUBSYSTEM=="pci", KERNEL=="0000:00:0d.0", ATTR{power/wakeup}="disabled"
    ACTION=="add|bind|change", SUBSYSTEM=="pci", KERNEL=="0000:00:0d.2", ATTR{power/wakeup}="disabled"
    # TB4 PCIe Root Ports
    ACTION=="add|bind|change", SUBSYSTEM=="pci", KERNEL=="0000:00:07.0", ATTR{power/wakeup}="disabled"
    ACTION=="add|bind|change", SUBSYSTEM=="pci", KERNEL=="0000:00:07.1", ATTR{power/wakeup}="disabled"

    # Disable PCH xHCI wakeup (all 3 USB-A ports + USB 2.0 lines of the USB-C port).
    # A charging iPhone periodically drops its USB link, which woke the laptop
    # from s2idle with the lid closed (GPE46). Lid, power button and the internal
    # keyboard still wake; external USB input devices no longer do.
    ACTION=="add|bind|change", SUBSYSTEM=="pci", KERNEL=="0000:80:14.0", ATTR{power/wakeup}="disabled"

    # Stable DRM symlinks for KWin/SDDM Wayland (avoid ':' in names; KWIN_DRM_DEVICES uses ':' as a separator)
    SUBSYSTEM=="drm", KERNEL=="card*", KERNELS=="0000:00:02.0", SYMLINK+="dri/card-intel"
    SUBSYSTEM=="drm", KERNEL=="card*", KERNELS=="0000:02:00.0", SYMLINK+="dri/card-nvidia"
  '';

  # Reapply the wake policy immediately before every sleep, even if a driver
  # or userspace component changed it after device binding or a previous resume.
  systemd.services.stellaris-sleep-wake-policy = {
    description = "Apply Stellaris wake-source policy before sleep";
    wantedBy = [ "sleep.target" ];
    before = [ "sleep.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      # 00:0d.x / 00:07.x: Thunderbolt 4 (USB-C SuperSpeed/TB lanes)
      # 80:14.0: PCH xHCI (3x USB-A + USB-C USB 2.0 lines)
      for device in 0000:00:0d.0 0000:00:0d.2 0000:00:07.0 0000:00:07.1 0000:80:14.0; do
        wakeup="/sys/bus/pci/devices/$device/power/wakeup"
        if [ -f "$wakeup" ]; then
          echo disabled > "$wakeup"
        fi
      done
      # AC0: barrel jack, ucsi-source-psy-*: USB-C PD chargers
      for wakeup in /sys/class/power_supply/AC0/power/wakeup /sys/class/power_supply/ucsi-source-psy-*/power/wakeup; do
        if [ -f "$wakeup" ]; then
          echo disabled > "$wakeup"
        fi
      done
    '';
  };

  # S0ix needs PCIe L1 substates. With pcie_aspm.policy=performance (kernelParams)
  # the platform never reached SLP_S0 during s2idle: 14 of 14 suspends had
  # /sys/power/suspend_stats/total_hw_sleep = 0, and intel_pmc_core reported
  # "CPU did not enter SLP_S0" with SPA_PGD0_PG_STS (PCH PCIe cluster A, SD reader)
  # not power gated. With powersupersave the same 120 s test suspend spent 117.8 s
  # in hardware sleep (2026-11-25). Keep performance while awake and switch only
  # around suspend.
  # Verify after a suspend: cat /sys/power/suspend_stats/last_hw_sleep (µs, must be > 0)
  systemd.services.stellaris-aspm-sleep = {
    description = "Switch PCIe ASPM to powersupersave before sleep for S0ix";
    wantedBy = [ "sleep.target" ];
    before = [ "sleep.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      echo powersupersave > /sys/module/pcie_aspm/parameters/policy
    '';
  };

  systemd.services.stellaris-aspm-resume = {
    description = "Restore PCIe ASPM performance policy after resume";
    after = [
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
      "nvidia-resume.service"
    ];
    wantedBy = [ "suspend.target" "hibernate.target" "hybrid-sleep.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      echo performance > /sys/module/pcie_aspm/parameters/policy
    '';
  };

  # Pin the NVMe link (root port 00:06.0 -> Samsung 9100 PRO) to Gen4.
  # At Gen5 the link came back marginal after some resumes and logged ~9000
  # correctable receiver errors per second (RxErr: one AER interrupt each, plus a
  # link-level replay) until the next suspend retrained it: Dec 2 20:24 to Dec 3
  # 01:38 (~171M errors) and Dec 5 00:09 to 01:23. Storms began once S0ix worked
  # again (2026-11-25): the BIOS sets StorageD3Enable ("platform quirk: setting
  # simple suspend"), so every s2idle powers the drive off and the link trains
  # from scratch on resume. No firmware fix is available on Linux (9100 PRO
  # updates are Magician-only) and the BIOS has no PCIe speed option.
  #
  # Cost: uncached sequential reads, 8 jobs, 3 s (fio, 2026-12-13) gave 7.16 GB/s
  # at Gen4 and 8.81 GB/s at Gen5. Only large parallel uncached reads reach that
  # ceiling: ARC serves ~99.5% of reads, and 4 streams managed 4.1 GB/s at Gen5.
  #
  # The link can retrain at full speed during resume, so check after every resume.
  # Ordered after stellaris-aspm-resume: both modify the port's Link Control register.
  # Verify: cat /sys/bus/pci/devices/0000:01:00.0/current_link_speed (16.0 GT/s)
  #         awk '$1 == "RxErr"' /sys/bus/pci/devices/0000:00:06.0/aer_dev_correctable
  systemd.services.stellaris-nvme-gen4 = {
    description = "Pin the NVMe PCIe link to Gen4";
    wantedBy = [ "multi-user.target" "suspend.target" "hibernate.target" "hybrid-sleep.target" ];
    after = [
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
      "stellaris-aspm-resume.service"
    ];
    path = [ pkgs.pciutils ];
    serviceConfig.Type = "oneshot";
    script = ''
      speed=/sys/bus/pci/devices/0000:01:00.0/current_link_speed
      if [ "$(cat "$speed")" != "16.0 GT/s PCIe" ]; then
        setpci -s 0000:00:06.0 CAP_EXP+0x30.w=0x4:0xf   # Target Link Speed: 16 GT/s
        setpci -s 0000:00:06.0 CAP_EXP+0x10.w=0x20:0x20 # Retrain Link
        sleep 1
        echo "NVMe link now at $(cat "$speed")"
      fi
    '';
  };

}
