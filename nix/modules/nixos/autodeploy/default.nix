{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    {
      services.comin = {
        enable = true;
        remotes = [
          {
            name = "origin";
            url = "https://github.com/bjeanes/dotfiles.git";
            branches.main.name = "main";
          }
        ];
        # comin only updates its own profile. Without this, `system` stays on
        # the last manual deploy, which kexec reboots then load.
        postDeploymentCommand = pkgs.writeShellScript "comin-sync-system-profile" ''
          target=$(readlink -e /nix/var/nix/profiles/system-profiles/comin) || exit 0
          if [ "$(readlink -e /nix/var/nix/profiles/system)" != "$target" ]; then
            ${config.nix.package}/bin/nix-env -p /nix/var/nix/profiles/system --set "$target"
          fi
        '';
      };
    }

    (lib.mkIf config.services.tailscale.enable {
      homelab.tailscale.serve.node.https."/comin" = "http://localhost:4243/metrics";
    })
  ];
}
