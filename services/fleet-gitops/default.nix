# fleet-gitops: the three timers that keep a fleet of hosts in sync with a git repository.
#   upgrade : nixos-upgrade (system.autoUpgrade) from the flake in `repo`
#   update  : flake-update   (pulls, runs `nix flake update`, commits and pushes flake.lock)
#   pull    : periodic `git pull --rebase` of the local checkout
{self, ...}: {
  flake.nixosModules.servc--fleet-gitops = {config, lib, pkgs, ...}: let
    cfg = config.snow.services.fleet-gitops;
    inherit (lib) mkOption mkEnableOption types mkIf;

    sshEnv = lib.optionalString (cfg.sshKeyFile != null)
      ''GIT_SSH_COMMAND="${pkgs.openssh}/bin/ssh -i ${cfg.sshKeyFile} -o BatchMode=yes -o StrictHostKeyChecking=no" '';

    pullScript = pkgs.writeShellScript "fleetGitopsPull" ''
      set -e
      cd ${lib.escapeShellArg cfg.checkout} || exit 1
      ${sshEnv}${pkgs.git}/bin/git pull --rebase
    '';

    updateScript = pkgs.writeShellScript "flakeUpdate" ''
      set -e
      cd ${lib.escapeShellArg cfg.checkout} || exit 1
      ${lib.optionalString (cfg.remoteUrl != null) "${pkgs.git}/bin/git remote set-url origin ${cfg.remoteUrl}"}
      ${sshEnv}${pkgs.git}/bin/git pull --rebase
      ${pkgs.nix}/bin/nix flake update --flake ${lib.escapeShellArg cfg.checkout}
      if ! ${pkgs.git}/bin/git diff --quiet flake.lock; then
        ${pkgs.git}/bin/git add flake.lock
        ${pkgs.git}/bin/git commit -m "$(${pkgs.nettools}/bin/hostname) - update flake.lock - $(${pkgs.coreutils}/bin/date)"
        ${lib.optionalString cfg.update.push "${sshEnv}${pkgs.git}/bin/git push"}
      fi
    '';

    recoverScript = pkgs.writeShellScript "flakeUpdateRecover" ''
      set -eu
      # systemd sets MONITOR_* in units started through OnFailure=
      if [ "''${MONITOR_EXIT_STATUS:-}" != "1" ]; then
        echo "flake-update did not exit with status 1, not retrying"
        exit 0
      fi
      ${pkgs.coreutils}/bin/rm -rf -- "''${HOME:?}/.cache/nix"
      exec ${updateScript}
    '';
  in {
    options.snow.services.fleet-gitops = {
      enable = mkEnableOption "the fleet GitOps timers";
      pause = mkOption {
        type = types.bool;
        default = false;
        description = "Turn all three timers off (use on a canary checkout). Never needs mkForce.";
      };
      repo = mkOption {type = types.str; example = "github:owner/fleet"; description = "Flake reference used by the upgrade timer.";};
      channel = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Branch or tag appended to `repo`. null follows the default branch.";
      };
      user = mkOption {type = types.str; description = "User that runs the update and pull services.";};
      checkout = mkOption {type = types.str; description = "Path of the local git checkout.";};
      remoteUrl = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "If set, the update service runs `git remote set-url origin <this>` first.";
      };
      sshKeyFile = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Path to the private key used for git over ssh.";
      };

      upgrade = {
        enable = mkOption {type = types.bool; default = true;};
        operation = mkOption {type = types.enum ["switch" "boot"]; default = "switch";};
        schedule = mkOption {type = types.str; default = "02:00";};
        randomDelay = mkOption {type = types.str; default = "30m";};
        reboot = mkOption {type = types.bool; default = false;};
        flags = mkOption {type = types.listOf types.str; default = ["-L" "--no-write-lock-file"];};
      };

      update = {
        enable = mkOption {type = types.bool; default = true;};
        schedule = mkOption {type = types.str; default = "23:40";};
        randomDelay = mkOption {type = types.str; default = "1h";};
        push = mkOption {type = types.bool; default = false;};
      };

      pull = {
        enable = mkOption {type = types.bool; default = true;};
        bootDelay = mkOption {type = types.str; default = "1min";};
        interval = mkOption {type = types.str; default = "60min";};
        unitName = mkOption {type = types.str; default = "fleet-gitops-pull";};
        description = mkOption {type = types.str; default = "Periodic git pull";};
        timerDescription = mkOption {type = types.str; default = "Run git pull periodically";};
      };
    };

    config = mkIf (cfg.enable && !cfg.pause) {
      system.autoUpgrade = mkIf cfg.upgrade.enable {
        enable = true;
        inherit (cfg.upgrade) operation flags;
        flake = if cfg.channel == null then cfg.repo else "${cfg.repo}/${cfg.channel}";
        allowReboot = cfg.upgrade.reboot;
        randomizedDelaySec = cfg.upgrade.randomDelay;
        dates = cfg.upgrade.schedule;
      };

      systemd.timers.flake-update = mkIf cfg.update.enable {
        description = "Timer for flake auto-update";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = cfg.update.schedule;
          RandomizedDelaySec = cfg.update.randomDelay;
          Persistent = false;
          Unit = "flake-update.service";
        };
      };
      systemd.services.flake-update = mkIf cfg.update.enable {
        description = "Update flake and push to remote";
        after = ["sops-nix.service" "network-online.target"];
        wants = ["network-online.target"];
        onFailure = ["flake-update-recover.service"];
        serviceConfig = {
          ExecStart = "${updateScript}";
          Type = "oneshot";
          User = cfg.user;
          WorkingDirectory = cfg.checkout;
          Environment = "PATH=${lib.makeBinPath [pkgs.git pkgs.openssh pkgs.nix pkgs.nettools pkgs.coreutils]}";
          TimeoutStartSec = "5min";
          KillMode = "process";
        };
      };
      systemd.services.flake-update-recover = mkIf cfg.update.enable {
        description = "Clear the Nix cache and retry flake-update once";
        after = ["sops-nix.service" "network-online.target"];
        wants = ["network-online.target"];
        serviceConfig =
          config.systemd.services.flake-update.serviceConfig
          // {
            ExecStart = "${recoverScript}";
            # an empty cache means everything is fetched again
            TimeoutStartSec = "15min";
          };
      };

      systemd.timers.${cfg.pull.unitName} = mkIf cfg.pull.enable {
        description = cfg.pull.timerDescription;
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = cfg.pull.bootDelay;
          OnUnitActiveSec = cfg.pull.interval;
          Unit = "${cfg.pull.unitName}.service";
        };
      };
      systemd.services.${cfg.pull.unitName} = mkIf cfg.pull.enable {
        description = cfg.pull.description;
        after = ["sops-nix.service"];
        serviceConfig = {
          ExecStart = "${pullScript}";
          Type = "oneshot";
          User = cfg.user;
          WorkingDirectory = cfg.checkout;
          Environment = "PATH=${lib.makeBinPath [pkgs.git pkgs.openssh]}";
        };
      };
    };
  };
}
