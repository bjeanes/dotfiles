# My Claude Code config as a Docker Sandboxes (sbx) kit. An sbxenv file
# references the `bjeanes-claude/` folder in its output. Since the kit only
# names store paths, the sandbox also needs a `/nix/store` that holds the
# closure of `storeRoots`.
{ flake, ... }:
let
  system = "aarch64-linux";
  home = flake.legacyPackages.${system}.homeConfigurations."bjeanes@home";
  hm = home.config;
  pkgs = home.pkgs;
  inherit (pkgs) lib;

  # jj-review drives revdiff, a plugin the sandbox doesn't have
  skills = removeAttrs hm.programs.claude-code.skills [ "jj-review" ];

  # Plugins would need installing from their marketplaces. Of the sandbox
  # rules, only reading the store applies, since the sandbox doesn't run a
  # Nix daemon.
  settings =
    removeAttrs hm.programs.claude-code.settings [
      "sandbox"
      "enabledPlugins"
    ]
    // {
      sandbox.filesystem.allowRead = [ "/nix/store" ];
      permissions.allow = lib.remove "Skill(jj-review)" hm.programs.claude-code.settings.permissions.allow;
    };

  agents = pkgs.linkFarm "claude-agents" (
    lib.mapAttrsToList (name: path: {
      name = "${name}.md";
      inherit path;
    }) hm.programs.claude-code.agents
  );

  # A work project needs its own identity, which the sandbox sets with
  # `jj config set --user`. Since that writes to `config.toml`, mine goes in
  # `conf.d`.
  jjConfig = (pkgs.formats.toml { }).generate "jj-config.toml" (
    removeAttrs hm.programs.jujutsu.settings [ "user" ]
  );

  tools = pkgs.buildEnv {
    name = "sbx-claude-tools";
    paths = [
      hm.programs.jujutsu.package
      flake.packages.${system}.jj-hunk-tool
      flake.packages.${system}.commit-wrap
    ];
  };

  # The claude workload writes settings.json afresh on every create, and
  # `integrates` runs this after it. Since other kits edit the file too, in
  # no set order, this merges our settings in. It takes the union of arrays
  # to keep the entries they added.
  setup = pkgs.writeShellApplication {
    name = "sbx-claude-setup";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      mkdir -p ~/.claude ~/.config/jj/conf.d
      ln -sfn ${hm.programs.claude-code.rulesDir} ~/.claude/rules
      ln -sfn ${agents} ~/.claude/agents
      touch ~/.config/jj/config.toml
      ln -sfn ${jjConfig} ~/.config/jj/conf.d/bjeanes.toml
      ${lib.optionalString (hm.programs.claude-code.context != null) ''
        ln -sfn ${hm.home.file."${hm.programs.claude-code.configDir}/CLAUDE.md".source} ~/.claude/CLAUDE.md
      ''}

      f=~/.claude/settings.json
      [ -f "$f" ] || echo '{}' >"$f"
      jq --slurpfile ours ${pkgs.writers.writeJSON "claude-settings.json" settings} '
        def merge($a; $b):
          if ($a | type) == "object" and ($b | type) == "object" then
            reduce ($b | keys_unsorted[]) as $k ($a; .[$k] = merge($a[$k]; $b[$k]))
          elif ($a | type) == "array" and ($b | type) == "array" then
            $a + ($b - $a)
          else
            $b
          end;
        merge(.; $ours[0])
      ' "$f" >"$f.new"
      mv "$f.new" "$f"
    '';
  };

  # Since Debian's /etc/profile resets PATH, this goes in profile.d
  profile = pkgs.writeText "sbx-claude-tools.sh" ''
    export PATH="${tools}/bin:$PATH"
  '';

  # Written by hand, so that its first line can hold the `# syntax=` comment
  # that selects sbx's kit frontend. Since JSON is valid YAML, the rest can
  # come from `toJSON`.
  descriptor = pkgs.writeText "bjeanes-claude.yaml" ''
    # syntax=docker/sandbox-kit:3
    ${builtins.toJSON {
      schemaVersion = "3";
      kind = "mixin";
      displayName = "Bo's Claude Code config";
      description = "Claude Code rules, skills, agents, hooks and jj, from github.com/bjeanes/dotfiles";
      version = "0.1.0";
      integrates = [ "claude" ];
      capabilities =
        lib.mapAttrsToList (name: path: {
          type = "com.docker.sandbox/agent-skill@1";
          config = {
            path = "${path}";
            inherit name;
          };
        }) skills
        ++ [
          {
            type = "com.docker.sandbox/agent-context@1";
            config.content = ''
              `/nix/store` here is a read-only copy of the Nix store paths that some of
              the sandbox's tools come from, such as jj, jj-hunk-tool and commit-wrap.
              This isn't a Nix system. `nix`, `nix-shell`, `nix-build` and the Nix
              daemon don't exist, and nothing can be added to the store. Don't try to
              install or run anything with Nix.
            '';
          }
          {
            type = "com.docker.sandbox/lifecycle@1";
            config = {
              install = [
                {
                  description = "Link my Claude Code rules and agents and jj config, and merge in my Claude Code settings";
                  user = "agent";
                  command = [ (lib.getExe setup) ];
                }
                {
                  description = "Put my tools on login shells' PATH";
                  user = "0";
                  command = [
                    "ln"
                    "-sfn"
                    "${profile}"
                    "/etc/profile.d/sbx-claude-tools.sh"
                  ];
                }
              ];
            };
          }
        ];
    }}
  '';
in
pkgs.runCommand "sbx-claude-kit"
  {
    passthru.kitName = "bjeanes-claude";
    passthru.storeRoots = [
      setup
      tools
      profile
    ]
    ++ lib.attrValues skills;
  }
  ''
    mkdir -p $out/bjeanes-claude
    cp ${descriptor} $out/bjeanes-claude/bjeanes-claude.yaml
  ''
