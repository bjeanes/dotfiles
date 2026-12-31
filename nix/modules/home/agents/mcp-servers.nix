# MCP servers shared by the agent harnesses. Servers that need a secret are
# only included on machines that can read it, since they fail to start without
# it.
{
  lib,
  osConfig,
  pkgs,
}:
let
  hasSecret = name: (osConfig.age.secrets or { }) ? ${name};

  homeAssistantMcp = pkgs.writeShellApplication {
    name = "home-assistant-mcp";
    runtimeInputs = with pkgs; [
      coreutils
      uv
    ];
    text = ''
      # Not as an argument, since `ps` shows those to every user
      SSE_URL=$(tr -d '\r\n' <${osConfig.age.secrets.homeassistant-mcp-url.path})
      export SSE_URL
      exec uvx mcp-proxy@0.13.0 --transport streamablehttp
    '';
  };

  context7Mcp = pkgs.writeShellApplication {
    name = "context7-mcp";
    runtimeInputs = with pkgs; [
      coreutils
      nodejs
    ];
    text = ''
      # Not as an argument, since `ps` shows those to every user
      CONTEXT7_API_KEY=$(tr -d '\r\n' <${osConfig.age.secrets.context7-api-key.path})
      export CONTEXT7_API_KEY
      exec npx -y @upstash/context7-mcp@4.9.21
    '';
  };
in
lib.optionalAttrs (hasSecret "context7-api-key") {
  context7 = {
    type = "stdio";
    command = lib.getExe context7Mcp;
  };
}
// lib.optionalAttrs (hasSecret "homeassistant-mcp-url") {
  home-assistant = {
    type = "stdio";
    command = lib.getExe homeAssistantMcp;
  };
}
// lib.optionalAttrs (hasSecret "unifi-mcp-password") {
  unifi = {
    type = "stdio";
    command = lib.getExe' pkgs.uv "uvx";
    args = [ "unifi-network-mcp@0.45.0" ];
    env = {
      UNIFI_NETWORK_HOST = "10.10.10.254";
      UNIFI_NETWORK_CONTROLLER_TYPE = "proxy";
      UNIFI_NETWORK_USERNAME = "mcp";
      UNIFI_NETWORK_PASSWORD_FILE = osConfig.age.secrets.unifi-mcp-password.path;
      UNIFI_NETWORK_TOOL_PERMISSION_MODE = "confirm";
      UNIFI_POLICY_NETWORK_FIREWALL_POLICIES_DELETE = "true";
    };
  };
}
// {
  # Not `rex`, which would clash with Rex's own skills and CLI
  superlogical = {
    type = "http";
    url = "https://www.superlogical.com/rex/community-mcp";
  };

  # Signs in over OAuth with `/mcp`, once per machine
  silverbullet = {
    type = "http";
    url = "https://silverbullet.griffin-climb.ts.net/.mcp";
  };
}
