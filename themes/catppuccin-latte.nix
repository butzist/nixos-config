# Catppuccin Latte theme: the light counterpart to ubuntu-catppuccin. Uses the
# same Kispi staircase wallpaper as work, so the presenter account matches the
# host's look apart from the light palette.
{pkgs, ...}: let
  mkTheme = import ./mk-theme.nix;
  kispiWallpaper = import ../wallpapers/kispi-staircase.nix {inherit pkgs;};
in
  mkTheme {
    base16Scheme = "${pkgs.base16-schemes}/share/themes/catppuccin-latte.yaml";
    image = "${kispiWallpaper}";
    polarity = "light";

    cursor = {
      package = pkgs.banana-cursor;
      name = "Banana";
      size = 28;
    };

    fonts = {
      serif = {
        package = pkgs.liberation_ttf;
        name = "Liberation Serif";
      };

      sansSerif = {
        package = pkgs.ubuntu-classic;
        name = "Ubuntu";
      };

      monospace = {
        package = pkgs.nerd-fonts.fira-code;
        name = "FiraCode Nerd Font";
      };
    };

    opacity = {
      terminal = 0.9;
      applications = 0.9;
    };

    iconTheme = {
      package = pkgs.adwaita-icon-theme;
      name = "Adwaita";
    };
  }
