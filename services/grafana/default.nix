{self, ...}: {
  # Exposed for flake/ci/observability-checks.nix (dashboard lint).
  flake.lib.snow.grafanaDashboards = ./dashboards;

  flake.nixosModules.servc--grafana = self.lib.snow.keyed "observability:grafana" ({
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.snow.services.grafana;
    obsLib = self.lib.snow.svc;

    # The module's own dashboards directory — all JSON files live here.
    # extraDashboards entries are resolved to paths inside this folder.
    dashboardsDir = ./dashboards;

    # Convert the extraDashboards list of names into the same attrset shape
    # as cfg.dashboards, resolving each name to its path in dashboardsDir.
    extraDashboardAttrs = lib.listToAttrs (map (name: {
        inherit name;
        value = {
          path = "${dashboardsDir}/${name}.json";
          folder = "maintenance";
          editable = true;
          updateInterval = 10;
        };
      })
      cfg.extraDashboards);

    # Datasource provisioning: one merged YAML file, same JSON→YAML pattern
    # used by Loki and ntfy's own config generation.
    #
    # Grafana plugin ids are case-sensitive and lowercase ("prometheus",
    # "loki"). A type such as "Loki" provisions fine but shows up as a
    # missing plugin, so the type is normalised here.
    datasourcesConfig = {
      apiVersion = 1;
      datasources = map (ds:
        {
          inherit (ds) name url access isDefault editable jsonData;
          type = lib.toLower ds.type;
        }
        // lib.optionalAttrs (ds.uid != null) {inherit (ds) uid;})
      cfg.provisioning.datasources;
    };

    datasourcesJsonFile =
      builtins.toFile "grafana-datasources.json"
      (builtins.toJSON datasourcesConfig);

    # Single merged set used everywhere in config.
    allDashboards = cfg.dashboards // extraDashboardAttrs;

    rootUrl =
      if cfg.domain != null
      then "${
        if cfg.enableSSL
        then "https"
        else "http"
      }://${cfg.domain}/"
      else if cfg.externalUrl != null
      then cfg.externalUrl
      else "http://localhost:${toString cfg.port}/";

    serverDomain =
      if cfg.domain != null
      then cfg.domain
      else "localhost";

    # Reusable submodule type for a single dashboard entry.
    dashboardSubmodule = lib.types.submodule {
      options = {
        path = lib.mkOption {
          type = lib.types.path;
          description = "Path to the dashboard JSON file.";
        };
        folder = lib.mkOption {
          type = lib.types.str;
          default = "maintenance";
          description = "Grafana folder to place this dashboard in.";
        };
        editable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Allow editing this dashboard in the Grafana UI.";
        };
        updateInterval = lib.mkOption {
          type = lib.types.int;
          default = 10;
          description = "How often Grafana checks for file changes (seconds).";
        };
      };
    };
  in {
    imports = [
    ];

    # ============================================================================
    # OPTIONS
    # ============================================================================
    options.snow.services.grafana = {
      enable = lib.mkEnableOption "Grafana monitoring and visualization platform";

      port = lib.mkOption {
        type = lib.types.port;
        default = 3101;
        description = "Port for Grafana to listen on.";
      };

      listenAddress = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        description = "IP address to bind to. Use 0.0.0.0 for all interfaces.";
      };

      domain = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "grafana.example.com";
        description = "Domain name for nginx reverse proxy. Null disables the proxy.";
      };

      externalUrl = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "http://192.0.2.10:3101/";
        description = "URL that links, redirects and notifications point to when no domain is set. Null keeps the previous fallback.";
      };

      enableSSL = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable HTTPS with Let's Encrypt. Requires domain to be set.";
      };

      dataDir = lib.mkOption {
        type = lib.types.path;
        default = "/var/lib/grafana";
        example = "/data/grafana";
        description = "Root directory for Grafana data, logs, plugins, and dashboards.";
      };

      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.grafana;
        defaultText = lib.literalExpression "pkgs.grafana";
        description = "The Grafana package to use.";
      };

      openFirewall = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Open firewall ports automatically.";
      };

      allowAnonymous = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Allow anonymous read-only access to dashboards.";
      };

      user = lib.mkOption {
        type = lib.types.str;
        default = "grafana";
        description = "System user to run Grafana as.";
      };

      group = lib.mkOption {
        type = lib.types.str;
        default = "grafana";
        description = "System group to run Grafana as.";
      };

      uid = lib.mkOption {
        type = lib.types.nullOr lib.types.int;
        default = null;
        description = "Pinned uid for the grafana user (null = allocate dynamically).";
      };

      gid = lib.mkOption {
        type = lib.types.nullOr lib.types.int;
        default = null;
        description = "Pinned gid for the grafana group.";
      };

      # OPTIONAL: Extra users added to the service's group (for example, to read its data).
      extraUsers = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        example = ["alice"];
        description = "Extra users to add to the groups";
      };

      # ── Secrets ──────────────────────────────────────────────────────────────
      # Both options are plain strings on purpose: a `path` type would copy a
      # literal path into the world-readable Nix store. Point them at runtime
      # files (sops-nix, agenix, ...) that the grafana user can read.
      credentialsFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/run/secrets/GRAFANA_ADMIN_PASSWORD";
        description = ''
          Path to a file containing the raw admin password (no KEY=VALUE
          wrapper). Passed to Grafana via GF_SECURITY_ADMIN_PASSWORD__FILE.

          Note that Grafana only applies this when it first creates its
          database. To change the password of an existing instance use
          `grafana cli admin reset-admin-password`.
        '';
      };

      secretKeyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/run/secrets/GRAFANA_SECRET_KEY";
        description = ''
          Path to a file containing Grafana's `secret_key`, used to encrypt
          secrets stored in the database. Passed to Grafana via
          GF_SECURITY_SECRET_KEY__FILE. If null, Grafana falls back to its
          well-known built-in default key, which is insecure.

          WARNING: changing the key on an existing instance makes secrets
          already stored in the database unreadable. Back up grafana.db first.
        '';
      };

      # ── Base dashboards (module-owned, always provisioned) ──────────────────
      dashboards = lib.mkOption {
        type = lib.types.attrsOf dashboardSubmodule;
        description = ''
          Module-owned dashboards provisioned on every host that enables this
          service. To add host-specific dashboards without touching this set,
          use extraDashboards instead.
        '';
        default = {
          #maintenance = {
          #  path = "${dashboardsDir}/maintenance-checklist.json";
          #  folder = "maintenance";
          #};
          system-overview-v5 = {
            path = "${dashboardsDir}/system-overview-v5.json";
            folder = "maintenance";
          };
        };
      };

      # ── Per-host extras: just name the JSON file (no path needed) ──────────
      extraDashboards = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = ''
          Names of additional dashboards to provision on this host.
          Each name must match a JSON file in the module's own dashboards/
          directory (e.g. "zfs-monitoring" loads dashboards/zfs-monitoring.json).

          All extra dashboards are placed in the "maintenance" folder and are
          editable by default.

          Example — enable the ZFS dashboard on a host that has ZFS:

            snow.services.grafana.extraDashboards = [ "zfs-monitoring" ];

          Example — enable multiple extra dashboards:

            snow.services.grafana.extraDashboards = [
              "zfs-monitoring"
              "docker"
              "nginx"
            ];
        '';
        example = ["zfs-monitoring" "docker"];
      };

      prometheusUrl = lib.mkOption {
        type = lib.types.str;
        default = "http://localhost:9090";
        description = "Prometheus URL written into the dashboards' prometheus_url variable (used by the Open in Prometheus links). Must be reachable from the browser.";
      };

      timersRegex = lib.mkOption {
        type = lib.types.str;
        default = "nixos-upgrade.timer|nix-gc.timer";
        example = "nixos-upgrade.timer|backup.timer";
        description = "Regular expression of systemd timer names shown in the system-overview dashboard's \"Time since each timer last fired\" panel (written into the dashboard's timers_regex variable).";
      };

      # ── Datasource auto-provisioning ─────────────────────────────────────────
      provisioning.datasources = lib.mkOption {
        type = lib.types.listOf (lib.types.submodule {
          options = {
            name = lib.mkOption {
              type = lib.types.str;
              description = "Datasource name shown in the Grafana UI.";
            };
            uid = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Stable datasource uid (lets dashboards reference it by id). Null lets Grafana generate one.";
            };
            type = lib.mkOption {
              type = lib.types.str;
              example = "prometheus";
              description = ''
                Grafana datasource plugin id (e.g. prometheus, loki). Plugin
                ids are lowercase; the value is lowercased before provisioning.
              '';
            };
            url = lib.mkOption {
              type = lib.types.str;
              description = "Datasource URL, e.g. http://127.0.0.1:9090.";
            };
            access = lib.mkOption {
              type = lib.types.str;
              default = "proxy";
              description = "proxy (Grafana backend proxies requests) or direct.";
            };
            isDefault = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            editable = lib.mkOption {
              type = lib.types.bool;
              default = true;
            };
            jsonData = lib.mkOption {
              type = lib.types.attrs;
              default = {};
              description = "Extra jsonData fields passed to the datasource plugin.";
            };
          };
        });
        default = [];
        description = ''
          Datasources to auto-provision via Grafana's file-based provisioning.
          Intended to be set by a stack module wiring this Grafana instance to
          sibling services (Prometheus, Loki), not typically set by hand on a host.
        '';
        example = [
          {
            name = "Prometheus";
            type = "prometheus";
            url = "http://127.0.0.1:9090";
            isDefault = true;
          }
        ];
      };
    };

    # ============================================================================
    # CONFIG
    # ============================================================================
    config = lib.mkIf cfg.enable {
      warnings =
        lib.optional (cfg.secretKeyFile == null)
        "snow.services.grafana: secretKeyFile is not set, so Grafana uses its insecure built-in default secret_key.";

      # Guard: catch unknown dashboard names before anything tries to run.
      assertions = [
        (obsLib.mkSslAssertion {
          inherit (cfg) enableSSL domain;
          moduleName = "snow.services.grafana";
        })
        {
          assertion =
            builtins.all (
              name:
                builtins.pathExists "${dashboardsDir}/${name}.json"
            )
            cfg.extraDashboards;
          message = let
            missing =
              builtins.filter (
                name:
                  !(builtins.pathExists "${dashboardsDir}/${name}.json")
              )
              cfg.extraDashboards;
          in ''
            snow.services.grafana.extraDashboards references JSON files that do
            not exist in the module's dashboards/ directory:
              ${lib.concatStringsSep "\n  " (map (n: "${n}.json") missing)}
            Add the missing files to modules/nixos/grafana/dashboards/ and run
            `git add` so the flake can see them.
          '';
        }
        {
          assertion = let
            baseKeys = builtins.attrNames cfg.dashboards;
            dupes = builtins.filter (k: builtins.elem k baseKeys) cfg.extraDashboards;
          in
            dupes == [];
          message = let
            baseKeys = builtins.attrNames cfg.dashboards;
            dupes = builtins.filter (k: builtins.elem k baseKeys) cfg.extraDashboards;
          in ''
            snow.services.grafana.extraDashboards names that clash with
            built-in dashboards: ${lib.concatStringsSep ", " dupes}.
            These are already provisioned by default; remove them from
            extraDashboards.
          '';
        }
      ];

      # ── Directory setup ──────────────────────────────────────────────────────
      systemd.tmpfiles.rules =
        [
          "d ${cfg.dataDir}            0770 ${cfg.user} ${cfg.group} -"
          "d ${cfg.dataDir}/data       0770 ${cfg.user} ${cfg.group} -"
          "d ${cfg.dataDir}/logs       0770 ${cfg.user} ${cfg.group} -"
          "d ${cfg.dataDir}/plugins    0770 ${cfg.user} ${cfg.group} -"
          "d ${cfg.dataDir}/dashboards 0775 ${cfg.user} ${cfg.group} -"
        ]
        ++ lib.mapAttrsToList (
          name: _: "d ${cfg.dataDir}/dashboards/${name} 0775 ${cfg.user} ${cfg.group} -"
        )
        allDashboards;

      # ── User / group ─────────────────────────────────────────────────────────
      users.users = lib.mkMerge (
        [
          {
            ${cfg.user} = {
              isSystemUser = true;
              group = cfg.group;
              home = cfg.dataDir;
              description = "Grafana service user";
              uid = cfg.uid;
            };
          }
        ]
        ++ map (u: {${u} = {extraGroups = [cfg.group];};}) cfg.extraUsers
      );

      users.groups.${cfg.group} = {gid = cfg.gid;};

      # ----------------------------------------------------------------------------
      # PERMISSIONS - fix ownership every boot, after dataDir is actually mounted
      #
      # The ExecStartPre script below creates and chowns several subdirectories
      # itself at every start, but only ones it knows to create — it doesn't
      # recursively fix ownership on the whole tree (e.g. existing dashboard
      # JSON/db files left behind from a UID that has since drifted). This
      # oneshot does that, and also correctly waits for a separate-mount
      # dataDir instead of racing it the way tmpfiles "d" rules can.
      # ----------------------------------------------------------------------------
      systemd.services.grafana-permissions = obsLib.mkDataDirPermissionsService {
        inherit pkgs;
        dataDir = cfg.dataDir;
        user = cfg.user;
        group = cfg.group;
        requiredBy = ["grafana.service"];
      };

      # ── Grafana systemd service ───────────────────────────────────────────────
      systemd.services.grafana = {
        description = "Grafana Monitoring and Visualization Platform";
        wantedBy = ["multi-user.target"];
        after = ["network.target" "grafana-permissions.service"];

        environment =
          {
            GF_PATHS_DATA = "${cfg.dataDir}/data";
            GF_PATHS_LOGS = "${cfg.dataDir}/logs";
            GF_PATHS_PLUGINS = "${cfg.dataDir}/plugins";
            GF_PATHS_PROVISIONING = "${cfg.dataDir}/provisioning";
            GF_LOG_MODE = "console file";
            GF_LOG_LEVEL = "info";
            GF_SERVER_HTTP_PORT = toString cfg.port;
            GF_SERVER_HTTP_ADDR = cfg.listenAddress;
            GF_SERVER_DOMAIN = serverDomain;
            GF_SERVER_ROOT_URL = rootUrl;
            GF_AUTH_ANONYMOUS_ENABLED = lib.boolToString cfg.allowAnonymous;
            GF_AUTH_ANONYMOUS_ORG_ROLE = "Viewer";
            GF_ANALYTICS_REPORTING_ENABLED = "false";
            GF_ANALYTICS_CHECK_FOR_UPDATES = "false";
            GF_ANALYTICS_CHECK_FOR_PLUGIN_UPDATES = "false";
            GF_USERS_ALLOW_SIGN_UP = "false";
            GF_SECURITY_DISABLE_GRAVATAR = "true";
            GF_SECURITY_COOKIE_SECURE = lib.boolToString cfg.enableSSL;
            GF_SECURITY_COOKIE_SAMESITE = "lax";
            GF_SNAPSHOTS_EXTERNAL_ENABLED = "false";
            GF_NEWS_NEWS_FEED_ENABLED = "false";
            GF_DATABASE_TYPE = "sqlite3";
            GF_DATABASE_PATH = "${cfg.dataDir}/data/grafana.db";
          }
          # Grafana reads any GF_*__FILE variable from the named file, so the
          # secrets never enter the Nix store or the unit's environment.
          // lib.optionalAttrs (cfg.secretKeyFile != null) {
            GF_SECURITY_SECRET_KEY__FILE = cfg.secretKeyFile;
          }
          // lib.optionalAttrs (cfg.credentialsFile != null) {
            GF_SECURITY_ADMIN_PASSWORD__FILE = cfg.credentialsFile;
          };

        serviceConfig =
          obsLib.mkServiceHardening {
            writablePaths = [cfg.dataDir];
            extraHardening = true;
          }
          // {
            Type = "simple";
            # Dashboards and provisioning files are group-readable (tmpfiles modes 0775/0770).
            UMask = "0027";
            User = cfg.user;
            Group = cfg.group;
            WorkingDirectory = cfg.dataDir;
            ExecStart = "${cfg.package}/bin/grafana server --homepath=${cfg.package}/share/grafana";
            Restart = "on-failure";
            RestartSec = "10s";

            ExecStartPre = [
              # Step 1 — runs as root (+):
              #   a) Remove any dashboard directories and provisioning configs
              #      that are no longer in allDashboards (stale cleanup).
              #   b) Create all directories the provisioning step needs.
              "+${pkgs.writeShellScript "grafana-setup" ''
                # ── known dashboard names (baked in at eval time) ─────────────
                known="${lib.concatStringsSep " " (builtins.attrNames allDashboards)}"

                # Helper: returns 0 if $1 is in $known, 1 otherwise.
                is_known() {
                  for k in $known; do
                    [ "$k" = "$1" ] && return 0
                  done
                  return 1
                }

                # ── remove stale dashboard directories ────────────────────────
                if [ -d ${cfg.dataDir}/dashboards ]; then
                  for dir in ${cfg.dataDir}/dashboards/*/; do
                    [ -d "$dir" ] || continue
                    name="$(basename "$dir")"
                    if ! is_known "$name"; then
                      echo "grafana-setup: removing stale dashboard dir: $name"
                      rm -rf "$dir"
                    fi
                  done
                fi

                # ── remove stale provisioning YAML configs ────────────────────
                if [ -d ${cfg.dataDir}/provisioning/dashboards ]; then
                  for yaml in ${cfg.dataDir}/provisioning/dashboards/*.yaml; do
                    [ -f "$yaml" ] || continue
                    name="$(basename "$yaml" .yaml)"
                    if ! is_known "$name"; then
                      echo "grafana-setup: removing stale provisioning config: $name.yaml"
                      rm -f "$yaml"
                    fi
                  done
                fi

                # ── clean Grafana SQLite database ────────────────────────────
                db="${cfg.dataDir}/data/grafana.db"
                # Run sqlite as the grafana user so no root-owned journal files are left behind.
                sq() { ${pkgs.util-linux}/bin/runuser -u ${cfg.user} -- ${pkgs.sqlite}/bin/sqlite3 -cmd '.timeout 5000' "$db" "$@"; }
                if [ -f "$db" ]; then
                  # One backup per day, before anything is deleted.
                  cp -n "$db" "$db.pre-cleanup-$(date +%F)" 2>/dev/null || true
                  known_sql="${
                  lib.concatStringsSep ","
                  (map (n: "'${n}'") (builtins.attrNames allDashboards))
                }"

                  # A dashboard whose provisioned uid in the DB differs from the JSON file's uid is
                  # also removed so it re-provisions cleanly.
                  mismatch_sql=""
                  ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: dashboard: ''
                    json_uid=$(${pkgs.jq}/bin/jq -r '.uid // empty' ${dashboard.path} 2>/dev/null || true)
                    if [ -n "$json_uid" ]; then
                      mismatch_sql="$mismatch_sql OR (dp.name = '${name}' AND d.uid != '$json_uid')"
                    fi
                  '')
                  allDashboards)}

                  sq "
                  BEGIN;
                  CREATE TEMP TABLE doomed AS
                    SELECT d.id AS id FROM dashboard d
                    INNER JOIN dashboard_provisioning dp ON dp.dashboard_id = d.id
                    WHERE dp.name NOT IN ($known_sql) $mismatch_sql;
                  DELETE FROM dashboard_version      WHERE dashboard_id IN (SELECT id FROM doomed);
                  DELETE FROM dashboard_tag          WHERE dashboard_id IN (SELECT id FROM doomed);
                  DELETE FROM star                   WHERE dashboard_id IN (SELECT id FROM doomed);
                  DELETE FROM dashboard_provisioning WHERE dashboard_id IN (SELECT id FROM doomed);
                  DELETE FROM dashboard              WHERE id IN (SELECT id FROM doomed);
                  DELETE FROM dashboard WHERE is_folder = 1
                    AND id NOT IN (SELECT DISTINCT folder_id FROM dashboard WHERE folder_id IS NOT NULL AND is_folder = 0)
                    AND id NOT IN (SELECT dashboard_id FROM dashboard_provisioning);
                  COMMIT;"

                  echo "grafana-setup: database cleanup complete"
                fi

                # ── create required directories ───────────────────────────────
                install -d -m 0775 -o ${cfg.user} -g ${cfg.group} \
                  ${cfg.dataDir}/provisioning \
                  ${cfg.dataDir}/provisioning/dashboards \
                  ${cfg.dataDir}/provisioning/datasources \
                  ${cfg.dataDir}/provisioning/notifiers \
                  ${lib.concatStringsSep " \\\n                " (
                  lib.mapAttrsToList (
                    name: _: "${cfg.dataDir}/dashboards/${name}"
                  )
                  allDashboards
                )}
              ''}"

              # Step 2 — runs as grafana user: write the datasource config and
              # copy JSON files + write provisioning YAML for every dashboard.
              (pkgs.writeShellScript "grafana-provision" (
                lib.optionalString (cfg.provisioning.datasources != []) ''
                  ${pkgs.remarshal}/bin/remarshal \
                    -i ${datasourcesJsonFile} \
                    -o ${cfg.dataDir}/provisioning/datasources/datasources.yaml.tmp \
                    -if json \
                    -of yaml
                  mv ${cfg.dataDir}/provisioning/datasources/datasources.yaml.tmp \
                    ${cfg.dataDir}/provisioning/datasources/datasources.yaml
                ''
                + lib.concatStringsSep "\n" (lib.mapAttrsToList (name: dashboard: ''
                    # ── dashboard: ${name} ──
                    if [ -f ${dashboard.path} ]; then
                      ${pkgs.jq}/bin/jq --arg u "${cfg.prometheusUrl}" --arg t "${cfg.timersRegex}" \
                        '(.templating.list[]? | select(.name=="prometheus_url")) |= (.query=$u | .current={text:$u,value:$u})
                          | (.templating.list[]? | select(.name=="timers_regex")) |= (.query=$t | .current={text:$t,value:$t})' \
                        ${dashboard.path} > ${cfg.dataDir}/dashboards/${name}/dashboard.json.tmp
                      chmod 644 ${cfg.dataDir}/dashboards/${name}/dashboard.json.tmp
                      mv ${cfg.dataDir}/dashboards/${name}/dashboard.json.tmp ${cfg.dataDir}/dashboards/${name}/dashboard.json
                    else
                      echo "WARNING: dashboard file not found: ${dashboard.path}" >&2
                    fi

                    cat > ${cfg.dataDir}/provisioning/dashboards/${name}.yaml << 'DASHEOF'
                    apiVersion: 1
                    providers:
                      - name: '${name}'
                        orgId: 1
                        folder: '${dashboard.folder}'
                        type: file
                        disableDeletion: false
                        updateIntervalSeconds: ${toString dashboard.updateInterval}
                        allowUiUpdates: ${lib.boolToString dashboard.editable}
                        options:
                          path: ${cfg.dataDir}/dashboards/${name}
                          foldersFromFilesStructure: false
                    DASHEOF
                  '')
                  allDashboards)
              ))
            ];
          };
      };

      # ── nginx reverse proxy ──────────────────────────────────────────────────
      services.nginx.enable = lib.mkIf (cfg.domain != null) true;
      services.nginx.virtualHosts = obsLib.mkNginxVirtualHost {
        inherit (cfg) domain listenAddress port enableSSL;
        extraConfig = ''
          proxy_buffer_size       128k;
          proxy_buffers         4 256k;
          proxy_busy_buffers_size 256k;
        '';
      };

      # ── Firewall ─────────────────────────────────────────────────────────────
      networking.firewall.allowedTCPPorts =
        lib.mkIf cfg.openFirewall
        (obsLib.mkFirewallPorts {
          inherit (cfg) domain listenAddress;
          servicePort = cfg.port;
        });
    };
  });
}
