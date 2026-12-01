{tack, ...}: {
  imports = [
    ../shared-modules/sources.nix
    ../todos
    tack.nix-webauthn.nixosModules.default
    tack.home-manager.nixosModules.home-manager
    tack.agenix.nixosModules.default
    tack.stylix.nixosModules.stylix
    tack.freetoken.nixosModules.freetoken
    ./boot.nix
    ./noctalia.nix
    ../shared-modules/ssh-keys.nix
    ../shared-modules/tailscale.nix
  ];

  # WebAuthn credentials for the whole system: the portal backend, the
  # patched xdg-desktop-portal and the portals.conf mapping live in
  # butzist/nix-webauthn. Hosts do not need per-host configuration.
  services.credentialsd.enable = true;

  home-manager = {
    useUserPackages = true;
    backupFileExtension = "backup";
  };

  # The stylix home module is imported for every user via home-modules/default.nix.
  # Without this, the NixOS module would inject it again through home-manager.sharedModules.
  stylix.homeManagerIntegration.autoImport = false;
}
