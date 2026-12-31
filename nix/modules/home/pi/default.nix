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

    # For revdiff's extension, whatever `PATH` Pi was started with
    extraPackages = [ revdiff ];

    # Keeps settings.json writable for `/settings` and `/model`
    mutableSettings = true;
    settings = {
      defaultProvider = "opencode-go";

      # revdiff's own Pi extension, patched so it can review a diff saved to a file
      packages = [ "${revdiffPi}" ];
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
}
