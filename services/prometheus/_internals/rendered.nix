# Rendered Prometheus configuration and rule groups.
# Imported by services/prometheus.nix (to write the files on the host)
# and registered as self.lib.prometheusRendered by prometheus/default.nix
# (so flake/ci/observability-checks.nix can validate them at build time).
{
  config,
  lib,
}: let
  cfg = config.snow.services.prometheus;
  scrapeConfigs = import ./scrape-configs.nix {inherit config lib;};

in {
  rules = {
    groups = cfg.ruleGroups;
  };

  prometheusConfig = {
    global = {
      scrape_interval = cfg.scrapeInterval;
      evaluation_interval = cfg.evaluationInterval;
      external_labels = {
        monitor = "prometheus";
        host = config.networking.hostName;
      };
    };

    alerting.alertmanagers = lib.optional (cfg.alertmanagerTargets != []) {
      static_configs = [{targets = cfg.alertmanagerTargets;}];
    };

    rule_files = ["${cfg.dataDir}/rules/*.yml"];
    scrape_configs = scrapeConfigs.all;
  };
}
