# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{
  lib,
  pkgs,
  tack,
  ezModules,
  ...
}: let
  # Every file is a separate fetchurl, pinned by the sha256 Hugging Face
  # reports for it (the git-lfs etag for the LFS-tracked ones), symlinked into
  # one directory by linkFarm. Symlinks rather than copies: the shards are
  # 21.8 GiB between them and the store already has them.
  #
  # `model` is given this path rather than the `nvidia/Qwen3.6-35B-A3B-NVFP4`
  # repo id, so the unit serves a fixed set of weights instead of whatever the
  # remote branch points at, and a first start does not have to download 21.8
  # GiB under the service sandbox. Nothing here needs to be writable, so the
  # read-only store is fine.
  freetokenRepo = "nvidia/Qwen3.6-35B-A3B-NVFP4";
  freetokenModel = pkgs.linkFarm "qwen3.6-35b-a3b-nvfp4" (
    lib.mapAttrs
    (
      name: hash:
        pkgs.fetchurl {
          inherit name hash;
          url = "https://huggingface.co/${freetokenRepo}/resolve/main/${name}";
        }
    )
    {
      "config.json" = "sha256-WK76HJ7/eYn0MddI8t3sOURssf0qaazEbihcajewzsw=";
      "configuration.json" = "sha256-wbCdtBkRlRMkfpuLkSxLmJcQbJsgxsrafhB9mTxUNes=";
      "generation_config.json" = "sha256-5wwTbBt43cH7CQW6yOczpNxEjU+FKl3XUUP//HC+VQ4=";
      "hf_quant_config.json" = "sha256-df58yNWDa1hzTgXuZ0I6TOkdYCqq1FyBc6G3WXzVdmM=";
      "model.safetensors.index.json" = "sha256-1nQDpOl5PAuooTa68Us7dux7MsgiJnl4CEiV4H69ij4=";
      "preprocessor_config.json" = "sha256-JyJUUKycZSmHLuGST8sJYv9WNINPgXBA9EQRgRb05RY=";
      "tokenizer.json" = "sha256-X55NSQGpK5l+RjwfRgVQiLbMpcphplItG59kxLuBy0I=";
      "tokenizer_config.json" = "sha256-UYbw3vzX8jI4LH8K680iUtBzu5IaskDkB7euh0XSsps=";
      "video_preprocessor_config.json" = "sha256-d2ivJ8H6+pzJARwdwgBn4D+JFeA7Y1BFUOEdUGaYbRM=";
      "vocab.json" = "sha256-zpm0yymD0RiAbOCot3ejWwk+IAClA+veJYUyhMnfoAM=";
      "chat_template.jinja" = "sha256-6E8yoj/donaJ+GiqShpWIfQRM+UaSNfz78vqKDlXQlk=";
      "model-00001-of-00003.safetensors" = "sha256-BxQcLbkuR7wId3EyzRoDI/rzAOqzp9fBEbwr8HX9oFA=";
      "model-00002-of-00003.safetensors" = "sha256-beqcdZoPlBz54cwVASFrDhB5ZqZskEJQUOIS770FPwI=";
      "model-00003-of-00003.safetensors" = "sha256-l1iHX8VeSVYRZfSkQ0K2VMEjw+JcaBGzSruDVT+xoWQ=";
    }
  );
in {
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

  services.freetoken = {
    enable = false;
    model = "${freetokenModel}";
    settings = {
      "served-model-name" = "qwen3.6-35b-a3b";
      "text-model-only" = true;

      # An 8 GiB card serving a 35B-A3B MoE leaves very little slack: the
      # default 0.9 reserved under a GiB for CUDA graphs and activations. KV is
      # cheap here (~20 KiB/token), so 64k costs ~1.25 GiB total.
      "memory-ratio" = 0.80;
      "kv-reserve-tokens" = 65536;

      # One decode buffer, and only a batch-1 graph capture, instead of two.
      # OpenCode never has more than one request in flight here.
      "max-running-requests" = 1;

      # Prints the real cache/weight breakdown, which is the only way to tell
      # whether a given setting actually landed.
      "enable-cache-report" = true;
    };
  };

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
  ];

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.05"; # Did you read the comment?
}
