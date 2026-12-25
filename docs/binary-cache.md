# Sharing the builds: Cachix and release downloads

**Status (2026-12-22): the cache is live.** `rattle-nix.cachix.org` serves `rattle`, `antt`, `rattle-sdk` and
`rattle-notices`, signed with the key below; the README tells users how to add it. A self-hosted runner fills it on
every push to `main` that changes more than documentation. The first GitHub release is `rattle-0-unstable-2026-12-17`,
from `main` `460a856`.

Two channels, for two kinds of user:

| Who                     | Gets                                                     | From                                         |
| ----------------------- | -------------------------------------------------------- | -------------------------------------------- |
| Nix users, on any Linux | `rattle`, `antt` and `rattle-sdk`, downloaded, not built | the Cachix cache `rattle-nix`                |
| Users without Nix       | the compiler binary, its licences and checksums          | a GitHub release (`packages.release-assets`) |

## What is published

**The cache** holds the runtime closures of `rattle`, `antt`, `rattle-sdk` and `rattle-notices` (the licences of what
the compiler links; from the next push on), as `just cache-push` sends them, minus what cache.nixos.org already serves:
Cachix uploads only paths missing from the cache and its upstreams. What is left is this flake's own outputs and their
inputs nobody else caches: the compiler, AnTT, the SDK tree, the Bazel repository cache and every file in it, and the
patched Bazel Rust toolchain. Measured 2026-12-22 at upstream `3237c14`: 321 paths in the three closures, 50 of them
(874 MiB) on cache.nixos.org, leaving 271 paths and 1.77 GiB of NAR for this cache, before Cachix's compression: the
Rust toolchain 829 MiB, the SDK tree with upstream's source 666 MiB, the compiler 107 MiB, AnTT 61 MiB, 262 Bazel
dependency files about 110 MiB. Each upstream bump adds a similar set; check it against the plan's storage limit and
retention settings.

Store paths must match exactly for a download to happen. The compiler, AnTT and the notices are built from the input
`nixpkgs-bootstrap`, so a user's flake may make `nixpkgs` follow its own and still download them; only the SDK is then
built locally.

**The release** is `packages.release-assets` (`just release-assets`):

- `rattle-<version>-x86_64-linux`: the bootstrapped compiler, a static-pie executable. The derivation sets
  `allowedReferences = []`, so it fails to build if any file names a store path (mutation-checked: adding a dynamically
  linked binary fails with `is not allowed to refer to the following paths`);
- `LICENSE` and `NOTICE`, upstream's: Apache-2.0 asks for both with every copy;
- `rattle-<version>-x86_64-linux-notices.tar.gz` (`packages.rattle-notices`): the licences and notices of everything
  linked into the binary, collected by upstream's `bootstrap/notices.sh`, which says they have "to go wherever those
  go". The release of 2026-12-22 first went out without it; it was added the same day;
- `SHA256SUMS`, and `PROVENANCE.md`: the upstream and rattle-nix revisions, and how to rebuild and compare.

A user without Nix puts the binary at `rattle/build/rattle` in a checkout of the named upstream revision and uses
upstream's own Bazel setup. That path is not tested here: this machine runs NixOS.

## Setting up (owner only, once)

1. **Create the cache** (done 2026-12-22) at <https://app.cachix.org>: name `rattle-nix` (another name or key means
   changing `CACHIX_CACHE` and `CACHIX_KEY` in the `justfile`, the README and this file, and breaks every project whose
   own flake names them), public, signing managed by Cachix. Keep `cache.nixos.org` as an upstream, so pushes skip
   nixpkgs' paths.
1. **Note its public key**: `rattle-nix.cachix.org-1:sOEoRj4v0NaSBUCUK3UCXZRjPz0RRXQukqbLKu60RQA=` (§ Using the cache).
   Done 2026-12-22; the cache's API serves the same key, priority 41 (cache.nixos.org: 40).
