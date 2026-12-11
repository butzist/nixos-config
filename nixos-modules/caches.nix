{...}: {
  # Caches live in the daemon config, not flake.nix: nix-daemon discards
  # client-supplied substituters and public keys from users that are not in
  # trusted-users, which only printed "untrusted substituter" warnings and
  # silently skipped the caches. Declaring them here gives every user the
  # caches without granting anyone trusted-user (root-equivalent) rights.
  nix.settings = {
    extra-substituters = [
      "https://cache.numtide.com"
      "https://cache.nixos-cuda.org"
    ];
    extra-trusted-public-keys = [
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];
  };
}
