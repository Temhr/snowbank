{self, ...}: let
  snow = self.lib.snow;
in {
  flake.nixosModules.servc--homepage = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.snow.services.homepage;

    # Import configurations from their respective nix files
    servicesConfig = import ./_internals/services.nix {
      allHosts = config.snow.services.homepage.hosts;
      hostMeta = {address = config.snow.services.homepage.selfAddress;};
      inherit config;
    };
    widgetsConfig = import ./_internals/widgets.nix {inherit config;};
    settingsConfig = import ./_internals/settings.nix {inherit config;};

    # Convert each to a JSON store path (remarshal converts to YAML at preStart)
    servicesJsonFile =
      builtins.toFile "services.json" (builtins.toJSON servicesConfig);
    widgetsJsonFile =
      builtins.toFile "widgets.json" (builtins.toJSON widgetsConfig);
    settingsJsonFile =
      builtins.toFile "settings.json" (builtins.toJSON settingsConfig);
  in {
    # ============================================================================
    # OPTIONS - Define what can be configured
    # ============================================================================
    options = {
      snow.services.homepage = {
        # REQUIRED: Enable the service
        enable = lib.mkEnableOption "Homepage service";

        hosts = lib.mkOption {
          type = lib.types.attrsOf (lib.types.submodule {options.address = lib.mkOption {type = lib.types.str;};});
          default = {};
          description = "All fleet hosts, keyed by host name.";
        };

        selfAddress = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1";
          description = "Address of the host this instance runs on.";
        };

        # OPTIONAL: Port to listen on (default: 3000)
        port = lib.mkOption {
          type = lib.types.port;
          default = 3000;
          description = "Port for Homepage to listen on";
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
          example = "home.example.com";
          description = "Domain name for nginx reverse proxy (optional)";
        };

        # OPTIONAL: Enable SSL/HTTPS with Let's Encrypt (default: false)
        # Only works if domain is set
        enableSSL = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable HTTPS with Let's Encrypt (requires domain)";
        };

        # OPTIONAL: Where to store Homepage config (default: /var/lib/homepage)
        dataDir = lib.mkOption {
          type = lib.types.path;
          default = "/var/lib/homepage";
          example = "/data/homepage";
          description = "Directory for Homepage configuration and data";
        };

        # OPTIONAL: Homepage package to use (default: pkgs.homepage-dashboard)
        package = lib.mkOption {
          type = lib.types.package;
          default = pkgs.homepage-dashboard;
          defaultText = lib.literalExpression "pkgs.homepage-dashboard";
          description = "The Homepage package to use";
        };

        # OPTIONAL: Allowed hostnames/IPs for host validation (default: ["*"] = all)
        allowedHosts = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = ["*"];
          example = ["localhost" "127.0.0.1" "home.example.com" "10.0.1.100"];
          description = "List of allowed hostnames/IPs (use [\"*\"] to allow all)";
        };

        # OPTIONAL: Auto-open firewall ports (default: true)
        openFirewall = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Open firewall ports for HTTP/HTTPS";
        };

        user = lib.mkOption {
          type = lib.types.str;
          default = "homepage";
          description = "User to run Homepage as";
        };

        group = lib.mkOption {
          type = lib.types.str;
          default = "homepage";
          description = "Group to run Homepage as";
        };

        # OPTIONAL: allow opting out of the mainUser group membership
        # without coupling to a specific external option name
        extraUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["alice"];
          description = "Extra users to add to the groups";
        };

        # OPTIONAL: sops-nix path to a KEY=value env file for Homepage widget API keys.
        # Homepage reads HOMEPAGE_VAR_* variables from the service environment and
        # substitutes them into service/widget YAML as {{HOMEPAGE_VAR_NAME}}.
        # Example env file:
        #   HOMEPAGE_VAR_GRAFANA_PASSWORD=your-grafana-admin-password
        #   HOMEPAGE_VAR_PROMETHEUS_PASSWORD=your-prometheus-password
        environmentFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          example = "/run/secrets/HOMEPAGE_ENV";
          description = ''
            Path to a sops-decrypted KEY=value env file injected into the Homepage
            service environment. Variables named HOMEPAGE_VAR_* are substituted
            into widget/service YAML as {{HOMEPAGE_VAR_NAME}}.
          '';
        };
      };
    };

    # ============================================================================
    # CONFIG - What happens when the service is enabled
    # ============================================================================
    config = lib.mkIf cfg.enable {
      # ----------------------------------------------------------------------------
      # USER SETUP
      # ----------------------------------------------------------------------------
      users.users = lib.mkMerge (
        [
          {
            ${cfg.user} = {
              isSystemUser = true;
              group = cfg.group;
              home = cfg.dataDir;
              extraGroups = ["users"];
            };
          }
        ]
        ++ (map (u: {${u} = {extraGroups = [cfg.group];};}) cfg.extraUsers)
      );

      users.groups.${cfg.group} = {};

      # ----------------------------------------------------------------------------
      # DIRECTORY SETUP
      # ----------------------------------------------------------------------------
      systemd.tmpfiles.rules = [
        "d ${cfg.dataDir} 0770 ${cfg.user} ${cfg.group} -"
      ];

      # ----------------------------------------------------------------------------
      # PERMISSIONS - fix ownership every boot, after dataDir is actually mounted
      # ----------------------------------------------------------------------------
      systemd.services.homepage-permissions = snow.svc.mkDataDirPermissionsService {
        inherit pkgs;
        dataDir = cfg.dataDir;
        user = cfg.user;
        group = cfg.group;
        requiredBy = ["homepage.service"];
      };

      # ----------------------------------------------------------------------------
      # HOMEPAGE SERVICE
      # ----------------------------------------------------------------------------
      systemd.services.homepage = {
        description = "Homepage Dashboard";
        wantedBy = ["multi-user.target"];
        after = ["network.target" "local-fs.target" "homepage-permissions.service"];

        environment = {
          HOMEPAGE_CONFIG_DIR = "${cfg.dataDir}/config";
          PORT = toString cfg.port;
          HOSTNAME = cfg.listenAddress;
          HOMEPAGE_ALLOWED_HOSTS = lib.concatStringsSep "," cfg.allowedHosts;
          # Homepage/Next.js writes a render/data cache somewhere. Point it at
          # a systemd-managed CacheDirectory (below) instead of letting it
          # fall back to an unmanaged, non-declarative /var/cache path that
          # nothing ever invalidates. This cache is purely disposable.
          NIXPKGS_HOMEPAGE_CACHE_DIR = "/var/cache/homepage";
        };

        preStart = let
          servicesTmp = "/tmp/homepage-services.yaml.tmp";
          widgetsTmp = "/tmp/homepage-widgets.yaml.tmp";
          settingsTmp = "/tmp/homepage-settings.yaml.tmp";
          # Records which package store path last populated the cache. If the
          # package has since changed (upgrade, override, etc.) — or we can't
          # prove it hasn't (first run) — the cache is wiped before Homepage
          # starts, so a new build can never serve HTML/manifests left over
          # from an old one.
          cachePkgMarker = "/var/cache/homepage/.package-path";
        in ''
          [ -d "${cfg.dataDir}/config" ] || mkdir -p "${cfg.dataDir}/config"
          chown ${cfg.user}:${cfg.group} ${cfg.dataDir}/config/
          chmod 0770 ${cfg.dataDir}/config/

          if [ ! -f "${cachePkgMarker}" ] || [ "$(cat "${cachePkgMarker}" 2>/dev/null)" != "${cfg.package}" ]; then
            echo "Homepage package changed (or cache marker missing) — clearing stale render cache"
            rm -rf /var/cache/homepage/*
            echo -n "${cfg.package}" > "${cachePkgMarker}"
          fi

          # services.yaml
          ${pkgs.remarshal}/bin/remarshal \
            -i ${servicesJsonFile} \
            -o ${servicesTmp} \
            -if json -of yaml
          cp -f ${servicesTmp} ${cfg.dataDir}/config/services.yaml
          chmod 664 ${cfg.dataDir}/config/services.yaml
          rm -f ${servicesTmp}

          # widgets.yaml
          ${pkgs.remarshal}/bin/remarshal \
            -i ${widgetsJsonFile} \
            -o ${widgetsTmp} \
            -if json -of yaml
          cp -f ${widgetsTmp} ${cfg.dataDir}/config/widgets.yaml
          chmod 664 ${cfg.dataDir}/config/widgets.yaml
          rm -f ${widgetsTmp}

          # settings.yaml
          ${pkgs.remarshal}/bin/remarshal \
            -i ${settingsJsonFile} \
            -o ${settingsTmp} \
            -if json -of yaml
          cp -f ${settingsTmp} ${cfg.dataDir}/config/settings.yaml
          chmod 664 ${cfg.dataDir}/config/settings.yaml
          rm -f ${settingsTmp}
        '';

        serviceConfig =
          snow.svc.mkServiceHardening {
            writablePaths = [cfg.dataDir];
            allowJIT = true;
          }
          // {
            Type = "simple";
            User = cfg.user;
            Group = cfg.group;
            ExecStart = "${cfg.package}/bin/homepage";
            Restart = "on-failure";
            RestartSec = "10s";

            # Owned, lifecycle-managed cache dir (created fresh with correct
            # perms on every start; content is cleared/invalidated in
            # preStart above whenever cfg.package changes). Declaring this
            # via CacheDirectory means systemd grants write access to it
            # even with ProtectSystem = "strict" below.
            CacheDirectory = "homepage";
            CacheDirectoryMode = "0770";

            ProtectSystem =
              if lib.hasPrefix "/home/" cfg.dataDir
              then "false"
              else "strict";
            ProtectHome =
              if lib.hasPrefix "/home/" cfg.dataDir
              then false
              else true;
          }
          // lib.optionalAttrs (cfg.environmentFile != null) {EnvironmentFile = cfg.environmentFile;};
      };

      # ----------------------------------------------------------------------------
      # NGINX REVERSE PROXY
      # ----------------------------------------------------------------------------
      services.nginx.enable = lib.mkIf (cfg.domain != null) true;
      services.nginx.virtualHosts = snow.svc.mkNginxVirtualHost {
        inherit (cfg) domain listenAddress port enableSSL;
      };

      # ----------------------------------------------------------------------------
      # FIREWALL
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