1. **Create an auth token**: a per-cache token with write access, never a personal one (a personal token can manage and
   delete caches, and this one sits in a GitHub secret and on a CI runner), and store it in sops:
   `nixos-desktop-configurations` declares `cachix-auth-token` in `secrets/tomasz-secrets.yaml` (a placeholder until
   then; `sops secrets/tomasz-secrets.yaml` replaces it). After a switch it is `/run/secrets/tomasz-cachix-auth-token`,
   which `just cache-push` reads itself; no shell exports it on its own, so no other program is handed a token that can
   sign.
1. **On GitHub**, in the repository's settings:
   - environment `cachix`, deployment branches restricted to `main` (done 2026-12-22). The token is a secret of this
     environment, never of the repository: `cache.yml` names the environment, so only a run on `main` receives it, while
     a repository secret would reach a workflow pushed to, or dispatched on, any branch. Anything pushed with the token
     is signed with the cache's key, so a stolen token could plant a binary under a path not yet pushed; revoking stops
     new uploads but recalls nothing;
   - its secret `CACHIX_AUTH_TOKEN` (done 2026-12-22), from the sops copy without the value touching a command line; the
     repository holds no secret of that name:

     ```bash
     sops -d --extract '["cachix-auth-token"]' secrets/tomasz-secrets.yaml |
       gh secret set CACHIX_AUTH_TOKEN --env cachix --repo tomasz-feliksik/rattle-nix
     ```

   - Actions → General → fork pull request workflows: require approval for all external contributors (done 2026-12-22;
     the default approves only a first-time contributor, after which a fork's pull request could rewrite a workflow to
     run on the self-hosted runner);
   - after the runner is active (next step), variable `RATTLE_RUNNER` = `true` (done 2026-12-22). Without it
     `.github/workflows/cache.yml` skips its job, so nothing queues for a runner that does not exist;
   - Actions → General → allowed actions (done 2026-12-22): only GitHub's own and `cachix/install-nix-action@*`, each
     pinned to a full commit. A workflow that uses another action fails until it is added here;
   - rulesets, neither with a bypass, so they bind the owner too (done 2026-12-22): `main` takes no force-push or
     deletion; a `rattle-*` tag cannot be moved or deleted;
   - immutable releases (done 2026-12-22): a published release's files can no longer change. It applies to releases
     published after it was enabled, so `rattle-0-unstable-2026-12-17` is not covered;
   - Security → private vulnerability reporting (done 2026-12-22).
1. **The runner**: a self-hosted runner labelled `rattle-nix`, on a machine with Nix, `big-parallel` and about 32 GiB.
   Active since 2026-12-22 on this project's machine, configured in `nixos-desktop-configurations` (story
   `nixos-desktop-configurations-htgr`, its `docs/GITHUB-RUNNER.md`): nixpkgs' `services.github-runners`, ephemeral,
   `DynamicUser`, in `ci.slice`, building through the host's Nix daemon. The host refuses any job that is not a push to
   `main` or a manual run on it, whatever the workflow says, and keeps the job off its LAN; both are tested in a VM
   there. It needs a fine-grained token for this repository only, with Administration read and write: an ephemeral
   runner registers again after every job, and a registration token lasts an hour. The token is in that repository's
   sops file.
1. **First push** (done 2026-12-22, by hand, at `e59af0e`). The runner fills the cache on the next push to `main`, or
   run the workflow by hand (`workflow_dispatch`). Without a runner, push from a machine that has built everything:
   `nix develop .#ci --command just cache-push`, with the token in the file above or in `CACHIX_AUTH_TOKEN`.
1. **Then the README** (done 2026-12-22): add the cache under Installation (§ Using the cache, with the real key) and
   the release under a "Without Nix" heading, and say in Trust assumptions who builds and signs what the cache serves.

## Publishing

**The cache, automatically**: `.github/workflows/cache.yml` runs on every push to `main` that changes more than
Markdown, never on `pull_request` (the repository is public; a fork must not run code on the build machine). It runs
`just check-full`, every check in the sandbox with the compiler included, and only when that passes, `just cache-push`.
One run at a time; a newer push waits rather than cancelling a bootstrap hours in. The published outputs stay rooted on
the runner's machine (`RATTLE_NIX_GC_ROOTS`, outside the checkout that is wiped after each job), so the compiler is
built again only when its inputs change. The checks themselves are not rooted: after a garbage collection they run
again, about 20 minutes.

