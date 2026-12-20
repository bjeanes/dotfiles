# Only the secrets this host can decrypt: agenix fails activation on any it
# cannot open, and the wg-* files are borogrove-only.
{
  config,
  lib,
  options,
  pkgs,
  ...
}:
let
  secretsDir = ../../../../secrets;
  rules = import (secretsDir + "/agenix-rules.nix");

  # Hosts keep every secret until they have a recipient file
  recipientFile = secretsDir + "/recipients/${lib.toLower (config.networking.hostName or "")}.pub";
  recipient = if builtins.pathExists recipientFile then builtins.readFile recipientFile else null;

  isRecipient = name: recipient == null || lib.elem recipient rules.${name}.publicKeys;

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
{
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
