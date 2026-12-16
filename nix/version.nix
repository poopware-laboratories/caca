# The version, read from build.zig.zon: the one place it is written, so a
# release changes one file and the flake, the overlay and the package all
# say the same.
{ src }:
let
  # One line, so a plain match can reach across the manifest's lines.
  text = builtins.replaceStrings [ "\n" ] [ " " ] (builtins.readFile (src + "/build.zig.zon"));
  found = builtins.match ".*\\.version = \"([^\"]+)\".*" text;
in
if found == null then
  throw "nix/version.nix: ${toString src}/build.zig.zon names no version"
else
  builtins.head found
