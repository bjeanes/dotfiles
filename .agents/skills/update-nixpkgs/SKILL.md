---
name: update-nixpkgs
description: Update this flake's nixpkgs input with `update-nixpkgs`, optionally requiring a release that contains a fix, is at least as new as a date, or ships at least a given package version. Use when asked to update, bump or move nixpkgs, or to pick up a security fix or package release from nixpkgs.
---

# Updating nixpkgs

`update-nixpkgs` (in the dev shell, or `nix run .#update-nixpkgs`) dry-runs
every host against recent `nixos-unstable` releases, newest first. It locks
the first release where no host has to compile anything expensive that the
cache had for the current lock. Run it from the root of the flake. It works
through up to 10 releases until one passes, evaluating every host for each.
That can take several minutes.

It contacts `channels.nixos.org`, `releases.nixos.org`,
`nix-releases.s3.amazonaws.com`, `cache.nixos.org`, `github.com`,
`codeload.github.com` and `api.github.com`. In a sandbox, allow those hosts.

## Requiring a minimum release

The script takes its floor as a nixpkgs commit, with `--containing REV`.
Whatever form the request takes, work out that commit first.

- **A fix or a PR.** Use the commit that merged it:
  `gh pr view <number> --repo NixOS/nixpkgs --json mergeCommit --jq .mergeCommit.oid`.
  A PR merged into `staging` takes longer to reach `nixos-unstable`, since it
  has to go through `staging-next` and into `master` first. Its merge commit
  still works as the floor, because the script checks ancestry.
- **A package version.** Find the nixpkgs commit that first shipped it. The
  NixOS MCP's `nix_versions` tool answers this from NixHub. If that's
  unavailable, look at the history of the package's file in nixpkgs with
  `gh api 'repos/NixOS/nixpkgs/commits?path=<path>&sha=master'`.
- **A date.** Take the newest commit on `master` up to the end of that day,
  in UTC:
  `gh api 'repos/NixOS/nixpkgs/commits?sha=master&until=<YYYY-MM-DD>T23:59:59Z&per_page=1' --jq '.[0].sha'`.

Then run `update-nixpkgs --containing <rev>`.

## Reading the result

The script prints a block for each release it checks, then a summary. Its
last lines tell you what happened.

- `no nixos-unstable release contains REV yet`. The channel hasn't caught up
  with the commit. Check https://status.nixos.org and tell the user. Don't
  reach for another branch.
- `the current lock already contains REV`. The floor doesn't require a move.
  The script carries on as if `--containing` wasn't given.
- `→ locked, as it compiles within 10% of the least`. None of the releases
  that contain the commit passed. In that case the script compares how much
  source each one has to compile, and locks the newest within 10% of the
  least. Tell the user which packages will compile and on which hosts,
  as listed in that release's block. That list only has the packages the
  cache had for the old lock. Others may already have been compiling before
  the move.
- `none of the N newest releases build on every host`. Nothing was locked,
  and `flake.lock` is unchanged. Report the summary to the user. With
  `--containing`, this means none of the qualifying releases evaluated on
  every host.

If the move crosses a release branch-off (the summary's dates span one),
Home Manager, Nixvim and nix-darwin need updating too:
`nix flake update home-manager nixvim nix-darwin`. The script hides
evaluation warnings. To see whether they warn about mismatched versions,
build a host yourself.

## Committing

Follow the earlier commits that touched `flake.lock`. A plain bump is
`chore(flake): update nixpkgs`. Use `security(flake):` or `fix(flake):` with
the reason when there is one. The body should say which release it moved
from and to, why, and what `update-nixpkgs` reported. Since pushing `main`
redeploys the hosts through comin, only push when the user asks.
