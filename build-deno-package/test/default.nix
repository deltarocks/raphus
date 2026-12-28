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

  fixture =
    args:
    buildDenoPackage (
      {
        pname = "nix-markers-fixture";
        version = "0";
        src = ./fixture;
        nixPackages = {
          fixture = library;
          fixture-utils = tool;
          absent-utils = null;
        };
        installPhase = ''
          mkdir $out
          tar cJf $out/app.tar.xz main.ts dist node_modules
        '';
      }
      // args
    );

  app = fixture { };
  repackaged = runCommand "nix-markers-repackaged" { } ''
    mkdir $out
    cp ${app}/app.tar.xz $out
  '';

  fails =
    name: args: messages:
    runCommand "nix-markers-${name}" { failed = testers.testBuildFailure (fixture args); } ''
      ${lib.concatMapStrings (message: ''
        grep -F -- ${lib.escapeShellArg message} $failed/testBuildFailure.log
      '') messages}
      touch $out
    '';
in
{
  nix-markers = runCommand "nix-markers" { } ''
    tar xJf ${app}/app.tar.xz

    cat > expected-values.json <<'EOF'
    {"library":"${libraryPath}","binary":"${toolPath}","unmarked":"fixture","inString":"/* nix-library: absent */ 'absent'","plain":"plain-tool","dependency":"${libraryPath}"}
    EOF
    diff expected-values.json dist/values.json

    grep -F 'library: /* nix-library: fixture */ "${libraryPath}",' main.ts
    grep -F 'binary: /* nix-binary: fixture-utils */ "${toolPath}",' main.ts
    grep -F 'plain: /* nix-binary: absent-utils */ "plain-tool",' main.ts
    grep -F 'library = /* nix-library: fixture */ "${libraryPath}";' node_modules/is-number/index.js

    printf '%s\n' ${libraryPath} ${toolPath} | sort > expected-references
    sort ${app}/nix-support/raphus-references | diff expected-references -

    grep -Fx ${library} ${closureInfo { rootPaths = [ app ]; }}/store-paths
    grep -Fx ${tool} ${closureInfo { rootPaths = [ app ]; }}/store-paths
    ! grep -Fx ${library} ${closureInfo { rootPaths = [ repackaged ]; }}/store-paths

    test ! -e ${raphus}/nix-support

    touch $out
  '';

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

  nix-markers-missing-attribute =
    fails "missing-attribute"
      {
        nixPackages = {
          fixture = library;
          absent-utils = null;
        };
      }
      [
        "main.ts:5: /* nix-binary: fixture-utils */ names an attribute missing from nixPackages, add fixture-utils; it has: absent-utils, fixture"
      ];

  nix-markers-missing-file =
    fails "missing-file"
      {
        nixPackages = {
          fixture = tool;
          fixture-utils = library;
          absent-utils = null;
        };
      }
      [
        "main.ts:4: /* nix-library: fixture */ needs lib/libfixture${sharedLibrary}, which is not in ${tool}"
        "main.ts:5: /* nix-binary: fixture-utils */ needs bin/fixture-tool, which is not in ${library}"
        "node_modules/is-number/index.js:20: /* nix-library: fixture */ needs lib/libfixture${sharedLibrary}, which is not in ${tool}"
      ];

  nix-markers-misplaced =
    fails "misplaced"
      {
        postPatch = ''
          echo 'export const misplaced = /* nix-library: fixture */ values;' >> main.ts
          echo 'export const template = /* nix-library: fixture */ `fixture`;' >> main.ts
        '';
      }
      [
        "main.ts:13: /* nix-library: fixture */ is not directly before a plain string literal"
        "main.ts:14: /* nix-library: fixture */ is not directly before a plain string literal"
      ];
}
