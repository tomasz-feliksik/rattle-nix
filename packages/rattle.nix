# The compiler as published: the bootstrap's binary (rattle-bootstrap.nix),
# byte for byte, with the licences and notices of everything linked into it.
#
# Two derivations, because the texts must be able to change without another
# three-hour bootstrap. The binary names no store path, so nothing here refers
# to the bootstrap's output and nobody downloads it.
{
  lib,
  runCommand,
  rattle-bootstrap,
  rattle-notices,
}:
runCommand "rattle-${rattle-bootstrap.version}" {
  pname = "rattle";
  inherit (rattle-bootstrap) version;
  allowedReferences = [];
  passthru = {inherit (rattle-bootstrap) src;};
  meta = {
    description = "Rattle, a verified Rust-like systems language (full bootstrap from AnTT)";
    homepage = "https://github.com/anthropics/rattle";
    license = lib.licenses.asl20;
    mainProgram = "rattle";
    platforms = ["x86_64-linux"];
  };
} ''
  install -Dm755 -t "$out/bin" ${rattle-bootstrap}/bin/rattle
  mkdir -p "$out/share/doc/rattle"
  cp ${rattle-bootstrap}/share/doc/rattle/{LICENSE,NOTICE} "$out/share/doc/rattle/"
  cp -r ${rattle-notices}/notices "$out/share/doc/rattle/notices"
''
