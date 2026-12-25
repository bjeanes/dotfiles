# Kiosk (sway + touchkio or Waydroid) or an interactive GNOME desktop, per
# `panel.interactive` and `panel.kiosk`.
{
  config,
  lib,
  flake,
  perSystem,
  pkgs,
  ...
}:
let
  cfg = config.panel;
  mqttHost = flake.lib.hosts.homeassistant.lan;

  swayConfig = pkgs.writeText "tulgey-kiosk.conf" ''
    output eDP-1 scale 2

    default_border none
    default_floating_border none
    xwayland disable

    # touchkio drives display power through wlopm too, and polls for changes it
    # did not make, so its MQTT display entity follows the button.
    bindsym XF86PowerOff exec ${lib.getExe pkgs.wlopm} --toggle '*'

    ${kioskExec.${cfg.kiosk}}
  '';

  kioskExec = {
    touchkio = ''
      # squeekboard only self-selects dark under Phosh; GTK_THEME picks the
      # dark stylesheet it already ships. Read once at startup.
      exec env GTK_THEME=Adwaita:dark ${lib.getExe pkgs.squeekboard}

      exec ${lib.getExe perSystem.self.touchkio} \
        --web-url=${cfg.dashboardUrl} \
        --mqtt-url=mqtt://${mqttHost}:1883 \
        --mqtt-user=tablet \
        --mqtt-password-file=${config.age.secrets."touchkio-mqtt-password".path} \
        --web-zoom=1
    '';

    # No squeekboard; Android brings its own keyboard.
    waydroid = ''
      exec ${lib.getExe config.virtualisation.waydroid.package} show-full-ui
    '';
  };

  kioskSession = {
    # greetd discards the session's output.
    command = "${config.systemd.package}/bin/systemd-cat --identifier=sway ${lib.getExe pkgs.sway} --debug --config ${swayConfig}";
    user = "tablet";
  };
in
{
  options.panel = {
    dashboardUrl = lib.mkOption {
      type = lib.types.str;
      description = "URL the kiosk session opens on.";
    };

    kiosk = lib.mkOption {
      type = lib.types.enum [
        "touchkio"
        "waydroid"
      ];
      default = "touchkio";
      description = "What the kiosk session runs. Waydroid's Android image is fetched by hand with `waydroid init`.";
    };

    interactive = lib.mkEnableOption ''
      a full GNOME desktop instead of the single-application kiosk session
    '';
  };

  config = {
    users.users.tablet = {
      isNormalUser = true;
      description = "Wall panel session";
      group = "users";
      extraGroups = [
        "video"
        "input"
      ];
      hashedPassword = "";
    };

    # The empty password above is console-only.
    services.openssh.settings.DenyUsers = [ "tablet" ];

    services.greetd = lib.mkIf (!cfg.interactive) {
      enable = true;
      settings = {
        initial_session = kioskSession;
        # Mandatory even with an autologin; same session so a dead kiosk
        # returns instead of a bare VT.
        default_session = kioskSession;
      };
    };

    # Read in-process by touchkio, so it never reaches argv or a disk copy.
    age.secrets."touchkio-mqtt-password".owner = "tablet";

    # touchkio writes brightness with plain `tee` only if it can already write
    # the file; otherwise it wants sudo or ddcutil.
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="backlight", RUN+="${pkgs.coreutils}/bin/chgrp video /sys%p/brightness", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys%p/brightness"
    '';

    virtualisation.waydroid.enable = cfg.kiosk == "waydroid";

    systemd.services.greetd.restartIfChanged = lib.mkIf (!cfg.interactive) (lib.mkForce true);

    # squeekboard gates auto-show on this key; nothing outside Phosh sets it.
    programs.dconf = {
      enable = true;
      profiles.user.databases = [
        {
          settings."org/gnome/desktop/a11y/applications".screen-keyboard-enabled = true;
        }
      ];
    };

    # For the interactive session; the kiosk itself is touchkio.
    environment.systemPackages = [ perSystem.self.touchkio ];

    services.desktopManager.gnome.enable = cfg.interactive;
    services.displayManager = lib.mkIf cfg.interactive {
      gdm.enable = true;
      autoLogin = {
        enable = true;
        user = "tablet";
      };
    };
  };
}
