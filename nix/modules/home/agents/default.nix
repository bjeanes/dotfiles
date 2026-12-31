# Shared agent instructions, rules and skills. Harness modules consume these
# through `config.agents` and adapt them to their own layouts.
{
  config,
  lib,
  osConfig,
  perSystem,
  pkgs,
  ...
}:
let
  context = ./context.md;

  rules = {
    code = ./rules/code.md;
    context7 = ./rules/context7.md;
    silverbullet = ./rules/silverbullet.md;
    vcs = ./rules/vcs.md;
    writing = ./rules/writing.md;
  };

  skills = {
    write-as-me = ./skills/write-as-me;
  };

  rulesDir = pkgs.linkFarm "agent-rules" (
    lib.mapAttrsToList (name: path: {
      name = "${name}.md";
      inherit path;
    }) rules
  );

  instructions = pkgs.concatText "AGENTS.md" (
    [ context ] ++ map (name: rules.${name}) (lib.attrNames rules)
  );

  hooks = import ./hooks { inherit pkgs perSystem; };
  mcpServers = import ./mcp-servers.nix { inherit lib osConfig pkgs; };
in
{
  options.agents = {
    context = lib.mkOption {
      type = lib.types.path;
      default = context;
      description = "Non-rule context shared by every harness";
    };

    rules = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = rules;
      description = "Rule fragments shared by every harness";
    };

    skills = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = skills;
      description = "Skills shared by every harness";
    };

    rulesDir = lib.mkOption {
      type = lib.types.package;
      default = rulesDir;
      description = "Directory with the shared rule files named by their keys";
    };

    instructions = lib.mkOption {
      type = lib.types.package;
      default = instructions;
      description = "The shared instructions as one file";
    };

    writingReviewerTemplate = lib.mkOption {
      type = lib.types.path;
      default = ./templates/writing-reviewer.md;
      description = "Template for the writing reviewer agent";
    };

    hooks = lib.mkOption {
      type = lib.types.attrsOf lib.types.unspecified;
      default = hooks;
      description = "Shared hook helpers, scripts and command lists";
    };

    mcpServers = lib.mkOption {
      type = lib.types.attrsOf lib.types.unspecified;
      default = mcpServers;
      description = "MCP server definitions shared by every harness";
    };
  };

  config.home.file =
    {
      ".agents/AGENTS.md".source = config.agents.instructions;
    }
    // lib.mapAttrs' (
      name: path:
      lib.nameValuePair ".agents/rules/${name}.md" {
        source = path;
      }
    ) config.agents.rules
    // lib.mapAttrs' (
      name: path:
      lib.nameValuePair ".agents/skills/${name}" {
        source = path;
        recursive = true;
      }
    ) config.agents.skills;
}
