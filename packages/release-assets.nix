# The compiler as a plain download, for users without Nix: the
# bootstrapped binary, upstream's LICENSE and NOTICE (Apache-2.0 asks for both
# with every copy), the licences of everything linked into it
# (packages/rattle-notices.nix), their sha256s, and where they came from. These files are
# what a GitHub release carries (docs/binary-cache.md).
#
# allowedReferences = [] fails the build if any file names a store path, so
# the binary is proved self-contained (static-pie) rather than assumed. For the
# same reason PROVENANCE.md names revisions, never the store path.
{
  lib,
  runCommand,
  rattle,
  rattle-notices,
  rattle-src,
  flakeRev,
}: let
  name = "rattle-${rattle.version}-x86_64-linux";
in
  runCommand "rattle-release-assets-${rattle.version}" {
    allowedReferences = [];
  } ''
    mkdir "$out"
    cd "$out"
    cp ${lib.getExe rattle} ${name}
    cp ${rattle-src}/LICENSE LICENSE
    cp ${rattle-src}/NOTICE NOTICE
    cp ${rattle-notices}/notices.tar.gz ${name}-notices.tar.gz
    sha256sum ${name} LICENSE NOTICE ${name}-notices.tar.gz > SHA256SUMS
    cat > PROVENANCE.md <<EOF
    # ${name}

    The Rattle compiler, bootstrapped from source by rattle-nix. Unofficial: not
    built or endorsed by Anthropic.

    - Upstream: <https://github.com/anthropics/rattle> at ${rattle-src.rev}
    - Built by: <https://github.com/tomasz-feliksik/rattle-nix> at ${flakeRev}
    - Platform: x86-64 Linux with AVX2; a static-pie executable with no runtime dependencies
    - Licence: Apache-2.0, upstream's (LICENSE, NOTICE). What is linked into the binary
      has its own licences, in ${name}-notices.tar.gz;
      keep them with every copy

    The compiler expects upstream's tree around it: put it at rattle/build/rattle
    in a checkout of that upstream revision, beside antt/ and x86-model/. That
    use, without Nix, has not been tested by rattle-nix.

    Rebuild it yourself and compare (about 3 hours, Nix with flakes):

    \`\`\`bash
    nix build github:tomasz-feliksik/rattle-nix/${flakeRev}#rattle
    sha256sum result/bin/rattle
    \`\`\`

    sha256 of the files here:

    \`\`\`text
    $(cat SHA256SUMS)
    \`\`\`
    EOF
  ''
