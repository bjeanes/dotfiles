# Everything a home here gets
{ flake, inputs, ... }:
{
  imports =
    (with inputs; [
      _1password-shell-plugins.hmModules.default
      catppuccin.homeModules.catppuccin
      quadlet-nix.homeManagerModules.quadlet
      nix-index-database.homeModules.default
      { programs.nix-index-database.comma.enable = true; }
      rex.homeManagerModules.default
    ])
    ++ builtins.attrValues (removeAttrs flake.homeModules [ "default" ]);
}
