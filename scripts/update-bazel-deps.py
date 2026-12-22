#!/usr/bin/env python3
"""Regenerate packages/bazel-deps.json: every file Bazel downloads for upstream Rattle, with its SHA-256.

Usage: update-bazel-deps.py RATTLE_SRC OUTPUT_JSON

RATTLE_SRC is the locked upstream checkout (`nix eval --raw .#rattle.src`). Needs network: it reads each module's
source.json and the rules_rust archive. Every hash it writes comes from upstream, never from a download it trusts:

- registry files (MODULE.bazel, source.json): `registryFileHashes` in rattle/MODULE.bazel.lock;
- module archives and registry patches: the SRI `integrity` in each source.json, whose own hash is in the lockfile;
- antt's third-party crates (bazel/antt_src.bzl `_THIRD_PARTY`): `checksum` in antt/Cargo.lock;
- tinyjson, which rules_rust fetches for every Rust action: `TINYJSON_KWARGS` in rules_rust's own source, read from the
  rules_rust archive after that archive is checked against its integrity.

Rust toolchain archives are deliberately absent: the flake replaces rules_rust's downloaded (glibc, unpatched) rustc with
the same archives, fetched and patched by packages/bazel-rust-toolchain.nix. What a real Bazel run fetches beyond this list is found by the recording run (docs/build-log.md), not
guessed here.
"""

import base64
import hashlib
import io
import json
import re
import sys
import tarfile
import urllib.request
from pathlib import Path

USER_AGENT = "rattle-nix-update-bazel-deps"


def fetch(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


def fetch_checked(url: str, sha256: str) -> bytes:
    data = fetch(url)
    actual = hashlib.sha256(data).hexdigest()
    if actual != sha256:
        raise SystemExit(f"error: {url} has sha256 {actual}, upstream records {sha256}")
    return data


def sri_to_hex(integrity: str) -> str:
    algorithm, _, digest = integrity.partition("-")
    if algorithm != "sha256":
        raise SystemExit(f"error: unsupported integrity {integrity!r}; only sha256 is handled")
    return base64.b64decode(digest).hex()


def third_party_crates(antt_src_bzl: str) -> list[str]:
    # A dict literal: `_THIRD_PARTY = {\n    "name": _crate(...),\n ... }`; its keys are the crate names.
    match = re.search(r"^_THIRD_PARTY = \{\n(.*?)^\}", antt_src_bzl, re.S | re.M)
    if not match:
        raise SystemExit("error: _THIRD_PARTY not found in bazel/antt_src.bzl")
    names = re.findall(r'^\s*"([^"]+)":', match.group(1), re.M)
    if not names:
        raise SystemExit("error: _THIRD_PARTY in bazel/antt_src.bzl is empty")
    return names


def cargo_lock_packages(text: str) -> dict[str, list[dict[str, str]]]:
    packages: dict[str, list[dict[str, str]]] = {}
    for block in text.split("[[package]]")[1:]:
        fields = dict(re.findall(r'^(\w+) = "([^"]*)"', block, re.M))
        packages.setdefault(fields["name"], []).append(fields)
    return packages


def main(rattle_src: Path, output: Path) -> None:
    lock = json.loads((rattle_src / "rattle/MODULE.bazel.lock").read_text())
    files: dict[str, dict[str, str]] = {}

    def add(url: str, sha256: str, kind: str) -> None:
        if not re.fullmatch(r"[0-9a-f]{64}", sha256):
            raise SystemExit(f"error: {url}: {sha256!r} is not a sha256")
        previous = files.get(url)
        if previous and previous["sha256"] != sha256:
            raise SystemExit(f"error: {url} has two hashes: {previous['sha256']} and {sha256}")
        files[url] = {"url": url, "sha256": sha256, "kind": kind}

    rules_rust_archive = None
    for url, sha256 in sorted(lock["registryFileHashes"].items()):
        if sha256 == "not found":
            continue
        add(url, sha256, "registry")
        if not url.endswith("/source.json"):
            continue
        source = json.loads(fetch_checked(url, sha256))
        if "url" not in source or set(source) & {"urls", "mirror_urls"}:
            raise SystemExit(f"error: {url} lists several archive URLs; canonical IDs would need review")
        archive_sha = sri_to_hex(source["integrity"])
        add(source["url"], archive_sha, "archive")
        base = url.removesuffix("source.json")
        for name, integrity in sorted(source.get("patches", {}).items()):
            add(f"{base}patches/{name}", sri_to_hex(integrity), "patch")
        if "/modules/rules_rust/" in url:
            rules_rust_archive = (source["url"], archive_sha)

    packages = cargo_lock_packages((rattle_src / "antt/Cargo.lock").read_text())
    for name in third_party_crates((rattle_src / "rattle/bazel/antt_src.bzl").read_text()):
        entries = [p for p in packages.get(name, []) if "checksum" in p]
        if len(entries) != 1:
            raise SystemExit(f"error: antt/Cargo.lock has {len(entries)} registry entries for {name}, expected 1")
        version = entries[0]["version"]
        add(f"https://static.crates.io/crates/{name}/{name}-{version}.crate", entries[0]["checksum"], "crate")

    if rules_rust_archive is None:
        raise SystemExit("error: rules_rust is not in the lockfile")
    archive = fetch_checked(*rules_rust_archive)
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        member = next(m for m in tar.getmembers() if m.name.endswith("rust/private/repository_utils.bzl"))
        extracted = tar.extractfile(member)
        if extracted is None:
            raise SystemExit(f"error: {member.name} in the rules_rust archive is not a regular file")
        utils = extracted.read().decode()
    tinyjson = re.search(r"TINYJSON_KWARGS = dict\((.*?)\n\)", utils, re.S)
    if not tinyjson:
        raise SystemExit("error: TINYJSON_KWARGS not found in rules_rust")
    fields = dict(re.findall(r'(\w+) = "([^"]*)"', tinyjson.group(1)))
    add(fields["url"], fields["sha256"], "rules_rust")

    output.write_text(json.dumps(sorted(files.values(), key=lambda f: f["url"]), indent=2) + "\n")
    counts: dict[str, int] = {}
    for entry in files.values():
        counts[entry["kind"]] = counts.get(entry["kind"], 0) + 1
    print(f"{output}: {len(files)} files {dict(sorted(counts.items()))}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(Path(sys.argv[1]), Path(sys.argv[2]))
