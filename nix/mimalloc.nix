# The one deliberate dependency (AGENTS.md): mimalloc's release tarball,
# pinned to the version and hash build.zig.zon names. The flake and the
# package both build from this store path, so neither needs the network.
{ fetchurl }:
fetchurl {
  url = "https://github.com/microsoft/mimalloc/archive/refs/tags/v3.7.2.tar.gz";
  hash = "sha256-F9yIUE7rav0GYI+z7p3tc+G0gqimBvvM8ZWg/TIAt+s=";
}
