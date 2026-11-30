# shellcheck shell=bash

dodoBindgenBuildHook() {
  echo "Executing dodoBindgenBuildHook"

  runHook preBuild

  local flagsArray=()
  concatTo flagsArray dodoBindgenFlags dodoBindgenFlagsArray

  pushd "${dodoBindgenRoot:-.}"
  echoCmd 'dodo-bindgen flags' "${flagsArray[@]}"
  dodo-bindgen "${flagsArray[@]}"
  popd

  runHook postBuild

  echo "Finished dodoBindgenBuildHook"
}

dodoBindgenInstallHook() {
  echo "Executing dodoBindgenInstallHook"

  runHook preInstall

  mkdir -p "$out"
  cp -r "${dodoBindgenRoot:-.}/lib" "$out/lib"

  runHook postInstall

  echo "Finished dodoBindgenInstallHook"
}

if [ -z "${dontDodoBindgenBuild-}" ] && [ -z "${buildPhase-}" ]; then
  buildPhase=dodoBindgenBuildHook
fi

if [ -z "${dontDodoBindgenInstall-}" ] && [ -z "${installPhase-}" ]; then
  installPhase=dodoBindgenInstallHook
fi
