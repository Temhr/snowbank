# One check per entry in `groups`: builds a minimal NixOS system that imports exactly those modules
# (service disabled). If it builds, the module works with nothing from the consumer repo present.
{self, inputs, lib, ...}: {
  perSystem = {system, ...}: let
    groups = {
      state-backup = ["servc--state-backup"];
      maintenance-log = ["servc--maintenance-log"];
      prometheus = ["servc--prometheus"];
      ntfy = ["servc--ntfy"];
      grafana = ["servc--grafana"];
      alertmanager = ["servc--alertmanager"];
      loki = ["servc--loki"];
      alloy = ["servc--alloy"];
      host-exporters = ["servc--host-exporters"];
      fleet-gitops = ["servc--fleet-gitops"];
      comfyui = ["servc--comfyui" "servc--comfyui-extensions" "servc--comfyui-models"];
      homepage = ["servc--homepage"];
      glance = ["servc--glance"];
      hermes = ["servc--hermes"];
      ollama = ["servc--ollama"];
      waydroid = ["servc--waydroid"];
      wifi-hotspot = ["servc--wifi-hotspot"];
      #matrix = ["servc--matrix"];
      home-assistant = ["servc--home-assistant"];
      syncthing = ["servc--syncthing"];
      zola = ["servc--zola"];
      wiki-js = ["servc--wiki-js"];
      bookstack = ["servc--bookstack"];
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
