{
  description = "Unofficial Nix packaging for Anthropic's Rattle compiler and the AnTT proof assistant";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # What the compiler is built with, at an explicit revision: any change to it
    # costs a three-hour bootstrap, so `nix flake update` must not move it.
    # When to move it: docs/updating.md.
    nixpkgs-bootstrap.url = "github:NixOS/nixpkgs/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs-bootstrap";
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Upstream at an explicit revision: an update is an edit here plus
    # `nix flake lock`, reviewed as a migration (docs/updating.md).
    rattle-src = {
      url = "github:anthropics/rattle/3237c1496bb7566637d2bacf51c67d8c984d4e56";
      flake = false;
    };
  };

  outputs = {
    self,
    nixpkgs,
    nixpkgs-bootstrap,
    rust-overlay,
    treefmt-nix,
    rattle-src,
    ...
  }: let
    # Upstream supports x86-64 Linux with AVX2 only.
    system = "x86_64-linux";
    pkgs = import nixpkgs {
      inherit system;
      config = {};
      overlays = [];
    };
    # The compiler, AnTT, their toolchain and notices come from this set alone:
    # nothing taken from `pkgs` may reach them.
    bootstrapPkgs = import nixpkgs-bootstrap {
      inherit system;
      config = {};
      overlays = [rust-overlay.overlays.default];
    };
    inherit (pkgs) lib;

    # Upstream has no releases; the version is the locked commit's date.
    version = "0-unstable-${lib.substring 0 4 rattle-src.lastModifiedDate}-${lib.substring 4 2 rattle-src.lastModifiedDate}-${lib.substring 6 2 rattle-src.lastModifiedDate}";

    toolchain = bootstrapPkgs.callPackage ./packages/toolchain.nix {inherit rattle-src;};
    antt = bootstrapPkgs.callPackage ./packages/antt.nix {inherit toolchain rattle-notices rattle-src version;};
    # Third-party licence texts, shipped inside `rattle` and `antt`.
    rattle-notices = bootstrapPkgs.callPackage ./packages/rattle-notices.nix {inherit toolchain antt rattle-src version;};
    rattle-bootstrap = bootstrapPkgs.callPackage ./packages/rattle-bootstrap.nix {inherit toolchain antt rattle-src version;};
    rattle = bootstrapPkgs.callPackage ./packages/rattle.nix {inherit rattle-bootstrap rattle-notices;};

    # Milestone D: Bazel, offline. docs/bazel-offline-deps.md is the design.
    bazel = pkgs.callPackage ./packages/bazel.nix {};
    bazelRepositoryCache = pkgs.callPackage ./packages/bazel-deps.nix {};
    upstreamRustToolchain = import ./packages/upstream-rust-toolchain.nix {inherit lib rattle-src;};
    bazelRustToolchain = pkgs.callPackage ./packages/bazel-rust-toolchain.nix {
      inherit bazel bazelRepositoryCache rattle-src upstreamRustToolchain;
    };
    bazelWorkspace = pkgs.callPackage ./packages/bazel-workspace.nix {
      inherit bazelRepositoryCache bazelRustToolchain rattle-src;
    };
    antt-bazel = pkgs.callPackage ./packages/antt-bazel.nix {inherit bazel bazelWorkspace version;};
    bazelTools = pkgs.callPackage ./packages/bazel-tools.nix {inherit bazel;};
    rattle-sdk = pkgs.callPackage ./packages/rattle-sdk.nix {
      inherit bazel rattle rattle-src bazelRepositoryCache bazelRustToolchain upstreamRustToolchain;
    };
    # The compiler as a download for users without Nix (docs/binary-cache.md).
    release-assets = pkgs.callPackage ./packages/release-assets.nix {
      inherit rattle rattle-notices rattle-src;
      flakeRev = self.rev or self.dirtyRev or "unknown";
    };
    treefmt = treefmt-nix.lib.evalModule pkgs ./treefmt.nix;

    # Shell tiers: what CI needs, then what an editor session adds.
    ciPackages = with pkgs; [
      just
      git
      markdownlint-cli2
      statix
      actionlint
      # Publishing to the binary cache (just cache-push).
      cachix
      jq
    ];
    bootstrapPackages = [
      toolchain
      # bootstrap.sh needs Bash >= 4.4 and GNU userland; the C compiler comes
      # with mkShell's stdenv (mimalloc and AnTT's overflow checks need one).
      pkgs.bashInteractive
      pkgs.coreutils
      pkgs.findutils
      pkgs.diffutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.gawk
    ];
    devPackages = [pkgs.nixd];
  in {
    formatter.${system} = treefmt.config.build.wrapper;

    packages.${system} = {
      inherit toolchain antt antt-bazel rattle rattle-sdk bazel bazelTools bazelRepositoryCache bazelRustToolchain rattle-bootstrap rattle-notices release-assets;
      # Compiler users need no Bazel: the default is the bootstrapped compiler.
      default = rattle;
    };

    checks.${system} = {
      toolchain = pkgs.callPackage ./checks/toolchain.nix {inherit toolchain rattle-src;};
      antt = pkgs.callPackage ./checks/antt.nix {inherit antt;};
      bazel-rust-toolchain = pkgs.callPackage ./checks/bazel-rust-toolchain.nix {inherit bazelRustToolchain;};
      bazel-offline = pkgs.callPackage ./checks/bazel-offline.nix {
        inherit bazel bazelWorkspace bazelRustToolchain rattle-src upstreamRustToolchain;
      };
      bazel-antt = pkgs.callPackage ./checks/antt.nix {
        name = "antt-bazel-bag-check";
        antt = antt-bazel;
        anttCore = antt;
      };
      rattle-smoke = pkgs.callPackage ./checks/rattle-smoke.nix {inherit bazel bazelTools bazelWorkspace rattle rattle-src;};
      sdk-downstream = pkgs.callPackage ./checks/sdk-downstream.nix {inherit rattle-sdk bazelRustToolchain;};
    };

    devShells.${system} = {
      ci = pkgs.mkShell {packages = ciPackages;};
      # Working on the bootstrap itself, before any Rattle exists.
      bootstrap = pkgs.mkShell {packages = ciPackages ++ bootstrapPackages;};
      # Writing Rattle: the SDK's rattle, bazel and rattle-sdk-init, with
      # RATTLE_SDK naming its root (mkShell's stdenv is the C compiler that
      # rules_cc configures). Entering it needs the compiler, a 3-hour build
      # without a binary cache; .#ci and .#bootstrap do not.
      default = pkgs.mkShell {
        packages = ciPackages ++ devPackages ++ [rattle-sdk];
        env.RATTLE_SDK = "${rattle-sdk}/share/rattle-sdk";
      };
    };
  };
}
