# package.nix is from https://github.com/NixOS/nixpkgs/pull/573207, moved on
# to upstream's latest commit (it has no releases); drop this once jj-hunk-tool
# is in nixpkgs
{ pkgs, ... }:
(pkgs.callPackage ./package.nix { }).overrideAttrs (old: {
  # The Hegel property suites (tests/properties*.rs) can fail their wall-clock
  # health check on a busy build machine. Upstream CI runs them.
  cargoTestFlags = [
    "--lib"
    "--bins"
    "--test=integration"
    "--test=coverage_contract"
  ];

  # jj-hunk-tool runs `git apply` from PATH
  nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.makeWrapper ];
  postFixup = old.postFixup or "" + ''
    wrapProgram $out/bin/jj-hunk-tool --prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.gitMinimal ]}
  '';
})
