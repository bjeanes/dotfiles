{
  lib,
  fetchFromGitHub,
  rustPlatform,
  git,
  installAgentSkills,
  jujutsu,
  nix-update-script,
  writableTmpDirAsHomeHook,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "jj-hunk-tool";
  version = "0.1.0-unstable-2026-11-27";

  src = fetchFromGitHub {
    owner = "mvzink";
    repo = "jj-hunk-tool";
    rev = "e153a484376f82de75bc527cebc8e2858d040bf2";
    hash = "sha256-ha4zJ6qKw1KHAsLAV5i5W80h/4cnRueDPLo44W70k0s=";
  };

  cargoHash = "sha256-JKfV6Ml6W/j0YbQSVzIwHi9z0kKGEhAlqr+oZvdMh4Q=";

  __structuredAttrs = true;

  # Installs upstream's skills/ into $out/share/skills/jj-hunk-tool.
  nativeBuildInputs = [ installAgentSkills ];

  # Integration tests drive a real jj repository.
  nativeCheckInputs = [
    git
    jujutsu
    writableTmpDirAsHomeHook
  ];

  passthru.updateScript = nix-update-script {
    extraArgs = [ "--version=branch" ];
  };

  meta = {
    description = "Non-interactive hunk-level operations for Jujutsu (jj)";
    homepage = "https://github.com/mvzink/jj-hunk-tool";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ sei40kr ];
    mainProgram = "jj-hunk-tool";
  };
})
