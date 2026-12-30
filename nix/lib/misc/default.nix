{ lib, ... }:
{
  coalesce = val: default: if val == null then default else val;

  buildBackupScriptForDir =
    pkgs: name: dir:
    {
      timeZone ? "Australia/Melbourne",
      # Mirror `dir` exactly, removing whatever is gone from it
      delete ? false,
    }:
    let
      targetDir = "/mnt/nfs/nas/backups/${name}";
      rsyncArgs =
        if delete then
          "--delete ${lib.escapeShellArg dir}/"
        else
          "${lib.escapeShellArg dir}/*";
    in
    {
      systemd.services."backup-${name}-to-NAS" = {
        startAt = "*-*-* 02:00:00 ${timeZone}";
        unitConfig.RequiresMountsFor = [
          dir
          targetDir
        ];
        serviceConfig = {
          Type = "oneshot";
        };
        script = ''
          set -eu
          ${pkgs.util-linux}/bin/flock /tmp/backup-to-NAS.lock \
            ${pkgs.rsync}/bin/rsync -avuP --no-o --no-g ${rsyncArgs} ${lib.escapeShellArg targetDir}/
        '';
      };
    };
}
