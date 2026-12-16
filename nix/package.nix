# caca as shipped: ReleaseSafe with full link-time optimization and
# mimalloc's hardening, the same build `make install` makes. The source
# comes from the flake (or an overlay); mimalloc is unpacked from the
# pinned tarball and the manifest is pointed at it as a path dependency,
# since the Nix sandbox has no network.
{
  lib,
  stdenv,
  zig,
  gnutar,
  src,
  mimallocTarball,
  # The version is in build.zig.zon, which the flake reads too.
  version ? (import ./version.nix { inherit src; }),
  # The revision --version reports, which a store path cannot ask git for.
  commit ? "",
}:

stdenv.mkDerivation {
  pname = "caca";
  inherit version src;

  nativeBuildInputs = [
    zig
    gnutar
  ];

  dontConfigure = true;
  dontBuild = true;

  postPatch = ''
    mkdir -p deps/mimalloc
    tar xzf ${mimallocTarball} -C deps/mimalloc --strip-components=1
    chmod -R u+w deps/mimalloc
    sed -i \
      -e 's|\.url = "https://github.com/microsoft/mimalloc/archive/refs/tags/v[0-9.]*\.tar\.gz",|.path = "deps/mimalloc",|' \
      -e '/\.hash = "N-V-/d' \
      build.zig.zon
  '';

  installPhase = ''
    runHook preInstall
    export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global-cache"
    zig build \
      -Doptimize=safe \
      -Dlto=full \
      -Dmimalloc-secure=on \
      -Dcommit=${commit} \
      --prefix "$out"
    install -Dm644 LICENSE "$out/share/licenses/caca/LICENSE"
    install -Dm644 README.md "$out/share/doc/caca/README.md"
    runHook postInstall
  '';

  meta = {
    description = "A modern modal code editor for the terminal";
    homepage = "https://github.com/poopware-laboratories/caca";
    license = lib.licenses.agpl3Plus;
    mainProgram = "caca";
    platforms = lib.platforms.unix;
  };
}
