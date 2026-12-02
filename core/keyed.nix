# keyed: gives a module a stable identity so importing it twice is harmless.
{...}: {
  flake.lib.snow.keyed = key: module: {
    inherit key;
    imports = [module];
  };
}
