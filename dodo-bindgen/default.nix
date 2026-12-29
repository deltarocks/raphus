{
  makeSetupHook,
  dodo-bindgen,
}:
makeSetupHook {
  name = "dodo-bindgen-hook";
  propagatedBuildInputs = [ dodo-bindgen ];
} ./dodo-bindgen-hook.sh
