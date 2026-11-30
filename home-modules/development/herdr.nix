{
  config,
  sources,
  lib,
  pkgs,
  ...
}: let
  colors = config.lib.stylix.colors;
  hex = name: "#${colors.${name}}";

  herdr = sources.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr;
  herdrAuthProxy = sources.herdr-auth-proxy.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # A server spawned by the TUI inherits the terminal's cgroup, so closing the
  # terminal takes the server and every pane with it. `herdr-start` runs the
  # default-session server as its own unit (see below) and then attaches the
  # TUI. Other cases (named sessions, remote clients, CLI subcommands) use the
  # plain `herdr` binary.
  herdrStart = pkgs.writeShellScriptBin "herdr-start" ''
    set -euo pipefail

    herdr=${lib.getExe herdr}
    systemctl=${lib.getExe' pkgs.systemd "systemctl"}

    if ! "$systemctl" --user start herdr-service.service; then
      echo "herdr-start: could not start herdr-service.service; if a server is" >&2
      echo "herdr-start: already running outside it, stop it with 'herdr server stop'" >&2
      exit 1
    fi
    socket="''${XDG_CONFIG_HOME:-$HOME/.config}/herdr/herdr.sock"
    for _ in $(seq 1 100); do
      if [ -S "$socket" ]; then
        break
      fi
      sleep 0.1
    done
    if [ ! -S "$socket" ] || ! "$systemctl" --user is-active --quiet herdr-service.service; then
      echo "herdr-start: herdr-service.service is not serving $socket" >&2
      exit 1
    fi

    exec "$herdr" "$@"
  '';

  # `systemctl stop` takes the proxy down with the service cgroup
  # (KillMode=mixed); also stop a proxy left over from an earlier/manual run.
  herdrStop = pkgs.writeShellScriptBin "herdr-stop" ''
    set -euo pipefail

    systemctl=${lib.getExe' pkgs.systemd "systemctl"}
    "$systemctl" --user stop herdr-service.service
    ${lib.getExe' herdrAuthProxy "herdr-auth-proxy"} stop >/dev/null 2>&1 || true
  '';

  # Herdr's "terminal" base theme already follows the terminal palette; the
  # custom tokens pin the remaining UI surfaces to Stylix's base16 scheme.
  herdrConfig = {
    # Notification setup is chosen below, so never show the first-run wizard.
    onboarding = false;

    theme = {
      name = "terminal";
      custom = {
        panel_bg = hex "base00";
        sidebar_bg = hex "base01";
        active_row_bg = hex "base02";
        selection_bg = hex "base02";
        surface0 = hex "base01";
        surface1 = hex "base02";
        surface_dim = hex "base03";
        overlay0 = hex "base03";
        overlay1 = hex "base04";
        text = hex "base05";
        subtext0 = hex "base04";
        accent = hex "base0D";
        red = hex "base08";
        green = hex "base0B";
        yellow = hex "base0A";
        blue = hex "base0D";
        teal = hex "base0C";
        peach = hex "base09";
        mauve = hex "base0E";
      };
    };

    # Mirror the zellij keymap (home-modules/zellij.nix): Super+Alt is the Herdr
    # layer, j/k step through workspaces, h/l through tabs, t/w open a new
    # tab/workspace and q detaches (exits the TUI, leaving the server running).
    # Super+Alt+g takes over from ctrl+b as the prefix.
    keys = {
      prefix = "super+alt+g";

      detach = ["prefix+q" "super+alt+q"];

      previous_workspace = "super+alt+k";
      next_workspace = "super+alt+j";

      previous_tab = ["prefix+p" "super+alt+h"];
      next_tab = ["prefix+n" "super+alt+l"];

      new_tab = ["prefix+c" "super+alt+t"];
      new_workspace = ["prefix+shift+n" "super+alt+w"];
    };

    # Background agents report through the desktop notification service
    # (dunst here; Herdr shells out to notify-send on Linux) instead of
    # covering pane output with in-app toasts.
    ui.toast.delivery = "system";
  };
in {
  # Herdr owns and versions its OpenCode integration with the binary. Install
  # it on activation instead of vendoring its config or copying a store
  # snapshot; the jail does the same at launch.
  home.activation.herdr-opencode-integration = lib.hm.dag.entryAfter ["writeBoundary"] ''
    if [ -x ${herdr}/bin/herdr ]; then
      run mkdir -p "$HOME/.config/opencode"
      run ${herdr}/bin/herdr integration install opencode
    fi
  '';

  # notify-send is what `delivery = "system"` executes on Linux. The proxy
  # package also provides the `herdr-auth` client used to drive gated agents.
  home.packages =
    [herdr herdrStart herdrStop herdrAuthProxy]
    ++ lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [pkgs.libnotify];

  xdg.configFile."herdr/config.toml".source =
    (pkgs.formats.toml {}).generate "herdr-config.toml" herdrConfig;

  # `herdr server` runs in the foreground; `wrap` execs it only after handing
  # it the proxy's bootstrap token, which the server then passes to every pane.
  # `herdr-start` starts this unit on demand and attaches the TUI; `herdr-stop`
  # stops it. `herdr server stop` exits cleanly, so on-failure does not
  # resurrect it.
  systemd.user.services.herdr-service = {
    Unit.Description = "Herdr server behind herdr-auth-proxy";
    Service =
      {
        Type = "exec";
        ExecStart = "${lib.getExe' herdrAuthProxy "herdr-auth-proxy"} wrap -- ${lib.getExe herdr} server";
        ExecStop = "-${lib.getExe herdr} server stop";
        Restart = "on-failure";
        RestartSec = 2;
        KillMode = "mixed";
        TimeoutStopSec = 60;
      }
      # resource-control.nix defines herdr.slice for users that opted into
      # resource accounting; leave everyone else in the default app.slice.
      // lib.optionalAttrs (config.systemd.user.slices ? herdr) {
        Slice = "herdr.slice";
      };
  };
}
