# Only the secrets this host can decrypt: agenix fails activation on any it
# cannot open, and the wg-* files are borogrove-only.
{
  config,
  flake,
  lib,
  options,
  pkgs,
  ...
}:
let
  secretsDir = ../../../../secrets;
  rules = import (secretsDir + "/agenix-rules.nix");
  inherit (flake.lib) hosts;

  # Absent from lib/hosts, or no key there => decrypts with my user key: keep all.
  host = hosts.${lib.toLower (config.networking.hostName or "")} or null;
  hostKey = if host == null then null else host.hostKey or host.ageHostKey or null;

  isRecipient = name: hostKey == null || lib.elem hostKey rules.${name}.publicKeys;

  pqIdentity = "/etc/age/host-pq.key";
  pqRecipient = "/etc/age/host-pq.pub";
  generatePqIdentity = ''
    if [ ! -e ${pqIdentity} ]; then
      install -d -m 0755 ${dirOf pqIdentity}
      (umask 077 && ${pkgs.age}/bin/age-keygen -pq -o ${pqIdentity})
    fi
    if [ ! -s ${pqRecipient} ]; then
      ${pkgs.age}/bin/age-keygen -y ${pqIdentity} > ${pqRecipient}
    fi
  '';
in
lib.mkMerge [
  # NixOS and darwin only: home-manager imports this module too
  (lib.optionalAttrs (options ? system.activationScripts) {
    # Appended to agenix's default of the SSH host keys
    age.identityPaths = lib.mkOptionDefault [ pqIdentity ];

    system.activationScripts =
      if options ? environment.darwinConfig then
        { preActivation.text = generatePqIdentity; }
      else
        {
          agePqIdentity = {
            text = generatePqIdentity;
            deps = [ "specialfs" ];
          };
          agenixInstall.deps = [ "agePqIdentity" ];
        };
  })

  {
    age.secrets = lib.listToAttrs (
      map (name: {
        name = lib.removeSuffix ".age" name;
        # Copied out on its own so the closure doesn't hold the whole flake
        value.file = builtins.path {
          path = secretsDir + "/${name}";
          inherit name;
        };
      }) (lib.filter isRecipient (lib.attrNames rules))
    );
  }
]
