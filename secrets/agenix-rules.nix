let
  recipient = name: builtins.readFile ./recipients/${name}.pub;

  borogrove = recipient "borogrove";
  brillig = recipient "brillig";
  tumtum = recipient "tumtum";
  tulgey = recipient "tulgey";

  bandersnatch = recipient "bandersnatch";
  jabberwocky = recipient "jabberwocky";

  bjeanes = recipient "bjeanes";

  users = [ bjeanes ];
  systems = [
    tumtum
    borogrove
    brillig
    tulgey
  ];

  all = systems ++ users;

  # For coding agents' tokens and MCP credentials
  claudeCode = users ++ [
    bandersnatch
    jabberwocky
  ];
in
{
  "default-password.age".publicKeys = all;

  # non-ephemeral tailscale services tagged with tag:home,tag:server
  "tailscale-auth-server.age".publicKeys = all;

  # ephemeral tailscale services tagged with tag:home,tag:service
  "tailscale-auth-service.age".publicKeys = all;

  # OAuth client (services, devices:core) that defines Tailscale Services, as
  # TS_API_CLIENT_ID= and TS_API_CLIENT_SECRET= lines
  "tailscale-oauth-services.age".publicKeys = all;

  "sonarr-api-key.age".publicKeys = all;
  "radarr-api-key.age".publicKeys = all;
  "radarr4k-api-key.age".publicKeys = all;

  "lidarr-api-key.age".publicKeys = all;
  "prowlarr-api-key.age".publicKeys = all;
  "homeassistant-api-key.age".publicKeys = all;
  "plex-token.age".publicKeys = all;
  "tautulli-api-key.age".publicKeys = all;

  # Homepage dashboard widgets
  "bazarr-api-key.age".publicKeys = all;
  "sabnzbd-api-key.age".publicKeys = all;
  "seerr-api-key.age".publicKeys = all;
  "autobrr-api-key.age".publicKeys = all;
  "qui-api-key.age".publicKeys = all;
  "tracearr-api-key.age".publicKeys = all;
  "immich-homepage-api-key.age".publicKeys = all;
  "plex-dashboard-token.age".publicKeys = all;
  "bookorbit-dashboard-username.age".publicKeys = all;
  "bookorbit-dashboard-password.age".publicKeys = all;
  "unifi-api-key.age".publicKeys = all;
  "nextdns-api-key.age".publicKeys = all;
  "nextdns-profile.age".publicKeys = all;

  "tracearr-jwt-secret.age".publicKeys = all;
  "tracearr-cookie-secret.age".publicKeys = all;

  "yuvomi-session-secret.age".publicKeys = all;
  "yuvomi-db-encryption-key.age".publicKeys = all;

  "bookorbit-jwt-secret.age".publicKeys = all;
  "bookorbit-podcast-encryption-key.age".publicKeys = all;
  "bookorbit-setup-bootstrap-token.age".publicKeys = all;
  "bookorbit-book-request-encryption-key.age".publicKeys = all;

  "tulgey-mqtt-password.age".publicKeys = [
    bjeanes
    tulgey
  ];

  "claude-code-oauth-token.age".publicKeys = claudeCode;
  "context7-api-key.age".publicKeys = claudeCode;
  "homeassistant-mcp-url.age".publicKeys = claudeCode;
  "unifi-mcp-password.age".publicKeys = claudeCode;
  "opencode-api-key.age".publicKeys = claudeCode;

  # Upload permissions, plus job.create and job.read to pause Immich's jobs
  "immich-go-api-key.age".publicKeys = [
    bjeanes
    bandersnatch
    jabberwocky
  ];

  # asset.read, asset.view and person.read
  "wherewasi-immich-api-key.age".publicKeys = [
    bjeanes
    borogrove
  ];

  "openrouter-api-key.age".publicKeys = [
    bjeanes
    brillig
  ];

  "moltis-vault-recovery-key.age".publicKeys = [
    bjeanes
    brillig
  ];

  "wg-private-key.age".publicKeys = [
    bjeanes
    borogrove
  ];
  "wg-preshared-key.age".publicKeys = [
    bjeanes
    borogrove
  ];
  "wg-addresses.age".publicKeys = [
    bjeanes
    borogrove
  ];

  # Credentials JSON from `cloudflared tunnel create borogrove`
  "cloudflared-borogrove.age".publicKeys = [
    bjeanes
    borogrove
  ];

  # PDS_JWT_SECRET=, PDS_ADMIN_PASSWORD=,
  # PDS_PLC_ROTATION_KEY_K256_PRIVATE_KEY_HEX= and PDS_EMAIL_SMTP_URL= lines
  "pds-env.age".publicKeys = [
    bjeanes
    borogrove
  ];
}
