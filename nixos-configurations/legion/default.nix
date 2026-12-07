# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{
  pkgs,
  tack,
  ezModules,
  ...
}: {
  imports =
    [
      # Include the results of the hardware scan.
      ./hardware-configuration.nix
      # System Stylix theme: Kispi staircase wallpaper with rose-pine-moon.
      (import ../../themes/kispi-rose-pine-moon.nix {inherit pkgs;}).system
    ]
    ++ (with ezModules; [
      base
      kde
      laptop
      containers
    ])
    ++ [
      tack.lassies-doghouse.nixosModules.collie-serve
    ];

  # Home-manager settings applied to every user on this machine.
  home-manager.sharedModules = [./home.nix];

  # Bootloader, plymouth and kernel package come from nixos-modules/boot.nix.
  # Lanzaboote Secure Boot + TPM2 auto-unlock. Only the root volume is listed:
  # swap is re-encrypted with a random key on every boot (see
  # hardware-configuration.nix), so it has nothing to unlock or enroll. The
  # passphrase keyslot is kept, so a refused TPM falls back to the prompt.
  security.secureBoot = {
    enable = true;
    luksDevices = ["luks-e0024875-92ff-44be-adf2-7e2906bf4d0b"];
  };

  # Early KMS for Plymouth on the AMD iGPU; Nvidia stays offload-only.
  boot.initrd.kernelModules = ["amdgpu"];

  networking.hostName = "legion"; # Define your hostname.

  # Publish the jailed ColliePWA front door on the tailnet. The user service
  # imported from the lassies-doghouse flake serves plain HTTP on 127.0.0.1:8787;
  # this terminates HTTPS on the MagicDNS name and forwards to it. Access:
  # https://legion.baboon-macaroni.ts.net/
  services.collie-serve.enable = true;

  # Let the operator (not only root) talk to tailscaled, so `collie pair` can
  # resolve the MagicDNS URL and draw a scannable QR instead of falling back to
  # a localhost link. This is the same user that already has wheel. List options
  # replace rather than append, so repeat --ssh=false from shared-modules.
  services.tailscale.extraSetFlags = ["--ssh=false" "--operator=work"];

  programs.hyprland = {
    enable = true;
    withUWSM = true;
    xwayland.enable = true;
  };

  hardware = {
    graphics = {
      enable = true;
      enable32Bit = true;
    };
  };

  services.xserver.videoDrivers = [
    "amdgpu"
    "nvidia"
  ];

  hardware.nvidia = {
    open = true;
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = true;

    prime = {
      offload = {
        enable = true;
        enableOffloadCmd = true;
      };

      amdgpuBusId = "PCI:5:0:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "euro";
  };

  # Enable bluetooth manager.
  services.blueman.enable = true;
  # Power the adapter on at boot.
  hardware.bluetooth.powerOnBoot = true;
  # Allow access to I2C bus for display configuration
  hardware.i2c.enable = true;

  # No zram: the swap tier is the random-key LUKS partition in
  # hardware-configuration.nix. A compressed-RAM swap in front of it only
  # competed for RAM on a 32 GiB machine and hid real memory pressure.
  zramSwap.enable = false;

  # Disk-only swap here, so keep page cache around and only swap under real
  # pressure; the kernel default of 60 trades cache away too eagerly.
  boot.kernel.sysctl."vm.swappiness" = 10;

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.work = {
    isNormalUser = true;
    description = "Work";
    extraGroups = [
      "networkmanager"
      "wheel"
      "docker"
      "video"
      "kvm"
      "i2c"
      "dialout"
    ];
    uid = 1000;
    shell = pkgs.bash;
  };

  # Presentation/demo account: no wheel or container access. i2c is for
  # ddcutil on external projectors, video for the GPU devices.
  users.users.presenter = {
    isNormalUser = true;
    description = "Presenter";
    extraGroups = [
      "networkmanager"
      "video"
      "i2c"
    ];
    uid = 1001;
    shell = pkgs.bash;
  };

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    # Baidu Unlimited-SVG (image to SVG). Use the quantized llama.cpp build:
    # the full BF16 Python model wants ~16 GiB of VRAM and this machine has an
    # 8 GiB card, where the GGUF build is the one that fits. The weights and
    # code are fetched at build time, so it runs offline.
    tack.unlimited-svg.packages.${stdenv.hostPlatform.system}.rust
  ];

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.05"; # Did you read the comment?
}
