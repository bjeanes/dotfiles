{ flake, ... }:
{
  imports = [ flake.homeModules.default ];

  # Only the darwin build of this config is a workstation. Both should have
  # Ghostty, Claude Code and Pi, though.
  programs.ghostty.enable = true;
  programs.claude-code.enable = true;
  programs.pi-coding-agent.enable = true;

  # CI renders this on a macOS runner, which can't build the kit's Linux
  # closure
  sbx.enable = false;

  home.stateVersion = "24.05";
}
