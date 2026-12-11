# Pure, warning-only deferred upgrades. Conditions must be derivable from
# pinned sources or local repo state: nixos-rebuild evaluates them in pure mode,
# so live network probing does not belong here.
{
  lib,
  pkgs,
  ...
}: let
  pins = builtins.readFile ../.tack/pins.toml;
  lock = builtins.fromJSON (builtins.readFile ../.tack/pins.lock.json);

  # The ez-configs pin is patched to use stdenv.hostPlatform (see
  # .tack/patches/ez-configs). `patched` is the applied tree, so drop it to
  # inspect the unpatched upstream the patch targets. This is a narHash-pinned
  # fetch from the lock, not a live upstream probe; `&&` below skips it once
  # the patch is gone.
  ezConfigsPatchListed = lib.hasInfix "ez-configs-hostplatform.patch" pins;
  ezConfigsUpstream = builtins.fetchTree (removeAttrs lock."ez-configs" ["patched"]);
  ezConfigsModule = ezConfigsUpstream.outPath + "/flake-module.nix";
  ezConfigsUpstreamFixed =
    if !builtins.pathExists ezConfigsModule
    then true
    else let
      src = builtins.readFile ezConfigsModule;
    in
      !(lib.hasInfix "stdenv.isDarwin" src) && !(lib.hasInfix "stdenv.isLinux" src);
in [
  {
    name = "ez-configs-hostplatform";
    when = ezConfigsPatchListed && ezConfigsUpstreamFixed;
    message = ''
      TODO(ez-configs-hostplatform): ez-configs upstream no longer uses stdenv.isDarwin/isLinux.
      Run `just update` (or `tack update ez-configs`); tack drops patches whose upstream already has them.
      If the patch is still listed afterwards, remove it with
      `tack patch rm ez-configs patches/ez-configs/ez-configs-hostplatform.patch`.
    '';
  }
]
