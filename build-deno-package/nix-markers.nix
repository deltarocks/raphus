{
  lib,
  buildDenoPackage,
}:
buildDenoPackage {
  pname = "raphus-nix-markers";
  inherit (lib.importJSON ../package.json) version;

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../package.json
      ../pnpm-workspace.yaml
      ../pnpm-lock.yaml
      ../deno.json
      ./nix-markers.ts
    ];
  };

  binaryEntrypointPath = "build-deno-package/nix-markers.ts";
  denoCompileFlags = [
    "--no-check"
    "--allow-read"
    "--allow-write"
    "--allow-env"
  ];

  meta.mainProgram = "raphus-nix-markers";
}
