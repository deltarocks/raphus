{
  makeSetupHook,
  dodo-bindgen,
  deno,
}:
makeSetupHook {
  name = "dodo-bindgen-hook";
  propagatedBuildInputs = [
    dodo-bindgen
    deno
  ];
} ./dodo-bindgen-hook.sh
