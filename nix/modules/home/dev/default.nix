{
  config,
  flake,
  pkgs,
  lib,
  perSystem,
  ...
}:
{
  imports = (flake.lib.nixFilesRecursive ./.);

  config = {
    home.packages = with pkgs; [
      git
      git-absorb # https://github.com/tummychow/git-absorb
      mkcert
      bat
      treefmt
      direnv
      nh
      jq
      perSystem.heddle.heddle
    ];

    # TODO: https://news.ycombinator.com/item?id=31010090 for wiring together `rg`+`fzf`+`bat`
    programs.ripgrep.enable = true;

    programs.bat.enable = true;
    programs.bat.config = {
      style = "header,grid";
      map-syntax = [
        "flake.lock:JSON"
      ];
    };

    programs.direnv = {
      enable = true;
      config.global.hide_env_diff = true;
      enableZshIntegration = true;
      enableBashIntegration = true;
      nix-direnv.enable = true;
    };

    programs.gh.enable = true;
    programs.gh.settings.aliases = {
      # https://cli.github.com/manual/gh_alias_set
      configure-repo-squash = "api repos/{owner}/{repo} --method PATCH -f allow_squash_merge=true -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY";
      configure-repo-delete-merged = "api repos/{owner}/{repo} --method PATCH -f delete_branch_on_merge=true";
      configure-repo = "!gh configure-repo-squash && gh configure-repo-delete-merged";
    };

    # `gh auth login` rewrites `config.yml`, which fails on a read-only symlink
    xdg.configFile."gh/config.yml".enable = lib.mkForce false;
    home.activation.ghConfig =
      let
        ghConfig = (pkgs.formats.yaml { }).generate "gh-config.yml" (
          { version = "1"; } // config.programs.gh.settings
        );
      in
      lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run mkdir -p "${config.xdg.configHome}/gh"
        run rm -f "${config.xdg.configHome}/gh/config.yml"
        run install -m 644 ${ghConfig} "${config.xdg.configHome}/gh/config.yml"
      '';
  };
}
