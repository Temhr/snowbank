{self, inputs, ...}: {
  flake.nixosModules.servc--prometheus = self.lib.snow.keyed "observability:prometheus" ({
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.snow.services.prometheus;
    obsLib = self.lib.snow.svc;

    options = import ./_internals/options.nix {inherit lib pkgs;};
    prometheusConfig = import ./_internals/config.nix {inherit config lib pkgs obsLib;};
  in {
    imports = [
      self.nixosModules.servc--host-exporters
    ];

    options.snow.services.prometheus = options;

    config = lib.mkIf cfg.enable (lib.mkMerge [
      prometheusConfig
      # Automatic recovery when Prometheus crashes on a corrupt WAL.
      (obsLib.mkWalSelfHeal {
        inherit pkgs;
        unit = "prometheus";
        walDir = "${cfg.dataDir}/data/wal";
        user = "prometheus";
        group = "prometheus";
      })
    ]);
  });

  # Exposed for flake/ci/observability-checks.nix, which consumes them by name.
  flake.lib.snow.prometheusRendered = import ./_internals/rendered.nix;
  flake.lib.snow.prometheusMaintenanceAlerts = import ./_internals/maintenance-alerts.nix;
}
