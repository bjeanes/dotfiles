# Shared hook scripts, and the commands they apply to.
{ pkgs, perSystem }:
{
  writingReview = pkgs.writeShellApplication {
    name = "writing-review";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      jq
    ];
    text = builtins.readFile ./writing-review.sh;
  };

  commentReview = pkgs.writeShellApplication {
    name = "comment-review";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      jq
    ];
    text = builtins.readFile ./comment-review.sh;
  };

  commitWrapBefore = pkgs.writeShellApplication {
    name = "commit-wrap-before";
    runtimeInputs = with pkgs; [
      coreutils
      jq
    ];
    text = builtins.readFile ./commit-wrap-before.sh;
  };

  commitWrapAfter = pkgs.writeShellApplication {
    name = "commit-wrap-after";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      perSystem.self.commit-wrap
    ];
    text = builtins.readFile ./commit-wrap-after.sh;
  };

  # A hook's `if` holds a single permission rule, so each command needs its own
  writingCommands = [
    "jj describe"
    "jj desc"
    "jj commit"
    "jj split"
    "jj new"
    "gh pr create"
    "gh pr edit"
    "gh pr comment"
    "gh pr review"
    "gh api"
  ];

  # `jj squash` is here because it can combine two descriptions
  wrapCommands = [
    "jj describe"
    "jj desc"
    "jj commit"
    "jj split"
    "jj new"
    "jj squash"
    "jj hunk"
    "git commit"
  ];
}
