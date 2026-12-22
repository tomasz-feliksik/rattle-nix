# `nix fmt` is the one formatting entry point; `just fmt-check` is the gate
# (it formats a scratch copy with --no-cache, so a stale treefmt cache cannot
# turn it green — see the justfile).
{
  projectRootFile = "flake.nix";

  programs = {
    alejandra.enable = true;

    prettier = {
      enable = true;
      # Both spellings: treefmt's `**/` does not match files at the root.
      includes = [
        "*.md"
        "**/*.md"
        "*.json"
        "**/*.json"
        "*.yml"
        "**/*.yml"
        "*.yaml"
        "**/*.yaml"
      ];
      excludes = ["flake.lock"];
    };

    # 120 columns, as prettier and markdownlint.
    ruff-format = {
      enable = true;
      lineLength = 120;
    };

    shfmt = {
      enable = true;
      indent_size = 2;
      simplify = true;
    };
  };
}
