{
  description = "caca — a modern modal code editor for the terminal";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      forAllSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f {
            inherit system;
            pkgs = nixpkgs.legacyPackages.${system};
          }
        );

      # The version comes from build.zig.zon, the one place it is written;
      # the revision is where this tree is, for `--version` to say.
      revision = self.shortRev or self.dirtyShortRev or "dirty";
      commit = self.shortRev or self.dirtyShortRev or "";
      version = "${import ./nix/version.nix { src = self; }}-unstable-${revision}";

      package =
        pkgs:
        pkgs.callPackage ./nix/package.nix {
          src = self;
          inherit version commit;
          mimallocTarball = pkgs.callPackage ./nix/mimalloc.nix { };
        };
    in
    {
      packages = forAllSystems (
        { system, pkgs, ... }: {
          caca = package pkgs;
          default = self.packages.${system}.caca;
        }
      );

      overlays.default = final: _prev: {
        caca = final.callPackage ./nix/package.nix {
          src = self;
          inherit version commit;
          mimallocTarball = final.callPackage ./nix/mimalloc.nix { };
        };
      };

      apps = forAllSystems (
        { system, pkgs, ... }: {
          default = {
            type = "app";
            program = "${self.packages.${system}.caca}/bin/caca";
            meta.description = "A modern modal code editor for the terminal";
          };
        }
      );

      devShells = forAllSystems (
        { pkgs, ... }:
        let
          mimallocTarball = pkgs.callPackage ./nix/mimalloc.nix { };
        in
        {
          default = pkgs.mkShell {
            packages =
              with pkgs;
              [
                zig
                tmux
                kakoune
                helix
                neovim
                vim
                gnutar
                coreutils
              ]
              ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ flow-control ];

            shellHook = ''
              # zig's HTTP client ignores the proxy a machine may need, so
              # seed its package cache with the pinned mimalloc tarball:
              # plain `zig build` then works offline, as the package does.
              caca_hash=N-V-__8AAJDMhQC0zy9BbBGF2LgjjeuFBQz_SKGqLUGqJ2TT
              caca_cache="$PWD/.zig-cache/global"
              if [ ! -e "$caca_cache/p/$caca_hash.tar.gz" ]; then
                mkdir -p "$caca_cache/p" "$caca_cache/tmp"
                caca_tmp="$(mktemp -d)"
                mkdir -p "$caca_tmp/$caca_hash"
                tar xzf ${mimallocTarball} -C "$caca_tmp/$caca_hash" --strip-components=1
                (cd "$caca_tmp" && tar czf "$caca_cache/p/$caca_hash.tar.gz" "$caca_hash")
                rm -rf "$caca_tmp"
              fi
              export ZIG_GLOBAL_CACHE_DIR="$caca_cache"
            '';
          };
        }
      );

      checks = forAllSystems (
        { system, pkgs, ... }: {
          caca = self.packages.${system}.caca;
        }
      );

      formatter = forAllSystems ({ pkgs, ... }: pkgs.nixfmt);
    };
}
