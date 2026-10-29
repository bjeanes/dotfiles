{ flake, ... }:
{
  imports = [ flake.homeModules.default ];

  # Only the darwin build of this config is a workstation. Both should have
  # Ghostty, though.
  programs.ghostty.enable = true;

  home.stateVersion = "24.05";
}
