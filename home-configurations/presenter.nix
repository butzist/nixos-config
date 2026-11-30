{
  pkgs,
  ezModules,
  ...
}: {
  home.username = "presenter";
  home.homeDirectory = "/home/presenter";

  imports =
    (with ezModules; [
      base
      zen
      kitty
      # Umbriel session with the Noctalia shell. The greeter's default session
      # is Umbriel (nixos-modules/noctalia.nix), so this is what the account
      # boots into.
      noctalia
      # legion's shared home.nix sets wayland.windowManager.hyprland options for
      # every user, which requires this module to be imported. The Hyprland
      # session is available but not the default.
      hyprland
    ])
    ++ [
      # Light theme for a presenter account on an otherwise dark host.
      (import ../themes/catppuccin-latte.nix {inherit pkgs;}).user
    ];

  programs.bash.enable = true;

  # This value determines the home Manager release that your
  # configuration is compatible with. This helps avoid breakage
  # when a new home Manager release introduces backwards
  # incompatible changes.
  #
  # You can update home Manager without changing this value. See
  # the home Manager release notes for a list of state version
  # changes in each release.
  home.stateVersion = "26.05";
}
