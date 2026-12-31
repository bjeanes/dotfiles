# One Cloudflare Tunnel per host. Don't share a tunnel's credentials between
# hosts. Since Cloudflare treats every connector as a replica of the others,
# it would send requests to hosts that don't run the service.
{
  config,
  lib,
  ...
}:
let
  cfg = config.homelab.tunnel;
in
{
  options.homelab.tunnel = {
    id = lib.mkOption {
      default = null;
      type = lib.types.nullOr lib.types.str;
      description = "ID of this host's Cloudflare Tunnel, from `cloudflared tunnel create`";
    };

    credentialsFile = lib.mkOption {
      default = config.age.secrets."cloudflared-${lib.toLower config.networking.hostName}".path;
      defaultText = lib.literalExpression ''config.age.secrets."cloudflared-<host>".path'';
      type = lib.types.str;
      description = "The tunnel's credentials JSON";
    };

    ingress = lib.mkOption {
      default = { };
      type = lib.types.attrsOf lib.types.str;
      example = {
        "pds.example.com" = "http://127.0.0.1:3003";
      };
      description = ''
        Public hostnames routed through this host's tunnel, and the local
        service each one reaches. Each hostname also needs a DNS record
        pointing at the tunnel (`cloudflared tunnel route dns`).
      '';
    };
  };

  config = lib.mkIf (cfg.id != null) {
    services.cloudflared = {
      enable = true;
      tunnels.${cfg.id} = {
        inherit (cfg) credentialsFile ingress;
        default = "http_status:404";
      };
    };
  };
}
