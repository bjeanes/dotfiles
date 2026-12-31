# Claude Code's global rules, plus a `claude` that picks the install and signs
# in from agenix. Settings stay as they are on each machine.
{
  config,
  inputs,
  lib,
  osConfig,
  perSystem,
  pkgs,
  ...
}:
let
  claudeContext = lib.concatStrings (
    [ (builtins.readFile config.agents.context) ]
    ++ lib.optionals (builtins.pathExists ./context.md) [ (builtins.readFile ./context.md) ]
  );

  # The newest install there is: Anthropic's own installer (it updates itself),
  # then Homebrew's, then nixpkgs' as the baseline. The token is a long-lived
  # one from `claude setup-token`, kept in agenix, so each machine needn't log
  # in separately. It is used wherever it is readable (a recipient that owns
  # it); elsewhere this is plain `claude` with its usual login.
  claude = pkgs.writeShellApplication {
    name = "claude";
    # Without one, Home Manager only passes its plugins to its own wrapper
    passthru.version = pkgs.claude-code.version;
    text = ''
      real=${lib.getExe pkgs.claude-code}
      for installed in "$HOME/.local/bin/claude" /opt/homebrew/bin/claude /usr/local/bin/claude; do
        if [[ -x $installed ]]; then
          real=$installed
          break
        fi
      done

      # Set at all, even empty, leaves it alone: `CLAUDE_CODE_OAUTH_TOKEN= claude`
      # runs on the regular login
      token=/run/agenix/claude-code-oauth-token
      if [[ ! -v CLAUDE_CODE_OAUTH_TOKEN && -r $token ]]; then
        CLAUDE_CODE_OAUTH_TOKEN=$(tr -d '\r\n' <"$token")
        export CLAUDE_CODE_OAUTH_TOKEN
      fi

      exec "$real" "$@"
    '';
  };

  hasSecret = name: (osConfig.age.secrets or { }) ? ${name};

  homeAssistantMcp = pkgs.writeShellApplication {
    name = "home-assistant-mcp";
    runtimeInputs = with pkgs; [
      coreutils
      uv
    ];
    text = ''
      # Not as an argument, since `ps` shows those to every user
      SSE_URL=$(tr -d '\r\n' <${osConfig.age.secrets.homeassistant-mcp-url.path})
      export SSE_URL
      exec uvx mcp-proxy@0.13.0 --transport streamablehttp
    '';
  };

  claudeRulesDir = pkgs.linkFarm "claude-rules" (
    lib.mapAttrsToList (name: path: {
      name = "${name}.md";
      inherit path;
    }) (config.agents.rules // { context7 = ./rules/context7.md; })
  );

  # Ahead of Homebrew's own bin, which `brew shellenv` puts first
  pathInit = ''
    export PATH="${claude}/bin:$PATH"
  '';

  revdiffSrc = pkgs.applyPatches {
    name = "revdiff-source";
    src = inputs.revdiff;
    patches = [ ./revdiff-rex.patch ];
  };

  revdiffLauncher = "${revdiffSrc}/.claude-plugin/skills/revdiff/scripts/launch-revdiff.sh";

  jjReview = pkgs.runCommandLocal "jj-review-skill" { } ''
    cp -r ${./skills/jj-review} $out
    chmod -R u+w $out
    patchShebangs $out/scripts
    substituteInPlace $out/scripts/jj-review-loop.sh --replace-fail @launcher@ ${revdiffLauncher}
    substituteInPlace $out/SKILL.md --replace-fail @out@ $out
  '';

  writingReview = pkgs.writeShellApplication {
    name = "writing-review";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      jq
    ];
    text = builtins.readFile ./hooks/writing-review.sh;
  };

  commentReview = pkgs.writeShellApplication {
    name = "comment-review";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      jq
    ];
    text = builtins.readFile ./hooks/comment-review.sh;
  };

  commitWrapBefore = pkgs.writeShellApplication {
    name = "commit-wrap-before";
    runtimeInputs = with pkgs; [
      coreutils
      jq
    ];
    text = builtins.readFile ./hooks/commit-wrap-before.sh;
  };

  commitWrapAfter = pkgs.writeShellApplication {
    name = "commit-wrap-after";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      perSystem.self.commit-wrap
    ];
    text = builtins.readFile ./hooks/commit-wrap-after.sh;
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

  wrapHooks =
    script:
    map (command: {
      type = "command";
      "if" = "Bash(${command} *)";
      command = lib.getExe script;
    }) wrapCommands;
