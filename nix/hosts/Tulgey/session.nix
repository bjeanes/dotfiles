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
        --mqtt-password-file=${config.age.secrets."tulgey-mqtt-password".path} \
        --web-zoom=1
    '';

    # No squeekboard; Android brings its own keyboard.
    waydroid = ''
      exec ${lib.getExe waydroidKiosk}
    '';
  };

  waydroid = lib.getExe config.virtualisation.waydroid.package;

  androidProperties = {
    "persist.sys.timezone" = config.time.timeZone;
  };

  # `waydroid upgrade` is what rebuilds Android's props from `waydroid.cfg`.
  applyAndroidProperties = pkgs.writeShellApplication {
    name = "waydroid-apply-properties";
    runtimeInputs = [ pkgs.crudini ];
    text = ''
      ${lib.concatMapAttrsStringSep "\n" (
        name: value:
        "crudini --set /var/lib/waydroid/waydroid.cfg properties ${name} ${lib.escapeShellArg value}"
      ) androidProperties}
      ${waydroid} upgrade --offline
    '';
  };

  connectToAndroid = pkgs.writeShellApplication {
    name = "connect-to-android";
    runtimeInputs = [
      pkgs.gawk
      pkgs.socat
    ];
    # `waydroid status` finds Android's address the same way.
    text = ''
      android_ip=$(awk '{ print $3; exit }' /var/lib/misc/dnsmasq.waydroid0.leases)
      exec socat STDIO "TCP:$android_ip:$1"
    '';
  };
  lightSensorDiscovery = builtins.toJSON {
    name = "Illuminance";
    unique_id = "tulgey_illuminance";
    state_topic = "tulgey/illuminance";
    device_class = "illuminance";
    unit_of_measurement = "lx";
    state_class = "measurement";
    expire_after = 90; # three missed reports
    device = {
      identifiers = [ "tulgey" ];
      name = "Tulgey";
    };
  };

  # Kiosk Satellite can't see the sensor from inside Waydroid, but its adaptive
  # brightness can follow a Home Assistant entity.
  publishLightSensor = pkgs.writeShellApplication {
    name = "tulgey-publish-light-sensor";
    runtimeInputs = [
      pkgs.gnugrep
      pkgs.mosquitto
    ];
    text = ''
      sensor=$(dirname "$(grep -lx cros-ec-light /sys/bus/iio/devices/*/name)")

      options=$RUNTIME_DIRECTORY/mosquitto_pub
      (
        umask 077
        printf -- '-h ${mqttHost}\n-u tablet\n-P %s\n' "$(<"$CREDENTIALS_DIRECTORY/mqtt-password")" >"$options"
      )

      mosquitto_pub -o "$options" -r -t homeassistant/sensor/tulgey/illuminance/config \
        -m ${lib.escapeShellArg lightSensorDiscovery}

      # Report at least every 30s, sooner on a change of more than 5%.
      last="" last_at=0
      while :; do
        lux=$(<"$sensor/in_illuminance_input")
        lux=''${lux%.*}
        if [ -z "$last" ] || ((EPOCHSECONDS - last_at >= 30 || (lux - last) * 20 > last || (last - lux) * 20 > last)); then
          echo "$lux"
          last=$lux last_at=$EPOCHSECONDS
        fi
        sleep 2
      done | mosquitto_pub -o "$options" -t tulgey/illuminance -l
    '';
  };

  kioskSatellitePorts = [
    2324 # admin page
    6053 # ESPHome API
  ];

  # Runs inside Android. `dumpsys display` would be more thorough, but it holds
  # the display service's lock for up to a second.
  androidDisplayPoll = pkgs.writeText "android-display-poll" ''
    while :; do
      wakefulness=$(dumpsys power | grep -o 'mWakefulness=[A-Za-z]*')
      echo "''${wakefulness#*=} $(settings get system screen_brightness)"
      sleep 1
    done
  '';

  # When Android sleeps, Waydroid only paints its window black. It doesn't pass
  # Android's brightness through either.
  mirrorAndroidDisplay = pkgs.writeShellApplication {
    name = "waydroid-mirror-display";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.gawk
      pkgs.util-linux
      pkgs.wlopm
    ];
    text = ''
      backlight=$(echo /sys/class/backlight/*)
      max_level=$(<"$backlight/max_brightness")

      set_panel_power() {
        local runtime wayland
        runtime=/run/user/$(id -u tablet)
        wayland=$(find "$runtime" -maxdepth 1 -type s -name 'wayland-*' -printf '%f\n' | head -n 1)
        runuser -u tablet -- env XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY="$wayland" wlopm "--$1" '*'
      }

      # Act only on changes, so that a power-button toggle isn't undone until
      # Android's state next changes.
      power="" level=""
      while read -r wakefulness brightness; do
        if [ "$wakefulness" = Awake ]; then new_power=on; else new_power=off; fi
        if [ "$new_power" != "$power" ]; then
          set_panel_power "$new_power"
          power=$new_power
        fi

        if [[ $brightness =~ ^[0-9]+$ ]]; then
          new_level=$(awk -v b="$brightness" -v max="$max_level" 'BEGIN { printf "%d", b / 255 * max + 0.5 }')
          if [ "$new_level" != "$level" ]; then
            echo "$new_level" >"$backlight/brightness"
            level=$new_level
          fi
        fi
      done < <(${waydroid} shell -- sh -c "$(<${androidDisplayPoll})")
    '';
  };

  rendererWatchdog = pkgs.writeShellApplication {
    name = "waydroid-renderer-watchdog";
    runtimeInputs = [ config.systemd.package ];
    text = ''
      rebuilds=() # the last three, oldest first
      while read -r line; do
        # logcat prints a header for each log buffer, whatever the filter.
        if [[ $line == "--------- beginning of "* ]]; then continue; fi
        rebuilds+=("$EPOCHSECONDS")
        if ((''${#rebuilds[@]} > 3)); then rebuilds=("''${rebuilds[@]:1}"); fi
        if ((''${#rebuilds[@]} == 3 && EPOCHSECONDS - rebuilds[0] <= 600)); then
          echo "Kiosk Satellite rebuilt its WebView 3 times in $((EPOCHSECONDS - rebuilds[0]))s; restarting waydroid-container"
          systemctl restart waydroid-container
          # Give the restart time to work before acting again.
          exec sleep 1800
        fi
      done < <(${waydroid} shell -- logcat -v brief -T 1 -e 'rebuilding the WebView')
    '';
  };

  # Only used for the first install. Kiosk Satellite updates itself after that,
  # so bumping this won't upgrade it.
  kioskSatelliteApk = pkgs.fetchurl {
    url = "https://github.com/jxlarrea/kiosk-satellite/releases/download/2026.12.36/kiosk-satellite-2026.12.36.x86_64.apk";
    hash = "sha256-Erc0uIc//4Fmzu5zGo/9PjnIHPb373qrJsRhr2k0CcI=";
  };

  waydroidKiosk = pkgs.writeShellApplication {
    name = "waydroid-kiosk";
    runtimeInputs = [
      pkgs.gnugrep
      config.systemd.package
    ];
    text = ''
      until [ -d /var/lib/waydroid/rootfs ] && ! systemctl is-active --quiet waydroid-init.service; do
        sleep 5
      done

      # A session started under an earlier sway keeps showing the UI on that
      # sway's display, even once it has gone.
      ${waydroid} session stop || true

      # Starts the session itself if one isn't running, then blocks until the
      # session stops, as it does when the container restarts.
      sway=$PPID
      while kill -0 "$sway" 2>/dev/null; do
        ${waydroid} show-full-ui || true
        sleep 5
      done &

      until [ "$(${waydroid} prop get sys.boot_completed 2>/dev/null)" = 1 ]; do sleep 2; done
      apps=$(${waydroid} app list)
      if ! grep -qx 'packageName: me.jxl.kiosk_satellite' <<<"$apps"; then
        ${waydroid} app install ${kioskSatelliteApk}
        ${waydroid} app launch me.jxl.kiosk_satellite
      fi

      wait
    '';
  };

  kioskSession = {
    # greetd discards the session's output.
    command = "${config.systemd.package}/bin/systemd-cat --identifier=sway ${lib.getExe pkgs.sway} --verbose --config ${swayConfig}";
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
    age.secrets."tulgey-mqtt-password".owner = "tablet";

    # touchkio writes brightness with plain `tee` only if it can already write
    # the file; otherwise it wants sudo or ddcutil.
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="backlight", RUN+="${pkgs.coreutils}/bin/chgrp video /sys%p/brightness", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys%p/brightness"
    '';

    virtualisation.waydroid.enable = cfg.kiosk == "waydroid";

    # Waydroid's NAT script prefers `iptables-legacy` whenever it exists, but
    # this kernel is built without legacy xtables.
    virtualisation.waydroid.package = pkgs.waydroid.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace data/scripts/waydroid-net.sh \
          --replace-fail 'command -v iptables-legacy' 'command -v iptables' \
          --replace-fail 'command -v ip6tables-legacy' 'command -v ip6tables'
      '';
    });

    systemd.services.waydroid-init = lib.mkIf (cfg.kiosk == "waydroid") {
      description = "Fetch Waydroid's Android image";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      # `waydroid init` creates rootfs once the image is in place.
      unitConfig.ConditionPathIsDirectory = "!/var/lib/waydroid/rootfs";
      serviceConfig = {
        # The download is about 1 GB; `exec` keeps a deploy from waiting on it.
        Type = "exec";
        ExecStart = pkgs.writeShellScript "waydroid-init" ''
          set -e
          ${waydroid} init
          ${lib.getExe applyAndroidProperties}
        '';
        Restart = "on-failure";
        RestartSec = "1min";
      };
    };

    systemd.services.waydroid-properties = lib.mkIf (cfg.kiosk == "waydroid") {
      description = "Apply Tulgey's Android properties to Waydroid";
      wantedBy = [ "waydroid-container.service" ];
      before = [ "waydroid-container.service" ];
      # Until `waydroid init` has created the rootfs, `waydroid-init` applies the
      # properties itself.
      unitConfig.ConditionPathIsDirectory = "/var/lib/waydroid/rootfs";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe applyAndroidProperties;
      };
    };

    systemd.services."waydroid-forward@" = {
      description = "Forward port %i to Waydroid's Android";
      serviceConfig = {
        ExecStart = "${lib.getExe pkgs.socat} TCP-LISTEN:%i,fork,reuseaddr \"EXEC:${lib.getExe connectToAndroid} %i\"";
        DynamicUser = true;
        Restart = "always";
      };
    };
    systemd.targets.multi-user.wants = lib.mkIf (cfg.kiosk == "waydroid") (
      map (port: "waydroid-forward@${toString port}.service") kioskSatellitePorts
    );
    networking.firewall.allowedTCPPorts = lib.mkIf (cfg.kiosk == "waydroid") kioskSatellitePorts;

    systemd.services.tulgey-light-sensor = lib.mkIf (cfg.kiosk == "waydroid") {
      description = "Publish Tulgey's ambient light sensor to Home Assistant";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        ExecStart = lib.getExe publishLightSensor;
        DynamicUser = true;
        LoadCredential = "mqtt-password:${config.age.secrets."tulgey-mqtt-password".path}";
        RuntimeDirectory = "tulgey-light-sensor";
        RuntimeDirectoryMode = "0700";
        Restart = "always";
        RestartSec = "10s";
      };
    };

    systemd.services.waydroid-mirror-display = lib.mkIf (cfg.kiosk == "waydroid") {
      description = "Mirror Android's screen state and brightness onto the panel";
      wantedBy = [ "multi-user.target" ];
      after = [ "waydroid-container.service" ];
      serviceConfig = {
        ExecStart = lib.getExe mirrorAndroidDisplay;
        # `waydroid shell` exits whenever Android isn't running.
        Restart = "always";
        RestartSec = "10s";
      };
    };

    systemd.services.waydroid-renderer-watchdog = lib.mkIf (cfg.kiosk == "waydroid") {
      description = "Restart Waydroid when Kiosk Satellite's WebView can't recover";
      wantedBy = [ "multi-user.target" ];
      after = [ "waydroid-container.service" ];
      serviceConfig = {
        ExecStart = lib.getExe rendererWatchdog;
        Restart = "always";
        RestartSec = "10s";
      };
    };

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
