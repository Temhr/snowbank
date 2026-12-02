{
  config,
  lib,
}: let
  cfg = config.snow.services.prometheus;

  # Helper for blackbox exporter jobs
  mkBlackboxJob = jobName: module: targets: {
    job_name = jobName;
    scrape_interval = cfg.slowScrapeInterval;
    metrics_path = "/probe";
    params.module = [module];
    static_configs = [{inherit targets;}];
    relabel_configs = [
      {
        source_labels = ["__address__"];
        target_label = "__param_target";
      }
      {
        source_labels = ["__param_target"];
        target_label = "instance";
      }
      {
        replacement = "localhost:${toString cfg.blackboxPort}";
        target_label = "__address__";
      }
    ];
  };

  # Base scrape configs
  baseConfigs =
    [
      {
        job_name = "prometheus";
        static_configs = [
          {
            targets = ["localhost:${toString cfg.port}"];
          }
        ];
      }
    ]
    ++ lib.optional cfg.enableNodeExporter {
      job_name = "node";
      static_configs = [
        {
          targets = ["localhost:${toString config.snow.services.host-exporters.nodeExporter.port}"];
          labels = {
            instance = "localhost";
            alias = config.networking.hostName;
          };
        }
      ];
    };

  # Maintenance scrape configs
  maintenanceConfigs = lib.optionals cfg.maintenance.enable (
    lib.optional cfg.maintenance.exporters.systemd {
      job_name = "systemd";
      static_configs = [{targets = ["localhost:${toString cfg.systemdExporterPort}"];}];
    }
    ++ lib.optional cfg.maintenance.exporters.smartctl.enable {
      job_name = "smartctl";
      scrape_interval = cfg.slowScrapeInterval;
      static_configs = [{targets = ["localhost:${toString cfg.smartctlPort}"];}];
    }
    ++ lib.optional (cfg.maintenance.exporters.blackbox.enable && cfg.maintenance.exporters.blackbox.httpTargets != [])
    (mkBlackboxJob "blackbox-http" "http_2xx" cfg.maintenance.exporters.blackbox.httpTargets)
    ++ lib.optional (cfg.maintenance.exporters.blackbox.enable && cfg.maintenance.exporters.blackbox.icmpTargets != [])
    (mkBlackboxJob "blackbox-icmp" "icmp" cfg.maintenance.exporters.blackbox.icmpTargets)
    ++ lib.optional (cfg.maintenance.exporters.blackbox.enable && cfg.maintenance.exporters.blackbox.sslTargets != [])
    (mkBlackboxJob "blackbox-ssl" "http_2xx" cfg.maintenance.exporters.blackbox.sslTargets)
    ++ lib.optional (cfg.maintenance.exporters.blackbox.enable && cfg.maintenance.exporters.blackbox.dnsTargets != [])
    (mkBlackboxJob "blackbox-dns" "dns_a" cfg.maintenance.exporters.blackbox.dnsTargets)
    ++ lib.optional (cfg.maintenance.exporters.blackbox.enable && cfg.maintenance.exporters.blackbox.tcpTargets != [])
    (mkBlackboxJob "blackbox-tcp" "tcp_connect" cfg.maintenance.exporters.blackbox.tcpTargets)
    ++ lib.optional (cfg.maintenance.exporters.blackbox.enable && cfg.maintenance.exporters.blackbox.httpInsecureTargets != [])
    (mkBlackboxJob "blackbox-http-insecure" "http_2xx_insecure" cfg.maintenance.exporters.blackbox.httpInsecureTargets)
  );
in {
  # Export the configs
  base = baseConfigs;
  maintenance = maintenanceConfigs;
  all = baseConfigs ++ maintenanceConfigs ++ cfg.extraScrapeConfigs;

  # Helper function (can be used by services/prometheus.nix)
  inherit mkBlackboxJob;
}
