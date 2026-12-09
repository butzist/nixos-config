# Jail plumbing for the preconfigured agents.
#
# Vendored from butzist/agent-toolbox (now archived) with only the pieces this
# repo uses: the rtk shell, the default jail permissions, mkAgent/mkJailedAgent
# and the FLAKE_ROOT/Herdr/direnv extras. The sandbox itself still comes from
# jail.nix, pinned as `jail-nix` in .tack/pins.toml. The caller passes `pkgs` so
# the jail, its base tools and the agent package all share one nixpkgs.
{
  pkgs,
  jailNix,
}: let
  inherit (pkgs) lib;

  jail = jailNix.lib.init pkgs;

  # Drop-in shell that pipes each `-c` command through `rtk rewrite`, then runs
  # the rewrite (or the original). Agents that let you override their shell
  # (opencode's `shell`, pi's `shellPath`, goose's `GOOSE_SHELL`, ...) can point
  # at it; agents with a native rtk hook should use that instead.
  # `rtk rewrite` exit codes: 0/3 rewrite, 1 no rewrite, 2 deny.
  mkRtkShell = {rtk ? pkgs.rtk}:
    pkgs.writeShellApplication {
      name = "rtk-shell";
      runtimeInputs = [pkgs.bash rtk];
      text = ''
        if [ "$#" -ge 2 ] && [ "$1" = "-c" ]; then
          cmd="$2"
          shift 2
          rc=0
          rewritten="$(rtk rewrite "$cmd" 2>/dev/null)" || rc=$?
          case "$rc" in
            0|3)
              if [ -n "$rewritten" ]; then
                cmd="$rewritten"
              fi
              ;;
            2)
              printf '%s\n' "''${rewritten:-rtk denied this command}" >&2
              exit 126
              ;;
          esac
          exec bash -c "$cmd" "$@"
        fi
        exec bash "$@"
      '';
    };

  # Default tools inside an agent jail. Deliberately no node/npm.
  defaultBasePackages = with pkgs; [
    bashInteractive
    coreutils
    git
    curl
    wget
    jq
    which
    ripgrep
    gnugrep
    gawkInteractive
    ps
    findutils
    gzip
    unzip
    gnutar
    diffutils
    gnused
    python3
    fd
    tree
    less
    file
  ];

  # Default sandbox permissions: network, shared timezone, isolated session,
  # the default tool packages, and the working dir (rw). `permissions` is a list
  # or `combinators -> list`; callers extend it, e.g.
  # `c: defaultPermissions c ++ [ (c.readonly "/nix/store") ]`.
  defaultPermissions = c: [
    c.network
    c.time-zone
    c.no-new-session
    (c.add-pkg-deps defaultBasePackages)
    c.mount-cwd
  ];

  # Host-side env injection: reads each `envFromFile` path and exports it before
  # exec. Kept out of the agent packages so one env-free package can serve both
  # variants; mkJailedAgent forwards the vars into the jail instead of reading
  # the files there.
  mkEnvFromFile = {
    name,
    package,
    envFromFile ? {},
  }:
    if envFromFile == {}
    then package
    else
      (pkgs.writeShellScriptBin name ''
        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (n: f: ''export ${n}="$(cat ${f})"'') envFromFile
        )}
        exec ${lib.getExe package} "$@"
      '')
      .overrideAttrs (old: {
        meta = (old.meta or {}) // {mainProgram = name;};
      });

  # Build a jail with jail.nix directly. Because the agent is preconfigured (its
  # config is baked into the package) no host config/state dirs are bound: home
  # is a tmpfs, so state is discarded on exit. `envFromFile` vars are read into
  # the host environment by mkEnvFromFile; mkJailedAgent adds the jail.nix
  # try-fwd-env permissions so they are forwarded into the jail.
  #
  # `oomScoreAdjust` makes the agent the kernel OOM killer's first choice: the
  # launcher writes the value to /proc/self/oom_score_adj before bubblewrap
  # starts, and everything in the jail inherits it, so a runaway agent dies
  # before the desktop session does. Only raising the score is possible without
  # privileges; lowering it (negative values) needs CAP_SYS_RESOURCE and would
  # be silently dropped, hence the assertion.
  mkJailedAgent = {
    name,
    package,
    permissions ? defaultPermissions,
    envFromFile ? {},
    oomScoreAdjust ? 1000,
  }:
    assert lib.assertMsg (oomScoreAdjust >= 0 && oomScoreAdjust <= 1000)
    "oomScoreAdjust must be between 0 and 1000: lowering it needs CAP_SYS_RESOURCE"; let
      c = jail.combinators;
      # `permissions` is a list or a `combinators -> list` lambda (see jail.nix).
      # The package's bin is always on PATH: a wrapped agent may bundle extra
      # packages next to itself.
      permList =
        (
          if lib.isFunction permissions
          then permissions c
          else permissions
        )
        # Mark the whole jail as an OOM victim before anything else runs.
        ++ lib.optional (oomScoreAdjust != 0) (c.add-runtime ''
          echo ${toString oomScoreAdjust} > /proc/self/oom_score_adj 2>/dev/null || true
        '')
        ++ [(c.add-path "${lib.getBin package}/bin")]
        # Host-side launchers can append bwrap arguments without rebuilding the
        # agent. The value is split with normal shell word splitting, so paths
        # with spaces are not supported.
        ++ [
          (c.add-runtime ''
            if [ -n "''${JAIL_EXTRA_ARGS:-}" ]; then
              read -r -a jail_extra_args <<< "$JAIL_EXTRA_ARGS"
              RUNTIME_ARGS+=("''${jail_extra_args[@]}")
            fi
          '')
        ];
      fwdPermissions = map (v: c.try-fwd-env v) (lib.attrNames envFromFile);
      jailed = jail name package (permList ++ fwdPermissions);
    in
      mkEnvFromFile {
        inherit name envFromFile;
        package = jailed;
      };

  extras = rec {
    # JAIL_HOME is the path HOME points at inside the jail. Normally it is the
    # host home path; persistHomePermissions can move it to $FLAKE_ROOT/.home.
    jailHome = c: [
      (c.add-runtime ''
        JAIL_HOME="''${JAIL_HOME:-$HOME}"
        export JAIL_HOME
      '')
    ];

    # Persist the jail home at $FLAKE_ROOT/.home when FLAKE_ROOT is set. HOME is
    # changed inside the jail, so config mounts must be rebound into JAIL_HOME
    # (see gitPermissions). Without FLAKE_ROOT the home stays a tmpfs.
    persistHomePermissions = c: [
      (c.add-runtime ''
        JAIL_HOME="$HOME"
        PERSIST_HOME_ARGS=()
        if [ -n "''${FLAKE_ROOT:-}" ] && [ -d "''${FLAKE_ROOT}" ]; then
          FLAKE_ROOT="$(realpath -e "''${FLAKE_ROOT}")"
          export FLAKE_ROOT
          mkdir -p "$FLAKE_ROOT/.home"
          JAIL_HOME="$FLAKE_ROOT/.home"
          PERSIST_HOME_ARGS=(--bind "$JAIL_HOME" "$JAIL_HOME")
          RUNTIME_ARGS+=(--setenv HOME "$JAIL_HOME")
        fi
        export JAIL_HOME
      '')
      (c.unsafe-add-raw-args "\"\${PERSIST_HOME_ARGS[@]}\"")
    ];

    # Bind $FLAKE_ROOT (or the cwd when unset) read-write.
    flakeRootPermissions = c: [
      (c.add-runtime ''
        if [ -d "''${FLAKE_ROOT:-$PWD}" ]; then
          FLAKE_ROOT="$(realpath -e "''${FLAKE_ROOT:-$PWD}")"
        else
          FLAKE_ROOT="$PWD"
        fi
        export FLAKE_ROOT
      '')
      (c.unsafe-add-raw-args "--bind \"$FLAKE_ROOT\" \"$FLAKE_ROOT\"")
      (c.try-fwd-env "FLAKE_ROOT")
    ];

    # Forward a project dev-shell environment. Activated by a direnv launcher
    # (AGENTS_FROM_DIRENV=1) or by a plain `nix develop` shell (IN_NIX_SHELL),
    # and prepends the devshell PATH without dropping the jail's own PATH.
    devshellPermissions = c: [
      (c.try-fwd-env "AGENTS_DEVSHELL_PATH")
      (c.wrap-entry (entry: ''
        if [ -n "''${AGENTS_DEVSHELL_PATH:-}" ]; then
          export PATH="''${AGENTS_DEVSHELL_PATH}:$PATH"
        fi
        ${entry}
      ''))
      (c.add-runtime ''
        if [ -z "''${AGENTS_DEVSHELL_PATH:-}" ] && [ -n "''${IN_NIX_SHELL:-}" ]; then
          AGENTS_DEVSHELL_PATH="$PATH"
          export AGENTS_DEVSHELL_PATH
        fi
        if [ "''${AGENTS_FROM_DIRENV:-}" = 1 ] || [ -n "''${IN_NIX_SHELL:-}" ]; then
          while IFS= read -r -d "" entry; do
            name="''${entry%%=*}"
            case "$name" in
              HOME|PATH|PWD|OLDPWD|SHLVL|_|TERM|LANG|LANGUAGE|LC_*|AGENTS_*|DIRENV_*|XDG_RUNTIME_DIR|XDG_CONFIG_HOME|XDG_DATA_HOME|XDG_CACHE_HOME|XDG_STATE_HOME|SSH_AUTH_SOCK|GPG_AGENT_INFO|DBUS_SESSION_BUS_ADDRESS|DISPLAY|WAYLAND_DISPLAY|XAUTHORITY)
                continue
                ;;
            esac
            if [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
              RUNTIME_ARGS+=(--setenv "$name" "''${!name}")
            fi
          done < <(env -0)
        fi
      '')
    ];

    # Host git config, rebound into the jail home.
    gitPermissions = c:
      jailHome c
      ++ [
        (c.unsafe-add-raw-args "--ro-bind-try \"$HOME/.config/git\" \"$JAIL_HOME/.config/git\"")
      ];

    # JWT-gated Herdr access for jailed agents. Herdr's socket API has no
    # authentication, so the jail gets only herdr-auth-proxy's auth socket:
    # every real socket is masked with /dev/null, and the inherited bootstrap
    # token is replaced with an orchestrator token scoped to the agent's
    # directory and workspace. `agentGrants` caps what that token may grant to
    # agents it spawns; child spawns still have to request the grants they use
    # (intersected with this list). The default raises the orchestrator default
    # (agent_grants=["report_status"]), so spawned agents can read their own
    # pane and wait for their own output; the grantable name is
    # `wait_own_output`, not `wait_own_status`. `agentKinds` narrows the
    # spawnable kinds (null = the proxy's global list).
    #
    # Apply after jailHome/persistHomePermissions: the auth socket is bound into
    # $JAIL_HOME and its path is passed to the jail as HERDR_SOCKET_PATH.
    herdrAuth = {
      herdrAuthProxy,
      enable ? true,
      agentGrants ? ["report_status" "read_own_pane" "wait_own_output"],
      agentKinds ? null,
    }: let
      permJson =
        builtins.toJSON
        (
          {agent_grants = agentGrants;}
          // lib.optionalAttrs (agentKinds != null) {agent_kinds = agentKinds;}
        );
    in {
      permissions = c:
        lib.optionals enable [
          (c.add-runtime ''
            HERDR_AUTH_SOCKET="''${HERDR_AUTH_SOCKET:-}"
            if [ -z "$HERDR_AUTH_SOCKET" ]; then
              if [ -n "''${XDG_RUNTIME_DIR:-}" ]; then
                HERDR_AUTH_SOCKET="$XDG_RUNTIME_DIR/herdr-auth-proxy/auth.sock"
              else
                HERDR_AUTH_SOCKET="''${XDG_STATE_HOME:-$HOME/.local/state}/herdr-auth-proxy/auth.sock"
              fi
            fi

            # FLAKE_ROOT can be the home directory, so Herdr's real sockets may
            # be visible in the jail through that bind. Always mask every known
            # real socket with /dev/null (a bind-mount is not a socket, so
            # connect() still fails); only the proxy's auth socket below is left
            # reachable.
            herdr_config_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/herdr"
            herdr_sockets=(
              "$herdr_config_dir/herdr.sock"
              "$herdr_config_dir/herdr-client.sock"
            )
            if [ -n "''${HERDR_SESSION:-}" ]; then
              herdr_sockets+=(
                "$herdr_config_dir/sessions/$HERDR_SESSION/herdr.sock"
                "$herdr_config_dir/sessions/$HERDR_SESSION/herdr-client.sock"
              )
            fi
            if [ -n "''${HERDR_SOCKET_PATH:-}" ]; then
              herdr_sockets+=("$HERDR_SOCKET_PATH")
              case "$HERDR_SOCKET_PATH" in
                *.sock) herdr_sockets+=("''${HERDR_SOCKET_PATH%.sock}-client.sock") ;;
              esac
            fi
            if [ -n "''${HERDR_CLIENT_SOCKET_PATH:-}" ]; then
              herdr_sockets+=("$HERDR_CLIENT_SOCKET_PATH")
            fi
            declare -A masked_herdr_sockets=()
            for socket in "''${herdr_sockets[@]}"; do
              if [ -z "$socket" ] || [ "$socket" = "$HERDR_AUTH_SOCKET" ] || [ -n "''${masked_herdr_sockets[$socket]:-}" ]; then
                continue
              fi
              masked_herdr_sockets[$socket]=1
              RUNTIME_ARGS+=(--ro-bind-try /dev/null "$socket")
            done

            if [ -S "$HERDR_AUTH_SOCKET" ]; then
              # Reuse only a pane-bound agent token. Decode without trusting the
              # payload: it still has to pass the proxy's signature check.
              jwt_role=""
              if [ -n "''${HERDR_AUTH_JWT:-}" ]; then
                jwt_role="$(printf '%s' "$HERDR_AUTH_JWT" | ${pkgs.jq}/bin/jq -Rr 'split(".")[1] | @base64d | fromjson | .role // empty' 2>/dev/null || true)"
                export HERDR_AUTH_JWT
              fi
              if [ "$jwt_role" != "agent" ]; then
                # The bootstrap token has no cwd/workspace of its own; an
                # orchestrator minted from it must name both. Use the agent's
                # current directory (mount-cwd binds it into the jail) and the
                # workspace the pane belongs to.
                herdr_cwd="$PWD"
                if [ -d "$herdr_cwd" ]; then
                  herdr_cwd="$(cd "$herdr_cwd" && pwd -P)" || herdr_cwd=""
                else
                  herdr_cwd=""
                fi
                if [ -n "$herdr_cwd" ] && [ -n "''${HERDR_WORKSPACE_ID:-}" ]; then
                  HERDR_AUTH_JWT="$(${lib.getExe' herdrAuthProxy "herdr-auth"} --socket "$HERDR_AUTH_SOCKET" token mint \
                    --role orchestrator \
                    --sub "''${HERDR_PANE_ID:-''${USER:-orchestrator}}" \
                    --cwd "$herdr_cwd" \
                    --workspace "$HERDR_WORKSPACE_ID" \
                    --perm ${lib.escapeShellArg permJson} \
                    2>/dev/null | ${pkgs.jq}/bin/jq -r '.token // empty' 2>/dev/null || true)"
                fi
                if [ -z "''${HERDR_AUTH_JWT:-}" ]; then
                  unset HERDR_AUTH_JWT
                fi
              fi
              install -d "$JAIL_HOME/.local/state/herdr-auth-proxy"
              RUNTIME_ARGS+=(
                --bind "$HERDR_AUTH_SOCKET" "$JAIL_HOME/.local/state/herdr-auth-proxy/auth.sock"
                --setenv HERDR_SOCKET_PATH "$JAIL_HOME/.local/state/herdr-auth-proxy/auth.sock"
                --setenv HERDR_AUTH_SOCKET "$JAIL_HOME/.local/state/herdr-auth-proxy/auth.sock"
              )
              if [ -n "''${HERDR_AUTH_JWT:-}" ]; then
                RUNTIME_ARGS+=(--setenv HERDR_AUTH_JWT "$HERDR_AUTH_JWT")
              fi
            fi
          '')
          (c.try-fwd-env "HERDR_ENV")
          (c.try-fwd-env "HERDR_PANE_ID")
          (c.try-fwd-env "HERDR_WORKSPACE_ID")
          (c.try-fwd-env "HERDR_TAB_ID")
          (c.try-fwd-env "HERDR_BIN_PATH")
        ];
    };
  };
in rec {
  inherit mkRtkShell defaultBasePackages defaultPermissions;
  inherit mkEnvFromFile mkJailedAgent;
  inherit extras;

  # Bundle a config-wrapped, env-free agent package with its variants. `withEnv`
  # adds envFromFile on the host, `free` renames that to `<name>-free`, and
  # `makeJailedWith` wraps the package in a jail, forwarding those vars instead
  # of reading the files there.
  mkAgent = {
    name,
    package,
    envFromFile ? {},
  }: let
    agentName = name;
    withEnv = mkEnvFromFile {inherit name package envFromFile;};
  in {
    inherit name package withEnv;
    free = pkgs.runCommand "${name}-free" {} ''
      mkdir -p $out/bin
      ln -s ${lib.getExe withEnv} $out/bin/${name}-free
    '';
    makeJailedWith = {
      permissions ? defaultPermissions,
      name ? agentName,
      oomScoreAdjust ? 1000,
    }:
      mkJailedAgent {inherit name package permissions envFromFile oomScoreAdjust;};
  };
}
