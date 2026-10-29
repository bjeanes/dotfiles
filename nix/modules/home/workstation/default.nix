{ lib, pkgs, ... }:
{
  options.workstation.enable =
    lib.mkEnableOption "workstation-only config, such as Ghostty and the Rex client"
    // {
      default = pkgs.stdenv.hostPlatform.isDarwin;
    };
}
