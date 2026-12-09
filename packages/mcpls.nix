# Prebuilt mcpls binary from GitHub releases. Upstream ships a /lib64 ELF
# interpreter, which cannot run on NixOS, so patch it with autoPatchelf so the
# MCP/LSP bridge starts both on the host and inside the agent jails.
{pkgs, ...}:
pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "mcpls";
  version = "0.11.0";

  src = pkgs.fetchurl {
    url = "https://github.com/bug-ops/mcpls/releases/download/v${finalAttrs.version}/mcpls-x86_64-unknown-linux-gnu.tar.gz";
    hash = "sha256-fZ5teevqAbeuBxWDZS4ovprmO/qF+ynxhFCPQ1+S24c=";
  };

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;

  nativeBuildInputs = [pkgs.autoPatchelfHook];
  buildInputs = [pkgs.stdenv.cc.cc.lib];

  installPhase = ''
    runHook preInstall
    install -Dm755 mcpls $out/bin/mcpls
    runHook postInstall
  '';

  meta = {
    description = "Universal MCP-to-LSP bridge exposing language servers as MCP tools";
    homepage = "https://github.com/bug-ops/mcpls";
    license = pkgs.lib.licenses.asl20;
    mainProgram = "mcpls";
    platforms = ["x86_64-linux"];
  };
})
