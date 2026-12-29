{
  description = "Build Deno projects with pnpm dependencies and the dodo runtime";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    importPnpmLock = {
      url = "github:deltarocks/importPnpmLock.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dodo.url = "github:deltarocks/dodo/deltarocks";
    dodo-bindgen = {
      url = "github:are-we-dodo-yet/dodo-bindgen";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      importPnpmLock,
      dodo,
      dodo-bindgen,
    }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      scope =
        pkgs:
        import ./. {
          inherit pkgs;
          inherit (import importPnpmLock { inherit pkgs; }) importPnpmLock iplConfigHook;
          dodo = dodo.packages.${pkgs.stdenv.hostPlatform.system};
          dodo-bindgen = dodo-bindgen.packages.${pkgs.stdenv.hostPlatform.system}.dodo-bindgen-cli;
        };
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      overlays.default = final: _: { raphus = scope final; };

      legacyPackages = forAllSystems scope;

      packages = forAllSystems (
        pkgs:
        let
          scope = self.legacyPackages.${pkgs.stdenv.hostPlatform.system};
        in
        lib.filterAttrs (_: lib.meta.availableOn pkgs.stdenv.hostPlatform) {
          inherit (scope)
            deno
            denort
            deno-desktop
            pnpm
            raphus
            wasmbuildHook
            dodo-bindgen
            dodoBindgenHook
            ;
          default = scope.raphus;
        }
      );

      checks = forAllSystems (
        pkgs:
        let
          packages = self.packages.${pkgs.stdenv.hostPlatform.system};
        in
        packages
        // lib.optionalAttrs (packages ? raphus) {
          raphus-self = pkgs.runCommand "raphus-self" { nativeBuildInputs = [ packages.raphus ]; } ''
            export HOME=$TMPDIR
            mkdir package
            cp ${./package.json} package/package.json
            cp ${./mod.ts} package/mod.ts
            cd package
            raphus
            test -f dist/mod.js
            test -f dist/mod.d.ts
            test -f dist/package.json
            touch $out
          '';
        }
        // lib.optionalAttrs (packages ? dodoBindgenHook) (
          let
            example =
              args:
              pkgs.stdenv.mkDerivation (
                {
                  pname = "dodo-bindgen-example";
                  version = "0";
                  src = dodo-bindgen;
                  cargoDeps = pkgs.rustPlatform.importCargoLock { lockFile = "${dodo-bindgen}/Cargo.lock"; };
                  dodoBindgenRoot = "example";
                  nativeBuildInputs = [
                    pkgs.rustPlatform.cargoSetupHook
                    pkgs.cargo
                    pkgs.rustc
                    packages.dodoBindgenHook
                  ];
                }
                // args
              );
            library = "libdodo_bindgen_example${pkgs.stdenv.hostPlatform.extensions.sharedLibrary}";
          in
          {
            dodo-bindgen-example = example {
              postInstall = ''
                grep -F "/* nix-library: dodo_bindgen_example */ 'dodo_bindgen_example'" $out/lib/libdodo_bindgen_example.ts
                test -f $out/lib/rust_type.ts
                test -f $out/lib/${library}
              '';
            };
            dodo-bindgen-example-js-only = example {
              dodoBindgenFlags = [ "--js-only" ];
              postInstall = ''
                test -f $out/lib/libdodo_bindgen_example.ts
                test -f $out/lib/rust_type.ts
                test ! -e $out/lib/${library}
              '';
            };
          }
        )
        // lib.optionalAttrs (packages ? raphus) (
          lib.filterAttrs (_: lib.isDerivation) (
            self.legacyPackages.${pkgs.stdenv.hostPlatform.system}.callPackage ./build-deno-package/test { }
          )
        )
      );

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = lib.filter (lib.meta.availableOn pkgs.stdenv.hostPlatform) (
            with self.legacyPackages.${pkgs.stdenv.hostPlatform.system};
            [
              deno
              pnpm
            ]
          );
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
