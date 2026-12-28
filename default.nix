{
  pkgs,
  importPnpmLock,
  iplConfigHook,
  dodo,
  dodo-bindgen,
}:
pkgs.lib.makeScope pkgs.newScope (self: {
  inherit importPnpmLock iplConfigHook dodo-bindgen;

  inherit (dodo) deno denort deno-desktop;
  pnpm = pkgs.pnpm_12;

  denoHooks = self.callPackage ./build-deno-package/hooks { };
  wasmbuildHook = self.callPackage ./build-deno-package/hooks/wasmbuild.nix { };
  buildDenoPackage = self.callPackage ./build-deno-package { };
  nixMarkers = self.callPackage ./build-deno-package/nix-markers.nix {
    buildDenoPackage = self.callPackage ./build-deno-package { nixMarkers = null; };
  };

  dodoBindgenHook = self.callPackage ./dodo-bindgen { };

  raphus = self.callPackage ./package.nix { };
})
