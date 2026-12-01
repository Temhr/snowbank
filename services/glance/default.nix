{self, ...}: let
  snow = self.lib.snow;
in {
  flake.nixosModules.servc--glance = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.snow.services.glance;

    # Import the pages configuration from _glance-pages.nix
    pagesConfig = import ./_glance-pages.nix {allHosts = config.snow.services.glance.hosts;};

    # Convert pages to a JSON file (will be converted to YAML in preStart)
    pagesJsonFile =
      builtins.toFile "glance-pages.json"
      (builtins.toJSON {pages = pagesConfig;});
  in {
    # ============================================================================
    # OPTIONS - Define what can be configured
    # ============================================================================
    options = {
      snow.services.glance = {
        # REQUIRED: Enable the service
        enable = lib.mkEnableOption "Glance dashboard service";

        hosts = lib.mkOption {
          type = lib.types.attrsOf (lib.types.submodule {options.address = lib.mkOption {type = lib.types.str;};});
          default = {};
          description = "Hosts shown on the Glance pages, keyed by host name.";
        };

        # OPTIONAL: Port to listen on (default: 3004)
        port = lib.mkOption {
          type = lib.types.port;
          default = 3004;
          description = "Port for Glance to listen on";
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
          example = "dashboard.example.com";
          description = "Domain name for nginx reverse proxy (optional)";
        };

        # OPTIONAL: Enable SSL/HTTPS with Let's Encrypt (default: false)
        # Only works if domain is set
        enableSSL = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable HTTPS with Let's Encrypt (requires domain)";
        };

        # OPTIONAL: Where to store Glance config (default: /var/lib/glance)
        dataDir = lib.mkOption {
          type = lib.types.path;
          default = "/var/lib/glance";
          example = "/data/glance";
          description = "Directory for Glance configuration";
        };

        # OPTIONAL: Glance package to use (default: pkgs.glance)
        package = lib.mkOption {
          type = lib.types.package;
          default = pkgs.glance;
          defaultText = lib.literalExpression "pkgs.glance";
          description = "The Glance package to use";
        };

        user = lib.mkOption {
          type = lib.types.str;
          default = "glance";
          description = "User to run Glance as";
        };

        group = lib.mkOption {
          type = lib.types.str;
          default = "glance";
          description = "Group to run Glance as";
        };

        # OPTIONAL: allow opting out of the mainUser group membership
        # without coupling to a specific external option name
        extraUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["alice"];
          description = "Extra users to add to the groups";
        };

        # OPTIONAL: Auto-open firewall ports (default: true)
        openFirewall = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Open firewall ports";
        };
        # OPTIONAL: sops-nix path to a KEY=value env file for Glance API secrets.
        # Glance supports ${ENV_VAR} substitution in glance.yml.
        # Example env file content (KEY=value, one per line):
        #   GLANCE_GITHUB_TOKEN=ghp_your_token_here
        #   GLANCE_WEATHER_API_KEY=your_openweather_key
        # Reference in _glance-pages.nix as ${GLANCE_GITHUB_TOKEN} etc.
        secretsEnvFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          example = "/run/secrets/GLANCE_ENV";
          description = ''
            Path to a sops-decrypted KEY=value env file for Glance widget API keys.
            Variables are available in glance.yml as ''${VAR_NAME}.
            When null, no extra environment variables are injected.
          '';
        };
      };
    };

    # ============================================================================
    # CONFIG - What happens when the service is enabled
    # ============================================================================
    config = lib.mkIf cfg.enable {
      # ----------------------------------------------------------------------------
      # DIRECTORY SETUP - Create necessary directories with proper permissions
      # ----------------------------------------------------------------------------
      systemd.tmpfiles.rules = [
        "d ${cfg.dataDir} 0770 ${cfg.user} ${cfg.group} -"
      ];

      # ----------------------------------------------------------------------------
      # USER SETUP - Create dedicated system user for Glance
      # ----------------------------------------------------------------------------
      users.users = lib.mkMerge (
        [
          {
            ${cfg.user} = {
              isSystemUser = true;
              group = cfg.group;
              home = cfg.dataDir;
              description = "Glance dashboard user";
            };
          }
        ]
        ++ (map (u: {${u} = {extraGroups = [cfg.group];};}) cfg.extraUsers)
      );

      users.groups.${cfg.group} = {};

      # ----------------------------------------------------------------------------
      # PERMISSIONS - fix ownership every boot, after dataDir is actually mounted
      # ----------------------------------------------------------------------------
      systemd.services.glance-permissions = snow.svc.mkDataDirPermissionsService {
        inherit pkgs;
        dataDir = cfg.dataDir;
        user = cfg.user;
        group = cfg.group;
        requiredBy = ["glance.service"];
      };

      # ----------------------------------------------------------------------------
      # GLANCE SERVICE - Configure the systemd service
      # ----------------------------------------------------------------------------
      systemd.services.glance = {
        description = "Glance Dashboard";
        wantedBy = ["multi-user.target"];
        after = ["network.target" "glance-permissions.service"];

        serviceConfig =
          snow.svc.mkServiceHardening {
            writablePaths = [cfg.dataDir];
          }
          // {
            Type = "simple";
            User = cfg.user;
            Group = cfg.group;
            WorkingDirectory = cfg.dataDir;
            ExecStart = "${cfg.package}/bin/glance";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStartSec = "60s";
            TimeoutStopSec = "30s";
          }
          // lib.optionalAttrs (cfg.secretsEnvFile != null) {
            EnvironmentFile = cfg.secretsEnvFile;
          };

        # Always regenerate glance.yml so the pages section stays in sync
        # with _glance-pages.nix on every rebuild.
        #
        # Strategy:
        #   1. Write the server block (port + bind address) directly as YAML
        #   2. Convert _glance-pages.nix → JSON → YAML via remarshal
        #   3. Append the pages YAML to the server block
        preStart = ''
          # ── 1. Write the server block ──────────────────────────────────────
          cat > ${cfg.dataDir}/glance.yml << 'SERVEREOF'
          server:
            port: ${toString cfg.port}
            host: "${cfg.listenAddress}"

          SERVEREOF

          # ── 2. Convert pages JSON → YAML ───────────────────────────────────
          ${pkgs.remarshal}/bin/remarshal \
            -i ${pagesJsonFile} \
            -o /tmp/glance-pages.yaml.tmp \
            -if json \
            -of yaml

          # ── 3. Append pages YAML to the server block ───────────────────────
          cat /tmp/glance-pages.yaml.tmp >> ${cfg.dataDir}/glance.yml
          rm -f /tmp/glance-pages.yaml.tmp

          chown ${cfg.user}:${cfg.group} ${cfg.dataDir}/glance.yml
          chmod 660 ${cfg.dataDir}/glance.yml
        '';
      };

      # ----------------------------------------------------------------------------
      # NGINX REVERSE PROXY - Only configured if domain is set
      # ----------------------------------------------------------------------------
      services.nginx.enable = lib.mkIf (cfg.domain != null) true;
      services.nginx.virtualHosts = snow.svc.mkNginxVirtualHost {
        inherit (cfg) domain listenAddress port enableSSL;
      };

      # ----------------------------------------------------------------------------
      # FIREWALL - Open necessary ports if requested
      # ----------------------------------------------------------------------------
      networking.firewall.allowedTCPPorts =
        lib.mkIf cfg.openFirewall
        (snow.svc.mkFirewallPorts {
          inherit (cfg) domain listenAddress;
          servicePort = cfg.port;
        });
    };
  };
}
