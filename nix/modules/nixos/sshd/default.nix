{ flake, ... }:
{
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    authorizedKeysInHomedir = false;

    # To match SetEnv config in vcs/default.nix
    extraConfig = ''
      AcceptEnv GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL
    '';
  };

  users.users.bjeanes.openssh.authorizedKeys.keys = with flake.lib.users.bjeanes; [
    sshKey
    previousSshKey
  ];
}
