# Docker Sandboxes (`sbx`) defaults, with my Claude Code and heddle kits
{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  cfg = config.sbx;
  kits = ".local/share/sbx/kits";
  # Each package's output holds its kit's folder, named by `kitName`
  kitPackages = [
    perSystem.self.sbx-claude-kit
    perSystem.self.sbx-heddle-kit
  ];
  storeRoots = lib.concatMap (kit: kit.storeRoots) kitPackages;

  # Mounted at the sandbox's `/nix/store`, so it must hold real files. Where
  # the filesystem supports it, the copy shares its blocks with the host
  # store.
  store = pkgs.runCommand "sbx-nix-store" { } ''
    mkdir $out
    while read -r path; do
      cp -a --reflink=auto "$path" $out/
    done <${pkgs.closureInfo { rootPaths = storeRoots; }}/store-paths
  '';

  servers = lib.getAttrs cfg.mcpServers config.programs.claude-code.mcpServers;

  # Since sbx runs a command-backed server on the host, its secrets stay out
  # of the sandbox. Because `mcp.servers` doesn't take an `env`, a wrapper
  # sets the server's environment.
  mcpServer =
    name: server:
    if server ? url then
      {
        inherit name;
        inherit (server) url;
      }
    else
      {
        inherit name;
        command = pkgs.writeShellScript "sbx-mcp-${name}" ''
          exec ${pkgs.coreutils}/bin/env ${
            lib.escapeShellArgs (
              lib.mapAttrsToList (var: value: "${var}=${value}") (server.env or { })
              ++ [ server.command ]
              ++ server.args or [ ]
            )
          } "$@"
        '';
      };

  # Since sbx denies egress by default, this allows the remote servers'
  # hosts, as Beehive's Buildkite kit does. The gateway may not need it.
  mcpHosts = lib.mapAttrsToList (
    _: server: "${lib.head (builtins.match "https://([^/:]+).*" server.url)}:443"
  ) (lib.filterAttrs (_: server: server ? url) servers);
  mcpKit = pkgs.writeTextDir "bjeanes-mcp.yaml" ''
    # syntax=docker/sandbox-kit:3
    ${builtins.toJSON {
      schemaVersion = "3";
      kind = "mixin";
      displayName = "Bo's MCP servers";
      description = "Network access for the MCP servers in ~/.sbxenv.yaml";
      version = "0.1.0";
      capabilities = [
        {
          type = "com.docker.sandbox/network-policy@1";
          config.runtime.allow = mcpHosts;
        }
      ];
    }}
  '';

  kitFolders =
    lib.listToAttrs (map (kit: lib.nameValuePair kit.kitName "${kit}/${kit.kitName}") kitPackages)
    // lib.optionalAttrs (mcpHosts != [ ]) { bjeanes-mcp = mcpKit; };
in
{
  options.sbx = {
    enable = lib.mkEnableOption "Docker Sandboxes (sbx) defaults with my Claude Code kit" // {
      default = config.workstation.enable;
    };

    mcpServers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "silverbullet" ];
      description = "Names of my Claude Code MCP servers to give sandboxes, through sbx's MCP gateway";
    };
  };

  config = lib.mkIf cfg.enable {
    home.file =
      lib.mapAttrs' (name: source: lib.nameValuePair "${kits}/${name}" { inherit source; }) kitFolders
      // {
        ".local/share/sbx/store".source = store;
        ".sbxenv.yaml".text = builtins.toJSON {
          schemaVersion = "1";
          kits = map (name: "${config.home.homeDirectory}/${kits}/${name}") (lib.attrNames kitFolders);
          additionalWorkspaces = [
            {
              path = "${config.home.homeDirectory}/.local/share/sbx/store";
              target = "/nix/store";
              readOnly = true;
            }
          ];
          mcp.servers = lib.mapAttrsToList mcpServer servers;
        };
      };
  };
}
