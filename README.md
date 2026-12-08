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

### Native bindings

`dodoBindgenHook` replaces `buildPhase` and `installPhase` of a cargo build: it
runs `dodo-bindgen` in `dodoBindgenRoot` (the crate directory, default `.`) and
copies the crate's `lib/` to `$out/lib`: `<lib>.<target>.so` (or
`.dylib`/`.dll`), `lib<lib>.ts` and `rust_type.ts`. It brings `dodo-bindgen` and
`deno` (for `deno fmt`); cargo, rustc and vendored dependencies come from the
derivation. `dodoBindgenFlags` are passed to `dodo-bindgen`; with `--output` the
files land elsewhere, so set your own `installPhase`.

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
metadata format: keep the crate's version in `Cargo.lock` at the CLI's.

## Releases

Everything in this repository shares one version, sealed with
[bureaucrate](https://github.com/CertainLach/bureaucrate) in global mode.
