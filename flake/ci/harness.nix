# One check per entry in `groups`: builds a minimal NixOS system that imports exactly those modules
# (service disabled). If it builds, the module works with nothing from the consumer repo present.
{self, inputs, lib, ...}: {
  perSystem = {system, ...}: let
    groups = {
      node-red = ["servc--node-red"];
    };
    mk = names:
      (inputs.nixpkgs.lib.nixosSystem {
        modules =
          (map (n: self.nixosModules.${n}) names)
          ++ [
            {
              nixpkgs.hostPlatform = system;
              nixpkgs.config.allowUnfree = true;
              boot.loader.grub.enable = false;
              fileSystems."/" = {device = "none"; fsType = "tmpfs";};
              system.stateVersion = "26.05";
            }
          ];
      }).config.system.build.toplevel;
  in {
    checks = lib.mapAttrs' (k: v: lib.nameValuePair "harness-${k}" (mk v)) groups;
  };
}
