{
  lanSubnet = "10.10.10.0/24";
  hosts = {
    nas = rec {
      zt = "10.144.70.159";
      ts = "100.120.117.108";
      lan = "10.10.10.10";
      addresses = [
        ts
        zt
        lan
      ];
    };

    tumtum = rec {
      zt = "10.144.119.0";
      ts = "100.87.76.44";
      lan = "10.10.10.46";
      addresses = [
        ts
        zt
        lan
      ];

      hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA9/LnXIRJW8TfdfNnCBuo5HfU+fIUxLHMex9dBycClU";

      # NUC8i7HVK (Hades Canyon), 4c/8t.
      builder = {
        system = "x86_64-linux";
        maxJobs = 2;
        cores = 4;
        speedFactor = 2;
      };
    };

    borogrove = rec {
      zt = "10.144.230.45";
      ts = "100.125.176.115";
      lan = "10.10.10.104";
      addresses = [
        ts
        zt
        lan
      ];

      hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDwjs401oUl5CYv0bijTQyHQgRFJuCGbcpgUzrYSlMak";

      # OptiPlex 7070 SFF: 6 cores, 15G, no swap. `maxJobs * cores` is kept at
      # the core count on purpose
      builder = {
        system = "x86_64-linux";
        maxJobs = 2;
        cores = 3;
        speedFactor = 3;
      };
    };

    brillig = rec {
      zt = "10.144.152.237";
      ts = "100.86.7.22";
      lan = "10.10.10.246";
      addresses = [
        ts
        zt
        lan
      ];

      hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPGIUDOsRo5QmbXpUNqan5WjasENTVtrfEe3XQFxkaZJ";

      # OptiPlex 7070 SFF: 6 cores, 15G, no swap. `maxJobs * cores` is kept at
      # the core count on purpose
      builder = {
        system = "x86_64-linux";
        maxJobs = 2;
        cores = 3;
        speedFactor = 3;
      };
    };

    tulgey = rec {
      ts = "100.104.207.113";
      lan = "10.10.10.221";
      zt = "10.144.69.75";
      addresses = [
        ts
        zt
        lan
      ];

      hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPJObRh7ekCViBEsHYTyNFz8RXHJYxNKL1NcMxKwUVIw";

      buildClient = true;
    };

    homeassistant = rec {
      aliases = [
        "hass"
        "home-assistant"
      ];
      # The SSH add-on, not HA OS's debug-only sshd on 22222
      ssh = {
        User = "root";
        Port = 2222;
      };
      zt = "10.144.245.56";
      ts = "100.80.108.14";
      lan = "10.10.10.50";
      addresses = [
        ts
        zt
        lan
      ];
    };

    bandersnatch = rec {
      zt = "10.144.79.92";
      ts = "100.101.219.23";
      ageHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIETQmhtMDzi7+bSQDH1KKRSYwexyKo1hLKhrOwX+lISn";
      addresses = [
        ts
        zt
      ];
    };

    jabberwocky = rec {
      zt = "10.144.6.239";
      ts = "100.126.78.67";
      ageHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMIBQJqxK9ve357EGtKmnXhGLUD+3yPNfhEhmDw5vNcZ";
      addresses = [
        ts
        zt
      ];
    };
  };
}
