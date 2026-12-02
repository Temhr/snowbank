{self, ...}: {
  flake.nixosModules.servc--ntfy = self.lib.snow.keyed "observability:ntfy" ({
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.snow.services.ntfy;
    obsLib = self.lib.snow.svc;

    userSubmodule = lib.types.submodule {
      options = {
        name = lib.mkOption {
          type = lib.types.str;
          description = "ntfy user name.";
        };
        role = lib.mkOption {
          type = lib.types.enum ["user" "admin"];
          default = "user";
          description = "ntfy role.";
        };
        passwordEnvVar = lib.mkOption {
          type = lib.types.str;
          description = "Name of the variable in auth.environmentFile that holds this user's password.";
        };
        topics = lib.mkOption {
          type = lib.types.listOf (lib.types.submodule {
            options = {
              topic = lib.mkOption {type = lib.types.str;};
              access = lib.mkOption {type = lib.types.enum ["read-write" "read-only" "write-only" "deny-all"];};
            };
          });
          default = [];
          description = "Per-topic access for this user.";
        };
      };
    };

    provisionScript =
      lib.concatMapStringsSep "\n" (u: ''
        NTFY_PASSWORD="''${${u.passwordEnvVar}}" ntfy user --config ${cfg.dataDir}/server.yml add --ignore-exists --role=${u.role} '${u.name}'
        NTFY_PASSWORD="''${${u.passwordEnvVar}}" ntfy user --config ${cfg.dataDir}/server.yml change-pass '${u.name}'
        ${lib.concatMapStringsSep "\n" (t: "ntfy access --config ${cfg.dataDir}/server.yml '${u.name}' '${t.topic}' ${t.access}") u.topics}
      '')
      cfg.auth.users;
  in {
    imports = [
    ];
    # ============================================================================
    # OPTIONS - Define what can be configured
    # ============================================================================
    options = {
      snow.services.ntfy = {
        # REQUIRED: Enable the service
        enable = lib.mkEnableOption "ntfy push notification server";

        # OPTIONAL: Port to listen on (default: 2586)
        port = lib.mkOption {
          type = lib.types.port;
          default = 2586;
          description = "Port for ntfy to listen on";
        };

        # OPTIONAL: IP to bind to (default: 127.0.0.1 = localhost only)
        listenAddress = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1";
          description = "IP address to bind to (use 0.0.0.0 for all interfaces)";
        };

        # OPTIONAL: Domain for nginx reverse proxy (default: null = no proxy)
        domain = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "ntfy.example.com";
          description = "Domain name for nginx reverse proxy (optional)";
        };

        externalUrl = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "http://192.0.2.10:2586";
          description = "URL that links, redirects and notifications point to when no domain is set. Null keeps the previous fallback.";
        };

        # OPTIONAL: Enable SSL/HTTPS with Let's Encrypt (default: false)
        enableSSL = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable HTTPS with Let's Encrypt (requires domain)";
        };

        # OPTIONAL: Where to store ntfy data (default: /var/lib/ntfy)
        dataDir = lib.mkOption {
          type = lib.types.path;
          default = "/var/lib/ntfy";
          example = "/data/ntfy";
          description = "Directory for ntfy data storage (cache database, attachments)";
        };

        # OPTIONAL: ntfy package to use
        package = lib.mkOption {
          type = lib.types.package;
          default = pkgs.ntfy-sh;
          defaultText = lib.literalExpression "pkgs.ntfy-sh";
          description = "The ntfy package to use";
        };

        # OPTIONAL: Auto-open firewall ports (default: true)
        openFirewall = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Open firewall ports";
        };

        user = lib.mkOption {
          type = lib.types.str;
          default = "ntfy";
          description = "User to run ntfy as";
        };

        group = lib.mkOption {
          type = lib.types.str;
          default = "ntfy";
          description = "Group to run ntfy as";
        };

        uid = lib.mkOption {
          type = lib.types.nullOr lib.types.int;
          default = null;
          description = "Pinned uid for the ntfy user (null = allocate dynamically).";
        };

        gid = lib.mkOption {
          type = lib.types.nullOr lib.types.int;
          default = null;
          description = "Pinned gid for the ntfy group.";
        };

        # OPTIONAL: Extra users added to the service's group (for example, to read its data).
        extraUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["alice"];
          description = "Extra users to add to the ntfy group";
        };

        # ── Message cache ──────────────────────────────────────────────────────
        cacheDuration = lib.mkOption {
          type = lib.types.str;
          default = "12h";
          example = "24h";
          description = "How long published messages are buffered in the cache";
        };

        cacheFile = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "/var/lib/ntfy/cache.db";
          description = ''
            Path to the SQLite cache database. Empty string uses the in-memory
            cache (messages are lost on restart). Set to a path under dataDir
            to persist messages across restarts.
          '';
        };

        # ── Attachments ────────────────────────────────────────────────────────
        attachments = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Enable file attachment support";
          };

          sizeLimit = lib.mkOption {
            type = lib.types.str;
            default = "15M";
            example = "50M";
            description = "Maximum size per attachment file";
          };

          totalSizeLimit = lib.mkOption {
            type = lib.types.str;
            default = "5G";
            example = "10G";
            description = "Maximum total size of all attachments combined";
          };

          expiryDuration = lib.mkOption {
            type = lib.types.str;
            default = "3h";
            example = "24h";
            description = "How long attachments are kept before being deleted";
          };
        };

        # ── Rate limiting ──────────────────────────────────────────────────────
        rateLimit = {
          globalTopicLimit = lib.mkOption {
            type = lib.types.int;
            default = 15000;
            description = "Total number of topics the server will allow";
          };

          subscriberRateLimit = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Enable rate limiting per subscriber IP";
          };
        };

        # ── Authentication ─────────────────────────────────────────────────────
        auth = {
          enable = lib.mkEnableOption "ntfy authentication and access control";

          defaultAccess = lib.mkOption {
            type = lib.types.enum ["deny-all" "read-write" "read-only" "write-only"];
            default = "deny-all";
            description = ''
              Default access policy for unauthenticated users.
              "deny-all" requires authentication for all operations.
              "read-write" allows anonymous publish and subscribe.
            '';
          };

          environmentFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            description = "KEY=VALUE file holding the passwords named by users.*.passwordEnvVar (read by systemd as root).";
          };

          users = lib.mkOption {
            type = lib.types.listOf userSubmodule;
            default = [];
            description = "Users and access rules created at start (idempotent).";
          };
        };

        # ── Web UI ─────────────────────────────────────────────────────────────
        enableWebUI = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable the ntfy web interface";
        };

        # ── SMTP (email-to-ntfy) ───────────────────────────────────────────────
        smtp = {
          enable = lib.mkEnableOption "SMTP server for email-to-ntfy bridge";

          listenAddress = lib.mkOption {
            type = lib.types.str;
            default = ":2525";
            description = "Address and port for the SMTP listener";
          };

          domain = lib.mkOption {
            type = lib.types.str;
            default = "";
            example = "ntfy.example.com";
            description = "SMTP domain — must match the MX record for email-to-ntfy";
          };

          addrPrefix = lib.mkOption {
            type = lib.types.str;
            default = "";
            example = "ntfy-";
            description = ''
              Optional prefix for the SMTP address to disambiguate from other
              addresses on the same domain (e.g. "ntfy-" → ntfy-mytopic@example.com).
            '';
          };
        };

        upstreamBaseUrl = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "https://ntfy.sh";
          description = ''
            Relay poll requests through this server so the official ntfy mobile
            apps get instant push notifications from a self-hosted instance.
            Only a message id is sent upstream, never the message content.
          '';
        };

        # ── Firebase (optional upstream relay) ────────────────────────────────
        firebaseKeyFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = ''
            Path to a Firebase service account JSON key file. When set, ntfy
            will relay published messages to Firebase Cloud Messaging so that
            the official Android/iOS apps can receive push notifications even
            when the ntfy app is not running.
            Manage the file with sops-nix or agenix to keep it out of the store.
          '';
        };
      };
    };

    # ============================================================================
    # CONFIG - What happens when the service is enabled
    # ============================================================================
    config = lib.mkIf cfg.enable {
      # ============================================================================
      # ASSERTIONS - Catch invalid option combinations at eval time
      # ============================================================================
      assertions = [
        (obsLib.mkSslAssertion {
          inherit (cfg) enableSSL domain;
          moduleName = "snow.services.ntfy";
        })
        {
          assertion = cfg.auth.users == [] || (cfg.auth.enable && cfg.auth.environmentFile != null);
          message = "snow.services.ntfy.auth.users needs auth.enable = true and auth.environmentFile set.";
        }
        {
          assertion = !(cfg.smtp.enable && cfg.smtp.domain == "");
          message = ''
            snow.services.ntfy.smtp.enable requires snow.services.ntfy.smtp.domain
            to be set to the domain whose MX record points at this server.
          '';
        }
        {
          assertion = !(cfg.attachments.enable && cfg.cacheFile == "");
          message = ''
            snow.services.ntfy.attachments.enable requires a persistent cache.
            Set snow.services.ntfy.cacheFile to a path such as
            "${cfg.dataDir}/cache.db" so attachment metadata survives restarts.
          '';
        }
      ];

      # ----------------------------------------------------------------------------
      # DIRECTORY SETUP - Create necessary directories with proper permissions
      # ----------------------------------------------------------------------------
      systemd.tmpfiles.rules =
        [
          "d ${cfg.dataDir} 0750 ${cfg.user} ${cfg.group} -"
        ]
        ++ lib.optionals cfg.attachments.enable [
          "d ${cfg.dataDir}/attachments 0750 ${cfg.user} ${cfg.group} -"
        ];

      # ----------------------------------------------------------------------------
      # USER SETUP - Create dedicated system user
      # ----------------------------------------------------------------------------
      users.users = lib.mkMerge (
        [
          {
            ${cfg.user} = {
              isSystemUser = true;
              group = cfg.group;
              home = cfg.dataDir;
              description = "ntfy service user";
              uid = cfg.uid;
            };
          }
        ]
        ++ map (u: {${u} = {extraGroups = [cfg.group];};}) cfg.extraUsers
      );

      users.groups.${cfg.group} = {gid = cfg.gid;};

      # ----------------------------------------------------------------------------
      # PERMISSIONS - fix ownership every boot, after dataDir is actually mounted
      # ----------------------------------------------------------------------------
      systemd.services.ntfy-permissions = obsLib.mkDataDirPermissionsService {
        inherit pkgs;
        dataDir = cfg.dataDir;
        user = cfg.user;
        group = cfg.group;
        requiredBy = ["ntfy.service"];
      };

      # ----------------------------------------------------------------------------
      # NTFY SERVICE - Configure the systemd service
      # ----------------------------------------------------------------------------
      systemd.services.ntfy = {
        description = "ntfy Push Notification Server";
        wantedBy = ["multi-user.target"];
        after = ["network.target" "ntfy-permissions.service"];

        serviceConfig =
          obsLib.mkServiceHardening {
            writablePaths = [cfg.dataDir];
            extraHardening = true;
          }
          // {
            Type = "simple";
            User = cfg.user;
            Group = cfg.group;
            ExecStart = "${cfg.package}/bin/ntfy serve --config ${cfg.dataDir}/server.yml";
            Restart = "on-failure";
            RestartSec = "10s";
            # ntfy serves its own web UI from embedded assets — no additional
            # filesystem access beyond dataDir is required.
          }
          // lib.optionalAttrs (cfg.firebaseKeyFile != null) {
            # Expose the key path as an env var so the config can reference it
            # without baking the store path into the YAML.
            Environment = "NTFY_FIREBASE_KEY_FILE=${cfg.firebaseKeyFile}";
          };

        preStart = let
          # Build the server config as a Nix attrset then serialise to YAML
          # via remarshal — same pattern as the Loki module.
          baseConfig = {
            base-url =
              if cfg.domain != null
              then "${
                if cfg.enableSSL
                then "https"
                else "http"
              }://${cfg.domain}"
              else if cfg.externalUrl != null
              then cfg.externalUrl
              else "http://${cfg.listenAddress}:${toString cfg.port}";

            listen-http = "${cfg.listenAddress}:${toString cfg.port}";

            cache-duration = cfg.cacheDuration;

            global-topic-limit = cfg.rateLimit.globalTopicLimit;
            visitor-subscription-limit = 30;
            visitor-request-limit-burst = 60;
            visitor-request-limit-replenish = "5s";

            enable-signup = false;
            enable-login = cfg.auth.enable;
            enable-reservations = cfg.auth.enable;
            enable-metrics = true;
            behind-proxy = cfg.domain != null;
          };

          cacheConfig = lib.optionalAttrs (cfg.cacheFile != "") {
            cache-file = cfg.cacheFile;
          };

          attachmentConfig = lib.optionalAttrs cfg.attachments.enable {
            attachment-cache-dir = "${cfg.dataDir}/attachments";
            attachment-file-size-limit = cfg.attachments.sizeLimit;
            attachment-total-size-limit = cfg.attachments.totalSizeLimit;
            attachment-expiry-duration = cfg.attachments.expiryDuration;
          };

          authConfig = lib.optionalAttrs cfg.auth.enable {
            auth-file = "${cfg.dataDir}/user.db";
            auth-default-access = cfg.auth.defaultAccess;
          };

          webConfig = lib.optionalAttrs (!cfg.enableWebUI) {
            web-root = "disable";
          };

          smtpConfig = lib.optionalAttrs cfg.smtp.enable (
            {
              smtp-server-listen = cfg.smtp.listenAddress;
              smtp-server-domain = cfg.smtp.domain;
            }
            // lib.optionalAttrs (cfg.smtp.addrPrefix != "") {
              smtp-server-addr-prefix = cfg.smtp.addrPrefix;
            }
          );

          upstreamConfig = lib.optionalAttrs (cfg.upstreamBaseUrl != null) {
            upstream-base-url = cfg.upstreamBaseUrl;
          };

          subscriberRateConfig = lib.optionalAttrs cfg.rateLimit.subscriberRateLimit {
            visitor-subscriber-rate-limiting = true;
          };

          serverConfig =
            baseConfig
            // cacheConfig
            // attachmentConfig
            // authConfig
            // webConfig
            // smtpConfig
            // upstreamConfig
            // subscriberRateConfig;

          jsonFile =
            builtins.toFile "ntfy-server.json"
            (builtins.toJSON serverConfig);

          yamlTmp = "${cfg.dataDir}/server.yml.tmp";
        in ''
          ${pkgs.remarshal}/bin/remarshal \
            -i ${jsonFile} \
            -o ${yamlTmp} \
            -if json \
            -of yaml

          install -m 640 -o ${cfg.user} -g ${cfg.group} ${yamlTmp} ${cfg.dataDir}/server.yml
        '';
      };

      systemd.services.ntfy-provision = lib.mkIf (cfg.auth.enable && cfg.auth.users != []) {
        description = "Provision ntfy users and access rules";
        wantedBy = ["multi-user.target"];
        after = ["ntfy.service"];
        wants = ["ntfy.service"];
        path = [cfg.package pkgs.gnugrep pkgs.curl pkgs.coreutils];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = cfg.user;
          Group = cfg.group;
          EnvironmentFile = cfg.auth.environmentFile;
        };
        script = ''
          set -eu
          for _ in $(seq 1 30); do
            curl -sf http://127.0.0.1:${toString cfg.port}/v1/health >/dev/null && break
            sleep 1
          done
          curl -sf http://127.0.0.1:${toString cfg.port}/v1/health >/dev/null \
            || { echo "ntfy not healthy after 30s; see journalctl -u ntfy" >&2; exit 1; }
          ${provisionScript}
        '';
      };

      # ----------------------------------------------------------------------------
      # NGINX REVERSE PROXY - Only configured if domain is set
      # ----------------------------------------------------------------------------
      services.nginx.enable = lib.mkIf (cfg.domain != null) true;
      services.nginx.virtualHosts = obsLib.mkNginxVirtualHost {
        inherit (cfg) domain listenAddress port enableSSL;
        extraConfig = ''
          # Disable buffering so SSE messages are flushed immediately
          proxy_buffering off;
          proxy_read_timeout 1800s;
          proxy_send_timeout 1800s;

          # Allow large attachment uploads
          client_max_body_size 50M;
        '';
      };

      # ----------------------------------------------------------------------------
      # FIREWALL - Open necessary ports if requested
      # ----------------------------------------------------------------------------
      networking.firewall.allowedTCPPorts =
        lib.mkIf cfg.openFirewall
        (obsLib.mkFirewallPorts {
            inherit (cfg) domain listenAddress;
            servicePort = cfg.port;
          }
          ++ lib.optionals cfg.smtp.enable [(lib.toInt (lib.last (lib.splitString ":" cfg.smtp.listenAddress)))]);
    };
  });
}
