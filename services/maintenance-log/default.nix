{self, ...}: {
  # Exposed for flake/ci/observability-checks.nix (shellcheck).
  flake.lib.snow.maintenanceLoggerScript = ./maintenance-logger.sh;

  flake.nixosModules.servc--maintenance-log = self.lib.snow.keyed "observability:maintenance-log" ({
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.snow.services.maintenance-log;
    checklist = cfg.checklist;
    checklistFile = pkgs.writeText "maintenance-checklist.tsv" (
      lib.concatMapStringsSep "\n" (s: "${s.code}\t${s.name}\t${s.hint}") checklist
    );

    # One metric line per checklist section: last completion time, 0 when never done.
    lastCompletedLines =
      lib.concatMapStringsSep "\n" (s: ''
        v=$(awk -F'\t' -v s='${s.code}' '$1==s {print $2}' "$last")
        echo "maintenance_last_completed_timestamp_seconds{section=\"${s.code}\"} ''${v:-0}"
      '')
      checklist;
  in {
    options.snow.services.maintenance-log = {
      enable = lib.mkEnableOption "maintenance task logging helper";

      checklist = lib.mkOption {
        type = lib.types.listOf (lib.types.submodule {
          options = {
            code = lib.mkOption {type = lib.types.str;};
            name = lib.mkOption {type = lib.types.str;};
            hint = lib.mkOption {type = lib.types.str;};
          };
        });
        default = [];
        description = "Maintenance sections (code, name, hint). The consumer or stack supplies the list.";
      };

      logPath = lib.mkOption {
        type = lib.types.str;
        default = "/var/log/maintenance.jsonl";
        description = "Path of the maintenance log (JSON lines). Must NOT end in .log or the /var/log/*.log pipeline would ingest it twice.";
      };

      textfileDir = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/var/lib/node_exporter";
        description = "node_exporter textfile directory; when set, completion metrics are written there every 5 minutes.";
      };

      lokiJob = lib.mkOption {
        type = lib.types.str;
        default = "maintenance-log";
        description = "Value of the Loki `job` label for this log. Consumers that ship the file must label it with this. The bundled system-overview dashboard (panels 431 and 432) queries the default value.";
      };
    };

    config = lib.mkIf cfg.enable (lib.mkMerge [
      {
        assertions = [
          {
            assertion = !(lib.hasSuffix ".log" cfg.logPath);
            message = "snow.services.maintenance-log.logPath must not end in .log (it would also be tailed by the /var/log/*.log pipeline and ingested twice).";
          }
        ];

        # Writable by wheel only: world-writable would let any local user forge audit entries.
        systemd.tmpfiles.rules = [
          "f ${cfg.logPath} 0664 root wheel - -"
          "z ${cfg.logPath} 0664 root wheel - -"
        ];

        environment.systemPackages = [
          (pkgs.writeShellScriptBin "maintenance-log" ''
            export PATH=${lib.makeBinPath [pkgs.jq pkgs.coreutils pkgs.gawk pkgs.gnugrep]}:$PATH
            export MAINTENANCE_LOG=''${MAINTENANCE_LOG:-${lib.escapeShellArg cfg.logPath}}
            export MAINTENANCE_CHECKLIST=''${MAINTENANCE_CHECKLIST:-${checklistFile}}
            ${builtins.readFile ./maintenance-logger.sh}
          '')
          pkgs.jq
        ];

        # Monthly rotation, two years kept. copytruncate is safe because Alloy tails by position.
        services.logrotate.settings.maintenance = {
          files = [cfg.logPath];
          frequency = "monthly";
          rotate = 24;
          compress = true;
          delaycompress = true;
          copytruncate = true;
          missingok = true;
          notifempty = true;
        };
      }

      (lib.mkIf (cfg.textfileDir != null) {
        systemd.services.maintenance-log-metrics = {
          description = "Write maintenance completion metrics for node_exporter";
          path = [pkgs.jq pkgs.coreutils pkgs.gawk];
          serviceConfig.Type = "oneshot";
          script = ''
            set -eu
            out=${cfg.textfileDir}/maintenance.prom
            tmp="$out.tmp"
            last=$(mktemp)
            # Current file plus the last rotated one; bad lines are skipped by fromjson?.
            cat ${lib.escapeShellArg cfg.logPath} ${lib.escapeShellArg "${cfg.logPath}.1"} 2>/dev/null \
              | jq -rR 'fromjson? | select(.status=="completed") | [.section, (.timestamp | fromdateiso8601)] | @tsv' \
              | awk -F'\t' '{ if ($2 > m[$1]) m[$1] = $2 } END { for (s in m) print s "\t" m[s] }' > "$last"
            {
              echo '# TYPE maintenance_last_completed_timestamp_seconds gauge'
              ${lastCompletedLines}
            } > "$tmp"
            rm -f "$last"
            chmod 644 "$tmp"
            mv "$tmp" "$out"
          '';
        };

        systemd.timers.maintenance-log-metrics = {
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "1min";
            OnUnitActiveSec = "5min";
          };
        };
      })
    ]);
  });
}
