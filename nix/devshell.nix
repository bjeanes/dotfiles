{
  inputs,
  pkgs,
  system,
  ...
}:

let
  # Evaluates and builds on the target, so the working copy deploys without
  # committing or building anything for Linux locally.
  push-local-flake = pkgs.writeShellApplication {
    name = "push-local-flake";
    runtimeInputs = with pkgs; [
      jq
      jujutsu
    ];
    text = ''
      if [[ $# -lt 1 || $# -gt 2 ]]; then
        echo "usage: push-local-flake <Host> [test|switch|boot|dry-activate]" >&2
        exit 1
      fi

      host="$1"
      action="''${2:-test}"
      target="''${host,,}"

      cd "$(jj root)"

      # Flakes only see files git tracks, which new files aren't until jj
      # snapshots them
      jj status >/dev/null

      src="$(nix flake archive --json --to "ssh-ng://$target" | jq -r .path)"

      ssh -t "$target" sudo nixos-rebuild "$action" --flake "path:$src#$host"
    '';
  };

  # Decrypts with my age identity from 1Password. agenix runs age once per
  # file, so the identity has to be a file that can be read more than once.
  agenix = pkgs.writeShellApplication {
    name = "agenix";
    text = ''
      identity=$(mktemp)
      trap 'rm -f "$identity"' EXIT
      op read --account jeanes-liu.1password.com \
        "op://Private/fcirzsvwf7zvus3unnl5s6edsi/identity.txt" >"$identity"
      ${inputs.agenix.packages.${system}.default}/bin/agenix -i "$identity" "$@"
    '';
  };
in
pkgs.mkShell {
  nativeBuildInputs =
    (with pkgs; [
      treefmt
      nixfmt
      # python310Packages.mdformat
      shfmt
      nh
      push-local-flake
      agenix
      uv # runs mcp-nixos for .mcp.json; nixpkgs' is broken
    ])
    ++ (with inputs; [
      self.packages.${system}.nvim
      self.packages.${system}.update-nixpkgs
    ]);
}
