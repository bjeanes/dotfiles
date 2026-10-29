{
  config,
  lib,
  perSystem,
  ...
}:
{
  home.packages = lib.optional config.workstation.enable perSystem.slk.default;
}
