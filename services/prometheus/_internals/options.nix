{
  lib,
  pkgs,
}: {
  enable = lib.mkEnableOption "Prometheus monitoring system";

  port = lib.mkOption {
    type = lib.types.port;
    default = 9090;
    description = "Port for Prometheus to listen on";
  };

  # OPTIONAL: IP to bind to (default: 127.0.0.1 = localhost only)
  listenAddress = lib.mkOption {
    type = lib.types.str;
    default = "127.0.0.1";
    description = "IP address for Prometheus to bind to (use 0.0.0.0 for all interfaces)";
  };

  domain = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "prometheus.example.com";
    description = "Domain name for nginx reverse proxy (optional)";
  };

  externalUrl = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "http://192.0.2.10:9090/";
    description = "URL that links, redirects and notifications point to when no domain is set. Null keeps the previous fallback.";
  };

  enableSSL = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Enable HTTPS with Let's Encrypt (requires domain)";
  };

  dataDir = lib.mkOption {
    type = lib.types.path;
    default = "/var/lib/prometheus2";
    example = "/data/prometheus";
    description = "Directory for Prometheus time-series data";
  };

  runbookBaseUrl = lib.mkOption {
    type = lib.types.str;
    default = "https://github.com/Temhr/snowstack/blob/main/stacks/observability/docs/runbooks/";
    description = "Base URL that alert `runbook` annotations link to. The alert name and `.md` are appended.";
  };

  retention = lib.mkOption {
    type = lib.types.str;
    default = "15d";
    example = "30d";
    description = "How long to retain metrics data";
  };

  retentionSize = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "8GB";
    description = "Cap on TSDB size (--storage.tsdb.retention.size). Null means no size cap. Useful on laptops.";
  };

  scrapeInterval = lib.mkOption {
    type = lib.types.str;
    default = "15s";
    description = "Global scrape interval.";
  };

  evaluationInterval = lib.mkOption {
    type = lib.types.str;
    default = "15s";
    description = "Global rule evaluation interval.";
  };

  slowScrapeInterval = lib.mkOption {
    type = lib.types.str;
    default = "60s";
    description = "Scrape interval for slow-changing jobs (smartctl, blackbox probes).";
  };

  package = lib.mkOption {
    type = lib.types.package;
    default = pkgs.prometheus;
    defaultText = lib.literalExpression "pkgs.prometheus";
    description = "The Prometheus package to use";
  };

  openFirewall = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Open firewall ports";
  };

  blackboxPort = lib.mkOption {
    type = lib.types.port;
    default = 9115;
    description = "Port of the blackbox exporter.";
  };

  smartctlPort = lib.mkOption {
    type = lib.types.port;
    default = 9633;
    description = "Port of the smartctl exporter.";
  };

  systemdExporterPort = lib.mkOption {
    type = lib.types.port;
    default = 9558;
    description = "Port of the systemd exporter.";
  };

  enableNodeExporter = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Enable Prometheus Node Exporter for system metrics";
  };

  nodeExporterPort = lib.mkOption {
    type = lib.types.port;
    default = 9100;
    description = "Port of the node exporter that Prometheus scrapes on localhost. The stack sets it from host-exporters.";
  };

  uid = lib.mkOption {
    type = lib.types.nullOr lib.types.int;
    default = null;
    description = "Pinned uid for the prometheus user (null = allocate dynamically).";
  };

  gid = lib.mkOption {
    type = lib.types.nullOr lib.types.int;
    default = null;
    description = "Pinned gid for the prometheus group.";
  };

  ruleGroups = lib.mkOption {
    type = lib.types.listOf lib.types.attrs;
    default = [];
    description = "Alert rule groups written to the rules directory (the stack supplies them).";
  };

  extraScrapeConfigs = lib.mkOption {
    type = lib.types.listOf lib.types.attrs;
    default = [];
    example = [
      {
        job_name = "ntfy";
        static_configs = [{targets = ["127.0.0.1:2586"];}];
      }
    ];
    description = ''
      Additional raw Prometheus scrape_config entries, merged in verbatim
      after the base and maintenance scrape configs. Intended to be set by
      a stack module wiring this Prometheus instance to sibling services it
      should observe, not typically set by hand on a host.
    '';
  };

  alertmanagerTargets = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [];
    example = ["127.0.0.1:9093"];
    description = "Alertmanager host:port targets. Empty disables alert delivery.";
  };

  # OPTIONAL: Extra users added to the service's group (for example, to read its data).
  extraUsers = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [];
    example = ["alice"];
    description = "Extra users to add to the groups";
  };

  # Maintenance options (defined inline)
  maintenance = {
    enable = lib.mkEnableOption "maintenance observability exporters and alerts";
    textfileDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/node_exporter";
      description = "Directory of the node exporter textfile collector that the maintenance exporter writes to.";
    };

    expectedMounts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      example = ["/data"];
      description = "Mount points that must exist; ExpectedMountMissing fires when one is absent.";
    };

    alerts.features = {
      traefik = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Load HighHTTPErrorRate. Requires a scrape job exposing traefik_service_requests_total.";
      };
      containers = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Load ContainerRestartLoop/ContainerHighMemory. Requires cAdvisor-style container_* metrics.";
      };
      postgres = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Load PostgresReplicationLag. Requires a postgres exporter (pg_replication_lag_seconds).";
      };
      zfsMembers = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Load the ZFS member and scrub alerts (ZpoolDeviceErrors, ZpoolDataErrors, ZpoolScrubOverdue, ZpoolScrubErrors, ZpoolMemberMissing, ZpoolMemberReonlined). Requires textfile metrics that node_exporter does not produce; see docs/operations/zfs-metrics.md.";
      };
    };

    exporters = {
      systemd = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable the separate systemd exporter (port 9558). The node exporter's own systemd collector already provides the node_systemd_* series that the alerts and dashboards use.";
      };

      blackbox = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable blackbox exporter for network probing";
        };
        httpTargets = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["https://example.com"];
          description = "HTTP targets to monitor";
        };
        icmpTargets = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          description = "ICMP targets to ping. Filled by the stack with the gateway and probes.hosts.";
        };
        sslTargets = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["https://example.com"];
          description = "SSL certificate targets to monitor";
        };
        dnsTargets = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["1.1.1.1" "192.168.1.1"];
          description = "DNS servers to probe by resolving dnsQueryName. Enables DNSResolutionFailure.";
        };
        tcpTargets = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["127.0.0.1:8188"];
          description = "host:port pairs probed with a TCP connect.";
        };
        httpInsecureTargets = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          description = "HTTP targets whose TLS certificate is not verified (internal CA, self-signed).";
        };
        dnsQueryName = lib.mkOption {
          type = lib.types.str;
          default = "example.com";
          description = "Name resolved by the DNS probe.";
        };
      };

      smartctl = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable SMARTCTL exporter for disk health";
        };
        devices = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["/dev/sda" "/dev/nvme0n1"];
          description = "Disk devices to monitor";
        };
      };

      backup = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable custom backup status exporter";
        };
        timestampFile = lib.mkOption {
          type = lib.types.str;
          default = "/var/backups/last_backup_timestamp";
          description = "File containing last backup timestamp";
        };
        sizeFile = lib.mkOption {
          type = lib.types.str;
          default = "/var/backups/last_backup_size";
          description = "File containing last backup size in bytes";
        };
        jobName = lib.mkOption {
          type = lib.types.str;
          default = "backup";
          description = "Value of the job_name label on backup metrics (used in alert text).";
        };
      };
    };
  };
}
