# heddle, and its Claude Code plugin, as a Docker Sandboxes (sbx) kit. Like
# `sbx-claude-kit`, the kit only names store paths.
{ pkgs, inputs, ... }:
let
  heddle = inputs.heddle.packages.aarch64-linux.heddle;

  # The source is also the plugin's marketplace
  marketplace = "${inputs.heddle}";

  profile = pkgs.writeText "sbx-heddle.sh" ''
    export PATH="${heddle}/bin:$PATH"
  '';

  # Written by hand for its `# syntax=` line, as in `sbx-claude-kit`
  descriptor = pkgs.writeText "bjeanes-heddle.yaml" ''
    # syntax=docker/sandbox-kit:3
    ${builtins.toJSON {
      schemaVersion = "3";
      kind = "mixin";
      displayName = "heddle";
      description = "heddle, and its Claude Code plugin, from github.com/bjeanes/heddle";
      version = "0.1.0";
      integrates = [ "claude" ];
      capabilities = [
        {
          type = "com.docker.sandbox/lifecycle@1";
          config.install = [
            {
              description = "Put heddle on login shells' PATH";
              user = "0";
              command = [
                "ln"
                "-sfn"
                "${profile}"
                "/etc/profile.d/sbx-heddle.sh"
              ];
            }
            {
              description = "Install heddle's Claude Code plugin";
              user = "agent";
              command = [
                "bash"
                "-lc"
                ''claude plugin marketplace add "$0" && claude plugin install heddle@heddle''
                marketplace
              ];
            }
          ];
        }
      ];
    }}
  '';
in
pkgs.runCommand "sbx-heddle-kit"
  {
    passthru.kitName = "bjeanes-heddle";
    passthru.storeRoots = [
      heddle
      profile
      marketplace
    ];
  }
  ''
    mkdir -p $out/bjeanes-heddle
    cp ${descriptor} $out/bjeanes-heddle/bjeanes-heddle.yaml
  ''
