# raphus

Nix build helpers for Deno projects that manage dependencies with pnpm and run
on [dodo](https://github.com/deltarocks/dodo).

- `buildDenoPackage`: installs `node_modules` from `pnpm-lock.yaml` via
  [importPnpmLock](https://github.com/Scrumplex/importPnpmLock.nix) (no
  dependency hash), then runs `deno task` or `deno compile`
- `deno`, `denort`: dodo packages
- `pnpm`: nixpkgs `pnpm_12`
- `wasmbuildHook`: seeds `wasm-opt` for `@deno/wasmbuild` and `@dodoland/wasmbuild`
- `dodo-bindgen`: the
  [dodo-bindgen](https://github.com/are-we-dodo-yet/dodo-bindgen) CLI
- `dodoBindgenHook`: builds a `dodo_bindgen` crate and installs its native
  library and generated TypeScript module
- `raphus`: the `@deltarocks/raphus` CLI

`deno.lock` dependencies are not supported.

## CLI

`@deltarocks/raphus` transpiles a package written for Deno to JS + `.d.ts` in
`dist/` before `pnpm publish`:

```json
{
	"scripts": {
		"prepack": "raphus"
	},
	"publishConfig": {
		"directory": "dist",
		"linkDirectory": false
	},
	"devDependencies": {
		"@deltarocks/raphus": "^0.1.0"
	}
}
```

Files reachable from `exports`, `bin` and `files` are copied or transpiled;
`catalog:` and `workspace:` dependency specs are resolved. It needs `deno` on
`PATH`. Its `@std/*` dependencies come from JSR as `npm:@jsr/*` aliases: pnpm
resolves them out of the box, other clients need
`@jsr:registry=https://npm.jsr.io/` in `.npmrc`.

## Usage

```nix
{
  inputs.raphus = {
    url = "git+file:///home/lach/Projects/contrib/raphus";
    inputs.nixpkgs.follows = "nixpkgs";
  };
}
```

```nix
inputs'.raphus.legacyPackages.buildDenoPackage (finalAttrs: {
  pname = "my-package";
  version = "0.1.0";
  src = ./.;
  binaryEntrypointPath = "main.ts";
})
```

Without `binaryEntrypointPath`, `deno task build` runs and `installPhase` has to
copy artifacts to `$out`:

```nix
inputs'.raphus.legacyPackages.buildDenoPackage {
  pname = "my-site";
  version = "0.1.0";
  src = ./.;
  installPhase = ''
    cp -r dist $out
  '';
}
```

`NODE_ENV` defaults to `production` for the build and is embedded into compiled
binaries as a default (`NODE_ENV = null` disables it). `DENORT_BIN` points at
`denort` (`denortPackage = null` drops it), so custom `buildPhase`s can run
`deno compile` directly. The lock file defaults to `src + "/pnpm-lock.yaml"`;
set `pnpmLockFile` when `src` is a derivation or the lock lives elsewhere.

### Libraries and programs from nix

A marker comment directly before a plain string literal asks nix for the file
the string names:

```ts
const LIBRARY = /* nix-library: watch */ "watch";
const MKFS = /* nix-binary: erofs-utils */ "mkfs.erofs";
```

The marker names an attribute of `nixPackages`, the string a file in that
package: `lib/lib<string>.so` (`.dylib` on macOS) for `nix-library`,
`bin/<string>` for `nix-binary`. Neither has a `lib` prefix or an extension of
its own. [dodo-bindgen](https://github.com/are-we-dodo-yet/dodo-bindgen) writes
the `nix-library` marker with the library name as the attribute.

```nix
inputs'.raphus.legacyPackages.buildDenoPackage {
  pname = "my-app";
  version = "0.1.0";
  src = ./.;
  binaryEntrypointPath = "main.ts";
  nixPackages = {
    watch = inputs'.interpreter.packages.libwatch;
    inherit (pkgs) erofs-utils;
    sbx-win-vm = null;
  };
}
```

After `configurePhase`, which installs `node_modules`, and before `buildPhase`,
marked strings in JS and TS files of the source tree and of `node_modules`
become absolute store paths; the comments stay. A `null` package keeps the plain
name, for programs that do not exist on a system. The build fails on an
attribute that is not in `nixPackages`, a file that is not in its package, and a
marker that is not directly before a plain string literal. Files generated
during `buildPhase` are not processed. Links are followed, so packages in pnpm's
virtual store are covered both in `node_modules/.pnpm` and with
`enableGlobalVirtualStore`, where they are in the build's own store under
`$HOME`. A marker that would have to be replaced outside of the build directory
fails the build. Markers are always processed: `nixPackages` defaults to `{ }`,
so a build with a marker and no `nixPackages` fails.

Every path used is listed in `$out/nix-support/raphus-references`, so `$out` has
to be a directory when there are any; without them the file is not written. Nix
finds runtime references by scanning the output, and would miss a path inside a
compressed bundle or a V8 snapshot. A derivation that copies only some files out
of such a package has to copy this file too, or the libraries and programs can be
missing from its closure:

```nix
installPhase = ''
  mkdir -p $out/nix-support
  cp -r ${my-app}/app $out/app
  cp ${my-app}/nix-support/raphus-references $out/nix-support/
'';
```

### Native bindings

`dodoBindgenHook` replaces `buildPhase` and `installPhase` of a cargo build: it
runs `dodo-bindgen` in `dodoBindgenRoot` (the crate directory, default `.`) and
copies the crate's `lib/` to `$out/lib`: `lib<lib>.so` (`.dylib` on macOS),
`lib<lib>.ts` and `rust_type.ts`. It brings `dodo-bindgen`; cargo, rustc and
vendored dependencies come from the derivation. `dodoBindgenFlags` are passed to
`dodo-bindgen`; with `--output` the files land elsewhere, so set your own
`installPhase`.

The result can be used in `nixPackages` as it is: the generated module has a
`nix-library` marker with `<lib>`. With `dodoBindgenFlags = [ "--js-only" ]` only
the TypeScript is written, for a module published without its library; the crate
is still built.

```nix
pkgs.stdenv.mkDerivation {
  pname = "my-binding";
  version = "0.1.0";
  src = ./.;
  cargoDeps = pkgs.rustPlatform.importCargoLock { lockFile = ./Cargo.lock; };
  dodoBindgenRoot = "crates/my-binding";
  nativeBuildInputs = [
    pkgs.rustPlatform.cargoSetupHook
    pkgs.cargo
    pkgs.rustc
    inputs'.raphus.packages.dodoBindgenHook
  ];
}
```

The `dodo_bindgen` crate the library links and the CLI have to agree on the
metadata format: keep the crate's version in `Cargo.lock` at the CLI's, now
2.0.2. Its format and file names differ from 2.0.1, although `"2.0"` in
`Cargo.toml` allows both.

## Releases

Everything in this repository shares one version, sealed with
[bureaucrate](https://github.com/CertainLach/bureaucrate) in global mode.
