{ flake, lib, ... }:
let
  tailnet = "griffin-climb.ts.net";

  myHosts = lib.concatMapAttrs (
    host:
    {
      addresses ? [ ],
      aliases ? [ ],
      ssh ? { },
      ...
    }:
    {
      "${lib.concatStringsSep " " ([ host ] ++ aliases ++ [ "${host}.${tailnet}" ])}" = {
        hostnames = addresses;
        inherit ssh;
      };
    }
  ) flake.lib.hosts;
in
{
  config = {
    programs.ssh = {
      enable = true;
      enableDefaultConfig = false; # this is being deprecated but still defaults to true, so raises warnings
      includes = [
        "~/.ssh/config.d/*"
      ];

      settings = {
        "*" = {
          AddKeysToAgent = "confirm 1h";
          ForwardAgent = false;
        };
      }
      // (
        with lib;
        let
          allHosts = naturalSort (
            concatLists (mapAttrsToList (name: { hostnames, ... }: [ name ] ++ hostnames) myHosts)
          );

          managedHosts = naturalSort (
            concatLists (
              mapAttrsToList (
                name: host: [ name ] ++ host.aliases or [ ] ++ [ "${name}.${tailnet}" ] ++ host.addresses or [ ]
              ) (filterAttrs (_: host: host ? hostKey || host ? ageHostKey) flake.lib.hosts)
            )
          );
        in
        {
          ${concatStringsSep " " allHosts} = {
            ForwardAgent = true;
          };
          # Appliances like the NAS run an OpenSSH older than both hybrids
          ${concatStringsSep " " managedHosts} = {
            KexAlgorithms = "mlkem768x25519-sha256,sntrup761x25519-sha512";
          };
        }
        // concatMapAttrs (
          host:
          {
            hostnames ? [ ],
            ssh,
          }:
          {
            ${host} = {
              HostName = (builtins.head hostnames);
            }
            // ssh;
          }
        ) myHosts
      );
    };
  };
}
