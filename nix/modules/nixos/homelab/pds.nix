{
  config,
  lib,
  flake,
  pkgs,
  ...
}:
let
  svc = "pds";
  cfg = config.homelab.services.${svc};
  dataDir = config.services.bluesky-pds.settings.PDS_DATA_DIRECTORY;
  snapshotDir = "${dataDir}-backup";
  exportDir = "${dataDir}-export";
in
{
  options.homelab.services.${svc} = {
    enable = lib.mkEnableOption "an AT Protocol PDS, public through this host's Cloudflare Tunnel";

    hostName = lib.mkOption {
      default = "pds.bo.id.au";
      type = lib.types.str;
      description = ''
        Public hostname of the PDS. Changing it means updating the DID of
        every account it hosts.
      '';
    };

    port = lib.mkOption {
      default = 2583;
      type = lib.types.port;
      description = "Port the PDS listens on";
    };

    emailFromAddress = lib.mkOption {
      default = "pds@bo.id.au";
      type = lib.types.str;
      description = "Address the PDS sends verification and password-reset emails from";
    };

    backupToNAS = lib.mkOption {
      default = true;
      type = lib.types.bool;
      description = "Back up the PDS's data directory to the NAS";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        services.bluesky-pds = {
          enable = true;
          pdsadmin.enable = true;
          environmentFiles = [ config.age.secrets."${svc}-env".path ];
          settings = {
            PDS_HOSTNAME = cfg.hostName;
            PDS_PORT = cfg.port;
            PDS_EMAIL_FROM_ADDRESS = cfg.emailFromAddress;
            # Cloudflare's free plan rejects request bodies over 100 MB
            PDS_BLOB_UPLOAD_LIMIT = toString (100 * 1024 * 1024);
          };
        };

        homelab.tunnel.ingress.${cfg.hostName} = "http://127.0.0.1:${toString cfg.port}";
      }

      (lib.mkIf cfg.backupToNAS (
        lib.mkMerge [
          (flake.lib.mkSqliteSnapshot pkgs svc {
            from = dataDir;
            to = snapshotDir;
            exclude = [
              "did_cache.sqlite"
              "blocks/tempt"
            ];
          })
          (flake.lib.buildBackupScriptForDir pkgs svc snapshotDir {
            inherit (config.homelab) timeZone;
            delete = true;
          })

          { systemd.tmpfiles.rules = [ "d ${exportDir} 0700 root root - -" ]; }
          (flake.lib.mkPreBackupJob "${svc}-export" {
            name = "goat";
            description = "Export every account on the PDS with goat";
            requires = [ "bluesky-pds.service" ];
            script =
              let
                local = "http://127.0.0.1:${toString cfg.port}";
                goat = "${pkgs.atproto-goat}/bin/goat";
              in
              ''
                set -euo pipefail
                export HOME=${exportDir}
                cd ${exportDir}

                ${pkgs.curl}/bin/curl -fsS '${local}/xrpc/com.atproto.sync.listRepos?limit=1000' |
                  ${pkgs.jq}/bin/jq -r '.repos[].did' |
                  while read -r did; do
                    ${goat} repo export --output "$did.car.tmp" "$did"
                    mv -f "$did.car.tmp" "$did.car"
                    ${goat} blob export --pds-host ${local} --output "$did-blobs" "$did"
                  done
              '';
          })
          (flake.lib.buildBackupScriptForDir pkgs "${svc}-export" exportDir {
            inherit (config.homelab) timeZone;
            delete = true;
          })
        ]
      ))
    ]
  );
}
