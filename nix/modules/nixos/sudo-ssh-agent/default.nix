{ pkgs, ... }:
let
  # Public half of the SSH key held by the 1Password agent (the signing key in
  # home/dev/vcs.nix). Keep in sync if that key changes.
  adminKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJykg+5TulcwmeKFYSjZmnrL5/Fo4kWmOV1fAyt41Evh bjeanes@1password";

  # pam_rssh honours only `no-touch-required` and ignores every other
  # authorized_keys option, so this trusts a dedicated file holding one
  # unrestricted key rather than sharing sshd's authorized_keys.
  authKeys = pkgs.writeText "sudo-agent-authorized-keys" "${adminKey}\n";
in
{
  # Authenticate sudo with the forwarded 1Password agent (Touch ID on the
  # client) instead of a per-host password. The module is `sufficient`, so the
  # account password still works as a fallback. Assumes one admin per host:
  # sudo connects to whatever SSH_AUTH_SOCK the caller sets, so this key must
  # not be authorised for any other sudo-capable account.
  security.pam.rssh = {
    enable = true;
    settings.auth_key_file = toString authKeys;
  };
  security.pam.services.sudo.rssh = true;
}
