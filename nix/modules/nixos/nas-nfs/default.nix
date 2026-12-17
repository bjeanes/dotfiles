{
  lib,
  flake,
  pkgs,
  ...
}:
let
  nas = flake.lib.hosts.nas.lan;
  reachable = "nas-nfs-reachable.service";
  mountModules =
    from: at: mounts:
    (lib.mapAttrsToList (name: remote-path: {
      systemd.mounts = [
        {
          aliases = [ "${at}-${name}.mount" ];
          type = "nfs";
          mountConfig = {
            Options = "rw,noatime,timeo=30,retrans=3,soft,retry=3";
          };
          what = "${from}:${remote-path}";
          where = "/mnt/nfs/${at}/${name}";
          requires = [ reachable ];
          after = [ reachable ];
        }
      ];

      systemd.automounts = [
        {
          wantedBy = [ "multi-user.target" ];
          where = "/mnt/nfs/${at}/${name}";
        }
      ];
    }) mounts);
  mergerfsModule =
    where: mounts:
    let
      what = lib.concatStringsSep ":" mounts;
      deps = (lib.map (p: "x-systemd.requires-mounts-for=${p}") mounts);
    in
    {
      environment.systemPackages = with pkgs; [
        mergerfs
      ];

      systemd.mounts = [
        {
          inherit where what;
          type = "fuse.mergerfs";
          mountConfig = {
            Options = lib.concatStringsSep "," (
              [
                "defaults"
                "cache.files=off"
                "dropcacheonclose=true"
                "allow_other"
                "nofail"
                "uid=1024" # NFS squashes to this UID, but MergerFS has a fuss without this
                "gid=100" # NFS squashes to this GID, but MergerFS has a fuss without this
              ]
              ++ deps
            );
          };
        }
      ];

      systemd.automounts = [
        {
          inherit where;
          wantedBy = [ "multi-user.target" ];
        }
      ];

    };
in
{
  imports = (
    mountModules flake.lib.hosts.nas.lan "nas" {
      media = "/volume1/media";
      docker = "/volume2/docker";
      backups = "/volume3/backups";
    }
  );

  config = {
    services.rpcbind.enable = true; # needed for NFS
    boot.supportedFilesystems.nfs = true;

    # `network-online.target` can come before a route to the NAS does. The NAS
    # can also take minutes to boot when it and this host lose power together.
    systemd.services.nas-nfs-reachable = {
      description = "Wait for the NAS to accept NFS connections";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        TimeoutStartSec = 300;
      };
      script = ''
        until ${pkgs.coreutils}/bin/timeout 2 ${pkgs.bash}/bin/bash -c ': >/dev/tcp/${nas}/2049' 2>/dev/null; do
          sleep 1
        done
      '';
    };
  };
}
