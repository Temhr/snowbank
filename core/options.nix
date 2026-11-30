# Declares flake.lib so several files can add to flake.lib.snow.* without conflicting.
{lib, ...}: {
  options.flake.lib = lib.mkOption {
    type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf lib.types.raw);
    default = {};
  };
}
