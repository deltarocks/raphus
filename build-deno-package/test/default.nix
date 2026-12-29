{
  lib,
  stdenvNoCC,
  runCommand,
  closureInfo,
  testers,
  buildDenoPackage,
  raphus,
}:
let
  inherit (stdenvNoCC.hostPlatform.extensions) sharedLibrary;

  library = runCommand "fixture-library" { } ''
    mkdir -p $out/lib
    echo library > $out/lib/libfixture${sharedLibrary}
  '';
  tool = runCommand "fixture-tool" { } ''
    mkdir -p $out/bin
    echo tool > $out/bin/fixture-tool
    chmod +x $out/bin/fixture-tool
  '';
  libraryPath = "${library}/lib/libfixture${sharedLibrary}";
  toolPath = "${tool}/bin/fixture-tool";

  outside = runCommand "nix-markers-outside" { } ''
    mkdir $out
    echo "export const outside = /* nix-library: fixture */ 'fixture';" > $out/outside.js
  '';

  checks =
    suffix: globalStore:
    let
      fixture =
        args:
        buildDenoPackage (
          {
            pname = "nix-markers-fixture";
            version = "0";
            src = ./fixture;
            nixPackages = {
              fixture = library;
              dependency = library;
              transitive = library;
              fixture-utils = tool;
              absent-utils = null;
            };
            installPhase = ''
              mkdir $out
              tar cJhf $out/app.tar.xz main.ts dist node_modules
            '';
          }
          // args
          // {
            postPatch = ''
              printf '%s\n' ${lib.escapeShellArg "enableGlobalVirtualStore: ${lib.boolToString globalStore}"} >> pnpm-workspace.yaml
            ''
            + args.postPatch or "";
          }
        );

      app = fixture { };
      repackaged = runCommand "nix-markers-repackaged" { } ''
        mkdir $out
        cp ${app}/app.tar.xz $out
      '';

      fails =
        name: args: messages:
        runCommand "nix-markers-${name}${suffix}" { failed = testers.testBuildFailure (fixture args); } ''
          ${lib.concatMapStrings (message: ''
            grep -F -- ${lib.escapeShellArg message} $failed/testBuildFailure.log
          '') messages}
          touch $out
        '';
    in
    {
      "nix-markers${suffix}" = runCommand "nix-markers${suffix}" { } ''
        tar xJf ${app}/app.tar.xz

        cat > expected-values.json <<'EOF'
        {"library":"${libraryPath}","binary":"${toolPath}","unmarked":"fixture","inString":"/* nix-library: absent */ 'absent'","plain":"plain-tool","dependency":"${libraryPath}","transitive":"${libraryPath}"}
        EOF
        diff expected-values.json dist/values.json

        grep -F 'library: /* nix-library: fixture */ "${libraryPath}",' main.ts
        grep -F 'binary: /* nix-binary: fixture-utils */ "${toolPath}",' main.ts
        grep -F 'plain: /* nix-binary: absent-utils */ "plain-tool",' main.ts
        grep -F 'library = /* nix-library: dependency */ "${libraryPath}";' node_modules/to-regex-range/index.js

        printf '%s\n' ${libraryPath} ${toolPath} | sort > expected-references
        sort ${app}/nix-support/raphus-references | diff expected-references -

        grep -Fx ${library} ${closureInfo { rootPaths = [ app ]; }}/store-paths
        grep -Fx ${tool} ${closureInfo { rootPaths = [ app ]; }}/store-paths
        ! grep -Fx ${library} ${closureInfo { rootPaths = [ repackaged ]; }}/store-paths

        test ! -e ${raphus}/nix-support

        touch $out
      '';

      "nix-markers-dependency${suffix}" =
        fails "dependency"
          {
            nixPackages = {
              fixture = library;
              fixture-utils = tool;
              absent-utils = null;
            };
          }
          [
            (if globalStore then "ERROR: /" else "ERROR: node_modules/.pnpm/")
            "to-regex-range/index.js:290: /* nix-library: dependency */ names an attribute missing from nixPackages, add dependency"
            "is-number/index.js:20: /* nix-library: transitive */ names an attribute missing from nixPackages, add transitive"
          ];

      "nix-markers-outside${suffix}" = fails "outside" { postPatch = "ln -s ${outside} linked"; } [
        "${outside}/outside.js:1: /* nix-library: fixture */ is outside of the build directory and cannot be replaced"
      ];

      "nix-markers-missing-attribute${suffix}" =
        fails "missing-attribute"
          {
            nixPackages = {
              fixture = library;
              dependency = library;
              transitive = library;
              absent-utils = null;
            };
          }
          [
            "main.ts:5: /* nix-binary: fixture-utils */ names an attribute missing from nixPackages, add fixture-utils; it has: absent-utils, dependency, fixture, transitive"
          ];

      "nix-markers-missing-file${suffix}" =
        fails "missing-file"
          {
            nixPackages = {
              fixture = tool;
              dependency = tool;
              transitive = library;
              fixture-utils = library;
              absent-utils = null;
            };
          }
          [
            "main.ts:4: /* nix-library: fixture */ needs lib/libfixture${sharedLibrary}, which is not in ${tool}"
            "main.ts:5: /* nix-binary: fixture-utils */ needs bin/fixture-tool, which is not in ${library}"
            "to-regex-range/index.js:290: /* nix-library: dependency */ needs lib/libfixture${sharedLibrary}, which is not in ${tool}"
          ];

      "nix-markers-misplaced${suffix}" =
        fails "misplaced"
          {
            postPatch = ''
              echo 'export const misplaced = /* nix-library: fixture */ values;' >> main.ts
              echo 'export const template = /* nix-library: fixture */ `fixture`;' >> main.ts
            '';
          }
          [
            "main.ts:14: /* nix-library: fixture */ is not directly before a plain string literal"
            "main.ts:15: /* nix-library: fixture */ is not directly before a plain string literal"
          ];
    };
in
checks "" false
// checks "-global-store" true
// {
  nix-markers-unset =
    runCommand "nix-markers-unset"
      {
        failed = testers.testBuildFailure (buildDenoPackage {
          pname = "nix-markers-fixture";
          version = "0";
          src = ./fixture;
          installPhase = "touch $out";
        });
      }
      ''
        grep -F 'main.ts:4: /* nix-library: fixture */ names an attribute missing from nixPackages, add fixture; it has: nothing' $failed/testBuildFailure.log
        touch $out
      '';
}