**The cache, by hand**: `just cache-push`. It refuses without a token, with uncommitted changes, or at a commit that
GitHub's `main`, fetched at that moment, does not contain. That guards against mistakes, not against whoever holds the
token. It builds into GC roots under `.gc-roots/` (a scheduled `nix-gc` removed unrooted outputs mid-session here,
2026-12-22), taking inputs from cache.nixos.org only, and pushes. Then `just cache-verify` compares every path of the
closures with what the cache serves, by NAR hash and signature: `cachix push` skips a path the cache already holds, so
its success would not reveal one planted there earlier. Paths this machine already had keep whatever origin they had.

`just cache-verify` alone compares the roots of the last local `just cache-push`, which may be older than `main`.

**Removing a path**: in the Cachix dashboard, the cache's Search tab (`app.cachix.org/cache/rattle-nix#search`), as an
admin: paste the full store path; Delete is the last, untitled column. The publishing token cannot do it: the API call,
`DELETE /api/v1/cache/rattle-nix/<hash>.narinfo`, answers 403 (2026-12-22). Whoever uses a commit that names a removed
path builds it from source.

**A release**, once the owner accepts the reproducibility evidence (README, Trust assumptions): so far one machine has
built the compiler twice with identical output (2026-12-22), and no second machine has built it:

```bash
nix develop .#ci --command just release-assets   # same guards as cache-push
version=$(nix eval --raw .#rattle.version)
gh release create "rattle-$version" .gc-roots/release-assets/* --draft \
  --target "$(git rev-parse HEAD)" \
  --title "Rattle compiler $version (unofficial build)" \
  --notes-file .gc-roots/release-assets/PROVENANCE.md

# Check the draft as a user would get it; nothing can be corrected afterwards.
check=$(mktemp -d)
gh release download "rattle-$version" --dir "$check"
(cd "$check" && sha256sum -c SHA256SUMS && ls)

gh release edit "rattle-$version" --draft=false
```

A published release is immutable and its tag protected: a mistake found later needs a new release under another name.
The draft steps have not been run yet; the first release was published directly, before those settings.

Without `--target`, GitHub tags whatever `main` is at that moment, not the commit `PROVENANCE.md` names. Record the
binary's sha256 in the README (§ Without Nix) with each release.

One release per upstream pin: the bootstrap is deterministic, so a rattle-nix change that leaves the pin alone yields
the same binary and needs no new release.

## Using the cache

The README's Installation section says the same. With `cachix` installed: `cachix use rattle-nix`. Otherwise, in
`nix.conf` (as root, or as a trusted user):

```text
extra-substituters = https://rattle-nix.cachix.org
extra-trusted-public-keys = rattle-nix.cachix.org-1:sOEoRj4v0NaSBUCUK3UCXZRjPz0RRXQukqbLKu60RQA=
```

On NixOS, the same values in `nix.settings.extra-substituters` and `nix.settings.extra-trusted-public-keys`.

The flake sets no `nixConfig`: Nix applies a flake's settings only after each user agrees to trust them, and remembers
that answer, and a substituter added that way takes effect only for users the daemon trusts. An explicit line in
`nix.conf` is a decision made once, in the open.

## Checking what the cache serves

- `nix path-info --store https://rattle-nix.cachix.org "$(nix eval --raw .#rattle.outPath)"` names the path if the cache
  has it.
- `nix build .#rattle --rebuild` on a machine that downloaded the compiler builds it again (about 3 hours, for
  `rattle-bootstrap`) and fails if the result differs from the downloaded copy. Where the bootstrap was built already,
  rebuild that instead: `nix build .#rattle-bootstrap --rebuild`.
- For the release: `sha256sum -c SHA256SUMS`, then compare with `sha256sum result/bin/rattle` from your own build.
