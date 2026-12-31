# Pi, on my OpenCode Go subscription
{
  config,
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  hasSecret = name: (osConfig.age.secrets or { }) ? ${name};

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
    };
  };
}
