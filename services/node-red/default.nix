# nixlab/modules/nixos/node-red.nix
{self, ...}: let
  snow = self.lib.snow;
in {
  flake.nixosModules.servc--node-red = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.snow.services.node-red;
  in {
    # ============================================================================
    # OPTIONS - Define what can be configured
    # ============================================================================
    options = {
      snow.services.node-red = {
        # REQUIRED: Enable the service
        enable = lib.mkEnableOption "Node-RED service";

        # OPTIONAL: Port to listen on (default: 1880)
        port = lib.mkOption {
          type = lib.types.port;
          default = 1880;
          description = "Port for Node-RED to listen on";
        };

        # OPTIONAL: IP to bind GUI to (default: 127.0.0.1 = localhost only)
        listenAddress = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1";
          description = "IP address for web GUI (use 0.0.0.0 for all interfaces)";
        };

        # OPTIONAL: Domain for nginx reverse proxy (default: null = no proxy)
        domain = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "nodered.example.com";
          description = "Domain name for nginx reverse proxy (optional)";
        };

        # OPTIONAL: Enable SSL/HTTPS with Let's Encrypt (default: false)
        # Only works if domain is set
        enableSSL = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable HTTPS with Let's Encrypt (requires domain)";
        };

        # OPTIONAL: Where to store Node-RED flows and data (default: /var/lib/node-red)
        dataDir = lib.mkOption {
          type = lib.types.path;
          default = "/var/lib/node-red";
          example = "/data/node-red";
          description = "Directory for Node-RED flows and configuration";
        };

        # OPTIONAL: Auto-open firewall ports (default: false)
        # Set to true if accessing from other devices
        openFirewall = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Open firewall ports";
        };

        user = lib.mkOption {
          type = lib.types.str;
          default = "node-red";
          description = "User to run Node-Red as";
        };

        group = lib.mkOption {
          type = lib.types.str;
          default = "node-red";
          description = "Group to run Node-Red as";
        };

        # OPTIONAL: allow opting out of the mainUser group membership
        # without coupling to a specific external option name
        extraUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          example = ["alice"];
          description = "Extra users to add to the groups";
        };

        # OPTIONAL: Path to credentials environment file
        credentialsEnvFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          example = "/run/node-red-credentials.env";
          description = ''
            Path to environment file containing NODE_RED_CREDENTIAL_SECRET.
            Set automatically by importing the nsops--node-red module.
            If null, Node-RED will generate its own credential secret.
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
        # Create data directory for Node-RED flows and configuration
        "d ${cfg.dataDir} 0770 ${cfg.user} ${cfg.group} -"
      ];

      # ----------------------------------------------------------------------------
      # USER SETUP - Create dedicated system user for Node-RED
      # ----------------------------------------------------------------------------
      users.users = lib.mkMerge (
        [
          {
            ${cfg.user} = {
              isSystemUser = true;
              group = cfg.group;
              home = cfg.dataDir;
              description = "Node-Red service user";
            };
          }
        ]
        ++ (map (u: {${u} = {extraGroups = [cfg.group];};}) cfg.extraUsers)
      );

      users.groups.${cfg.group} = {};

      # ----------------------------------------------------------------------------
      # PERMISSIONS - fix ownership every boot, after dataDir is actually mounted
      # ----------------------------------------------------------------------------
      systemd.services.node-red-permissions = snow.svc.mkDataDirPermissionsService {
        inherit pkgs;
        dataDir = cfg.dataDir;
        user = cfg.user;
        group = cfg.group;
        requiredBy = ["node-red.service"];
      };

      # ----------------------------------------------------------------------------
      # NODE-RED SERVICE - Configure the systemd service
      # ----------------------------------------------------------------------------
      systemd.services.node-red = {
        description = "Node-RED Flow-based Programming";
        # Start automatically on boot
        wantedBy = ["multi-user.target"];
        # Start after network is available and dataDir ownership is correct
        after = ["network.target" "node-red-permissions.service"];

        # Make Node.js available to the service
        path = with pkgs; [nodejs];

        # Add preStart to create settings.js with credential secret
        preStart = ''
              mkdir -p ${cfg.dataDir}

              cat > ${cfg.dataDir}/settings.js << 'SETTINGSEOF'
          module.exports = {
            uiPort: ${toString cfg.port},
            uiHost: "${cfg.listenAddress}",

            ${lib.optionalString (cfg.credentialsEnvFile != null) ''
            // Credential encryption from sops-nix
            credentialSecret: process.env.NODE_RED_CREDENTIAL_SECRET,
          ''}

            // Enable projects feature
            editorTheme: {
              projects: {
                enabled: true
              }
            },

            // Logging
            logging: {
              console: {
                level: "info",
                metrics: false,
                audit: false
              }
            }
          };
          SETTINGSEOF

              chown ${cfg.user}:${cfg.group} ${cfg.dataDir}/settings.js
              chmod 640 ${cfg.dataDir}/settings.js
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
            WorkingDirectory = cfg.dataDir;
            ExecStart = "${pkgs.nodePackages.node-red}/bin/node-red --userDir ${cfg.dataDir} --port ${toString cfg.port}";
            Restart = "on-failure";
            RestartSec = "10s";
          }
          // lib.optionalAttrs (cfg.credentialsEnvFile != null) {EnvironmentFile = cfg.credentialsEnvFile;};
      };

      # ----------------------------------------------------------------------------
      # NGINX REVERSE PROXY - Only configured if domain is set
      # ----------------------------------------------------------------------------
      # Enable nginx if domain is configured
      services.nginx.enable = lib.mkIf (cfg.domain != null) true;

      services.nginx.virtualHosts = snow.svc.mkNginxVirtualHost {
        inherit (cfg) domain listenAddress port enableSSL;
        extraConfig = ''
          proxy_read_timeout 300s;
        '';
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
/*
================================================================================
USAGE EXAMPLE
================================================================================

Minimal configuration (only required options):
----------------------------------------------
snow.services.node-red = {
  enable = true;  # REQUIRED
};


Full configuration (all options):
----------------------------------
snow.services.node-red = {
  enable = true;                # REQUIRED: Turn on the service
  port = 1880;                  # OPTIONAL: Default is 1880
  listenAddress = "0.0.0.0";          # OPTIONAL: Default is 127.0.0.1 (localhost only)
  dataDir = "/data/node-red";   # OPTIONAL: Default is /var/lib/node-red

  # OPTIONAL: Nginx reverse proxy
  domain = "nodered.example.com";  # Default is null (no proxy)
  enableSSL = true;                # Default is false
  openFirewall = true;             # Default is false
};


================================================================================
FIRST-TIME SETUP INSTRUCTIONS
================================================================================

Step 1: Apply your NixOS configuration
---------------------------------------
  sudo nixos-rebuild switch


Step 2: Access Node-RED editor
-------------------------------
Local access:     http://127.0.0.1:1880
Network access:   http://your-ip:1880
Domain access:    https://nodered.example.com (if configured)


Step 3: Secure the editor (IMPORTANT!)
---------------------------------------
By default, Node-RED has NO authentication. Anyone who can access the editor
can deploy flows and execute code on your server.

To add authentication, edit: /var/lib/node-red/settings.js

Find the "adminAuth" section and uncomment it, then set a password:

  1. Generate password hash:
    node-red admin hash-pw

  2. Edit settings.js and add:
    adminAuth: {
      type: "credentials",
      users: [{
        username: "admin",
        password: "$2b$08$...",  // Your generated hash
        permissions: "*"
      }]
    }

  3. Restart Node-RED:
    sudo systemctl restart node-red


================================================================================
WHAT GETS INSTALLED
================================================================================

This module automatically sets up:
- ✓ Node-RED application
- ✓ Node.js runtime
- ✓ Nginx reverse proxy (if domain is set)
- ✓ Automatic SSL certificates (if enableSSL = true)
- ✓ Firewall rules (if openFirewall = true)
- ✓ System user and directories


================================================================================
INSTALLING NODE-RED NODES
================================================================================

Node-RED uses npm packages called "nodes" to add functionality.

Install nodes via the Palette Manager (in Node-RED UI):
  1. Click menu (☰) → Manage palette
  2. Go to "Install" tab
  3. Search for nodes (e.g., "node-red-dashboard")
  4. Click Install

Or install manually:
  sudo -u node-red npm install --prefix /var/lib/node-red node-red-dashboard
  sudo systemctl restart node-red

Popular nodes to install:
  - node-red-dashboard           # Create web dashboards
  - node-red-contrib-home-assistant-websocket  # Home Assistant integration
  - node-red-contrib-telegrambot # Telegram bot
  - node-red-contrib-influxdb    # InfluxDB database
  - node-red-contrib-bigtimer    # Advanced scheduling


================================================================================
INTEGRATING WITH HOME ASSISTANT
================================================================================

To connect Node-RED with Home Assistant:

1. Install the Home Assistant node:
  Menu → Manage palette → Install → search "home-assistant-websocket"

2. In Home Assistant, create a Long-Lived Access Token:
  Profile → Security → Long-Lived Access Tokens → Create Token

3. In Node-RED, add a "server" node:
  - Base URL: http://your-home-assistant:8123
  - Access Token: [paste your token]


================================================================================
TROUBLESHOOTING
================================================================================

Check service status:
  sudo systemctl status node-red

View logs:
  sudo journalctl -u node-red -f

Check if port is open:
  sudo ss -tulpn | grep 1880

Access flows file directly:
  cat /var/lib/node-red/flows.json

Reset to defaults (WARNING: deletes all flows):
  sudo systemctl stop node-red
  sudo rm -rf /var/lib/node-red/*
  sudo systemctl start node-red
*/

