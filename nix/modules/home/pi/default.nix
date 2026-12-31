# Pi, on my OpenCode Go subscription
{
  config,
  inputs,
  lib,
  osConfig,
  perSystem,
  pkgs,
  ...
}:
let
  cfg = config.programs.pi-coding-agent;
  hasSecret = name: (osConfig.age.secrets or { }) ? ${name};
  jsonFormat = pkgs.formats.json { };

  # Pi shows each server's description in its system prompt. Tool search also
  # ranks the server's tools by that description.
  mcpDescriptions = {
    context7 = "Look up current library documentation and API references with Context7";
    home-assistant = "Control and inspect Home Assistant devices, entities and automations";
    unifi = "Inspect and manage the UniFi network with confirmation for privileged tools";
    silverbullet = "Search and maintain Bo's personal SilverBullet notes";
  };

  mcpServers = lib.mapAttrs (
    name: server:
    server // lib.optionalAttrs (mcpDescriptions ? ${name}) { description = mcpDescriptions.${name}; }
  ) config.agents.mcpServers;

  context = pkgs.concatText "pi-context.md" (
    [ config.agents.context ./context.md ]
    ++ map (name: config.agents.rules.${name}) (lib.attrNames config.agents.rules)
  );

  hooks = config.agents.hooks;
  piHooks = pkgs.replaceVars ./hooks.ts {
    writingReview = lib.getExe hooks.writingReview;
    commentReview = lib.getExe hooks.commentReview;
    commitWrapBefore = lib.getExe hooks.commitWrapBefore;
    commitWrapAfter = lib.getExe hooks.commitWrapAfter;
    writingCommands = builtins.toJSON hooks.writingCommands;
    wrapCommands = builtins.toJSON hooks.wrapCommands;
  };

  revdiff = inputs.revdiff.packages.${pkgs.stdenv.hostPlatform.system}.default;
  revdiffPi = pkgs.applyPatches {
    name = "revdiff-pi-source";
    src = inputs.revdiff;
    patches = [ ./revdiff-pi-stdin-file.patch ];
  };
in
{
  programs.pi-coding-agent = {
    enable = lib.mkDefault config.workstation.enable;

    # Pi runs this for each request. Since the key is never exported, the
    # commands Pi runs don't inherit it. Elsewhere, sign in with
    # `/login opencode-go`.
    models = lib.mkIf (hasSecret "opencode-api-key") {
      providers.opencode-go.apiKey = "!${lib.getExe' pkgs.coreutils "tr"} -d '\\r\\n' <${osConfig.age.secrets.opencode-api-key.path}";
    };

    # `revdiff` for its extension, and `npm` to install the npm packages,
    # regardless of the `PATH` Pi was started with
    extraPackages = [
      revdiff
      pkgs.nodejs
    ];

    # Keeps settings.json writable for `/settings` and `/model`
    mutableSettings = true;
    settings = {
      defaultProvider = "opencode-go";
      defaultTools = [
        "+grep"
        "+find"
        "+ls"
      ];

      packages = [
        # revdiff's own Pi extension, patched so it can review a diff saved to a file
        "${revdiffPi}"
        "npm:pi-subagents@0.91.0"
        "npm:pi-web-access@0.49.0"
      ];
      extensions = [ "${piHooks}" ];
      skills = [
        "${perSystem.self.jj-hunk-tool}/share/skills/jj-hunk-tool/jj-surgeon"
      ];
    };

    inherit context;
  };

  home.file."${cfg.configDir}/mcp.json".source = jsonFormat.generate "pi-mcp.json" {
    "$schema" = "https://pi.dev/schemas/mcp.schema.json";
    inherit mcpServers;
  };

  home.file."${cfg.configDir}/web-search.json".source = jsonFormat.generate "pi-web-search.json" {
    retrievalOnly = true;
    workflow = "none";
    allowBrowserCookies = false;
    fetchRouting.allowRemoteHostedProviders = false;
  };

  home.file."${cfg.configDir}/agents/writing-reviewer.md".source =
    pkgs.replaceVars config.agents.writingReviewerTemplate
      {
        tools = "read, grep, find, ls, bash";
        model = "opencode-go/claude-haiku-5-5";
        rules = "${config.agents.rulesDir}";
      };
}