in
{
  home.packages = [ inputs.revdiff.packages.${pkgs.stdenv.hostPlatform.system}.default ];

  programs.claude-code = {
    enable = lib.mkDefault config.workstation.enable;
    package = claude;
    context = claudeContext;
    rulesDir = claudeRulesDir;

    # Through a marketplace, since `plugins` links the plugin in as a symlink.
    # revdiff's manifest names its skills directory, which then resolves into
    # the store, outside the link, and Claude Code skips it.
    marketplaces.revdiff = revdiffSrc;
    settings.enabledPlugins."revdiff@revdiff" = true;

    skills.jj-review = jjReview;
    skills.write-as-me = config.agents.skills.write-as-me;

    agents.writing-reviewer = pkgs.replaceVars config.agents.writingReviewerTemplate {
      tools = "Read, Grep, Glob, Bash";
      model = "inherit";
      rules = "~/.claude/rules";
    };

    # Elsewhere, the server can't read its secret and fails to start
    mcpServers =
      lib.optionalAttrs (hasSecret "homeassistant-mcp-url") {
        home-assistant = {
          type = "stdio";
          command = lib.getExe homeAssistantMcp;
        };
      }
      // lib.optionalAttrs (hasSecret "unifi-mcp-password") {
        unifi = {
          type = "stdio";
          command = lib.getExe' pkgs.uv "uvx";
          args = [ "unifi-network-mcp@0.45.0" ];
          env = {
            UNIFI_NETWORK_HOST = "10.10.10.254";
            UNIFI_NETWORK_CONTROLLER_TYPE = "proxy";
            UNIFI_NETWORK_USERNAME = "mcp";
            UNIFI_NETWORK_PASSWORD_FILE = osConfig.age.secrets.unifi-mcp-password.path;
            UNIFI_NETWORK_TOOL_PERMISSION_MODE = "confirm";
            UNIFI_POLICY_NETWORK_FIREWALL_POLICIES_DELETE = "true";
          };
        };
      }
      // {
        # Not `rex`, which would clash with Rex's own skills and CLI
        superlogical = {
          type = "http";
          url = "https://www.superlogical.com/rex/community-mcp";
        };

        # Signs in over OAuth with `/mcp`, once per machine
        silverbullet = {
          type = "http";
          url = "https://silverbullet.griffin-climb.ts.net/.mcp";
        };
      };

    # Rules loaded at the start of a session lose their pull as it grows, so
    # bring the writing rules back just before text goes out under my name.
    # Declaring PreToolUse replaces any PreToolUse list added to settings.json
    # by hand.
    settings.hooks.PreToolUse = [
      {
        matcher = "Bash";
        hooks = map (command: {
          type = "command";
          "if" = "Bash(${command} *)";
          command = lib.getExe writingReview;
        }) writingCommands;
      }
      {
        matcher = "Bash";
        hooks = wrapHooks commitWrapBefore;
      }
    ];

    # After the edit, since fixing a comment is just another edit. Declaring
    # PostToolUse likewise replaces a list added to settings.json by hand.
    settings.hooks.PostToolUse = [
      {
        matcher = "Bash";
        hooks = wrapHooks commitWrapAfter;
      }
      {
        matcher = "Edit|MultiEdit|Write";
        hooks = [
          {
            type = "command";
            command = lib.getExe commentReview;
          }
        ];
      }
    ];

    # Merged into the writable settings.json at activation, so `/config` and
    # permission prompts can still write to it. A declared list replaces that
    # list in the file, though lists from other settings files still combine.
    mutableSettings = true;

    # Homebrew and Nix keep their copies current; the built-in updater would
    # reinstall through whichever npm is first in PATH (mise's). Anthropic's
    # installer does rely on it, so this needs revisiting if that's used.
    settings.env.DISABLE_AUTOUPDATER = "1";

    # Claude Code deletes transcripts older than this at startup (default 30)
    settings.cleanupPeriodDays = 3650;

    # Replaces the global allow list in settings.json on each switch, so a rule
    # added there by hand belongs here too. Project ones go in each project's
    # .claude/settings.local.json.
    settings.permissions.allow = [
      "Skill(jj-review)"
      "mcp__context7__query-docs"
      "Bash(docker build *)"
      "Bash(docker compose *)"
      "Bash(jj diff *)"
      "Bash(jj log *)"
      "Bash(jj st *)"
      "Bash(jj squash *)"
    ];

    # Sandboxed `nix` commands need the daemon and their per-user cache and state
    settings.sandbox = {
      network.allowUnixSockets = [ "/nix/var/nix/daemon-socket/socket" ];
      filesystem = {
        allowRead = [
          "/nix/store"
          "~/.cache/nix"
          "~/.local/share/nix"
          "~/.nix-defexpr"
        ];
        allowWrite = [ "~/.cache/nix" ];

        # The sandbox matches resolved paths. /run/agenix links to a generation
        # under /run/agenix.d. On macOS, /run itself links to /private/var/run.
        denyRead = [
          (if pkgs.stdenv.hostPlatform.isDarwin then "/private/var/run/agenix.d" else "/run/agenix.d")
        ];
      };

      # revdiff's launcher opens its overlay through tmux's socket, or through
      # `osascript` for Ghostty and iTerm2, all of which the sandbox blocks.
      # jj-review's loop runs the launcher for each change.
      #
      # `rex` is excluded rather than its socket allowed. With the socket
      # allowed, any sandboxed command could `rex run` something unsandboxed
      # and `rex capture` its output, or read any other terminal.
      excludedCommands = [
        "${revdiffLauncher}*"
        "${jjReview}/scripts/jj-review-loop.sh*"
        "rex *"
      ];
    };
  };

  programs.zsh.profileExtra = lib.mkIf (
    config.programs.claude-code.enable && pkgs.stdenv.hostPlatform.isDarwin
  ) (lib.mkAfter pathInit);
  programs.bash.profileExtra = lib.mkIf (
    config.programs.claude-code.enable && pkgs.stdenv.hostPlatform.isDarwin
  ) (lib.mkAfter pathInit);
}
