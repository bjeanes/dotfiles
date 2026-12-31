# Pi, on my OpenCode Go subscription
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  hasSecret = name: (osConfig.age.secrets or { }) ? ${name};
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

    # Keeps settings.json writable for `/settings` and `/model`
    mutableSettings = true;
    settings.defaultProvider = "opencode-go";
  };
}
