# snowbank

Reusable **NixOS service modules** and the small helper library they share — built with **flake-parts**, where every file registers its own output. Each service is one self-contained directory with neutral defaults, an `enable` switch, and no knowledge of any particular fleet. It is the bottom layer of three repositories:

```
   nixlab  ───pins───►  snowstack  ───pins───►  snowbank  ───pins───►  nixpkgs
  (a fleet)              (stacks)            (services + helpers)
```

[snowstack](https://github.com/Temhr/snowstack) composes snowbank services into stacks; [nixlab](https://github.com/Temhr/nixlab) is the fleet that consumes both. **snowbank depends on nixpkgs only** (one documented exception, [below](#inputs)).

New here? [Architecture at a Glance](#architecture-at-a-glance) is the one-minute version; [Service Rules](#service-rules) is the contract every module obeys; [Adding a Service](#adding-a-service) is the recipe.

---

**Table of Contents**
- [Architecture at a Glance](#architecture-at-a-glance)
- [Service Catalogue](#service-catalogue)
- [Core Concepts](#core-concepts)
  - [Self-Registering Services](#self-registering-services)
  - [Service Rules](#service-rules)
  - [The Helper Library](#the-helper-library)
  - [Secrets Are Paths](#secrets-are-paths)
  - [Consumer Values Come From Policy](#consumer-values-come-from-policy)
- [Repository Layout](#repository-layout)
- [Inputs](#inputs)
- [Using snowbank](#using-snowbank)
- [Adding a Service](#adding-a-service)
- [Testing](#testing)
- [Releasing & Versioning](#releasing--versioning)
- [Known Exceptions & Roadmap](#known-exceptions--roadmap)

---

## Architecture at a Glance

```
 services/<name>/default.nix          core/                          flake/ci/harness.nix
 ───────────────────────────          ───────────────────            ──────────────────────────────
 flake.nixosModules.servc--<name>     flake.lib.snow.svc    ◄─ used  one check per service:
 options.snow.services.<name>.*       flake.lib.snow.keyed     by    a bare NixOS system that imports
 config = mkIf cfg.enable { … }       (+ <name>Rendered, …)    every  the module (service disabled) and
                                                               module must build with nothing from the
                                                               consumer present
```

Importing a module starts nothing; every service has an `enable`. A consumer imports `inputs.snowbank.nixosModules.servc--<name>` (or re-exports them all, see [Using snowbank](#using-snowbank)), sets `snow.services.<name>.*`, and supplies secrets as file paths.

---

## Service Catalogue

All options live under `snow.services.<name>`; the authoritative list is each module's `options` block (`nix eval .#nixosModules.servc--<name>` or read `services/<name>/default.nix`). Neutral defaults: data under `/var/lib/<name>`, loopback listen address, firewall closed, no pinned uid.

| Service | Module | What it is | Notes |
|---|---|---|---|
| `bookstack` | `servc--bookstack` | BookStack wiki/documentation | `appURL`, secrets via `secretsEnvFile` |
| `comfyui` | `servc--comfyui` (+ `servc--comfyui-extensions`, `servc--comfyui-models`) | ComfyUI image-generation UI | **`package` is required** when enabled (a derivation providing `share/comfyui`); extensions/models are companions of the same service |
| `glance` | `servc--glance` | Glance dashboard | `hosts` option (name → address) fills the pages |
| `hermes` | `servc--hermes` | Hermes agent + dashboard | wraps the upstream `hermes-agent` module (snowbank has that one extra input) |
| `home-assistant` | `servc--home-assistant` | Home Assistant | |
| `homepage` | `servc--homepage` | Homepage dashboard | `hosts`, `selfAddress`; carries its own copy of the service registry |
| `matrix` | `servc--matrix` | Matrix homeserver stack | several secrets paths |
| `node-red` | `servc--node-red` | Node-RED | |
| `ollama` | `servc--ollama` | Ollama + Open WebUI | `acceleration` (`cpu` or the CUDA label), `package` override, `webuiPort`/`ollamaPort` |
| `syncthing` | `servc--syncthing` | Syncthing | `guiPort`, `extraGroups` |
| `waydroid` | `servc--waydroid` | Waydroid Android container | |
| `wifi-hotspot` | `servc--wifi-hotspot` | access point | |
| `wiki-js` | `servc--wiki-js` | Wiki.js | |
| `zola` | `servc--zola` | Zola static site | |
| `fleet-gitops` | `servc--fleet-gitops` | the GitOps timers: `nixos-upgrade`, `flake-update`, a periodic `git pull` | `pause` turns all three off without `mkForce`; `repo`, `user`, `checkout`, `sshKeyFile`, schedules are options |
| `prometheus` | `servc--prometheus` | Prometheus + rules + exporters | `ruleGroups` (the consumer/stack supplies alert rules), `nodeExporterPort`, `maintenance.*` |
| `alertmanager` | `servc--alertmanager` | Alertmanager, routing, built-in ntfy receiver | `environmentFile` for secrets |
| `loki` | `servc--loki` | Loki log store + ruler | |
| `alloy` | `servc--alloy` | Grafana Alloy log shipper | |
| `grafana` | `servc--grafana` | Grafana, provisioned datasources, base + opt-in dashboards | `credentialsFile`, `secretKeyFile`, `extraDashboards` (names of bundled dashboards) |
| `ntfy` | `servc--ntfy` | ntfy push server | |
| `host-exporters` | `servc--host-exporters` | node and smartctl exporters | |
| `maintenance-log` | `servc--maintenance-log` | `maintenance-log` command, JSON-lines log, "last completed" metrics | `checklist` option (default empty) |
| `state-backup` | `servc--state-backup` | nightly consistent copy of listed SQLite/plain files | `unitName`, `description` keep a consumer's existing unit name |

Defaults worth knowing (observability services): Prometheus 9090, Alertmanager 9093, Grafana 3101, Loki 3100 (gRPC 9096), ntfy 2586, Alloy 12345, node exporter 9100, smartctl 9633, blackbox 9115. A consumer's fleet-wide ports are *policy*, not snowbank.

---

## Core Concepts

### Self-Registering Services

Every service file registers its own module, keyed by its own name; nothing is wired by path.

| Mechanism | How it works |
|---|---|
| **Discovery** | [import-tree](https://github.com/vic/import-tree) walks `core/`, `services/` and `flake/` and evaluates every `.nix` file **except paths with an `_`-prefixed segment** (so `_internals/`, `_test.nix` stay private). Adding a service needs no edit elsewhere |
| **Registration** | `flake.nixosModules.servc--<name> = …;` and, for shared values, `flake.lib.snow.<name> = …;` — `flake.lib` is a mergeable option (`core/options.nix`) |
| **Consumption** | other files and consumers use the registered name (`self.nixosModules.servc--x`, `self.lib.snow.svc`) |
| **Important** | flakes only see **git-tracked** files: `git add` new files before `nix` can evaluate them |

### Service Rules

A directory belongs in `services/` only if **all** of these hold:

1. **One namespace.** It declares `options.snow.services.<name>.*` and nothing else outside that namespace (beyond the user, group and units it owns). Companions of the same service (comfyui's extensions and models) may be separate files that share the namespace.
2. **No siblings.** It never sets an option of a *different* service and never imports another service module. Wiring several services together is a **stack's** job (snowstack), not a service's.
3. **No consumer.** The word `nixlab` (or any fleet name) never appears; no `config.nixlab.*`; no reads of `specialArgs` such as `allHosts`/`hostMeta` (take typed options instead); no assumption that the consumer's overlays or pinned nixpkgs variants exist (use `pkgs.*` stock names and `package` options).
4. **No secret manager.** Secrets are **file paths** in options (`secretsEnvFile`, `environmentFile`, `credentialsFile`, …); nothing references sops-nix or agenix. The consumer's repository wires the files.
5. **Neutral defaults.** Data under `/var/lib/<name>`, loopback bind, firewall closed, no pinned uid/gid, no `/data/...` paths. Fleet values (ports, paths, users) come from the consumer's policy.
6. **Hardened.** `serviceConfig` is built from `snow.svc.mkServiceHardening`; deviations use its named flags (`allowJIT`, `allowDevices`, `extraHardening`), never hand-rolled sandboxing.
7. **Escape hatches.** Anything a stack may need to inject is an option (`extra*` attrsets/lists, `ruleGroups`, `receivers`), so a stack never reaches into `systemd.services.*`.
8. **Gated.** All config sits under `lib.mkIf cfg.enable`; assertions are prefixed `[snow.services.<name>]`; every option has a description.
9. **`extraUsers`.** A service whose data other users must read exposes `extraUsers` (list of names) and adds them to its group; the consumer's policy supplies the main user.

A CI-style check for the rules: `grep -rniE 'nixlab|specialArgs|allHosts|hostMeta|config\.nixlab' services/` must print nothing (comments included).

### The Helper Library

`core/svc.nix` registers `flake.lib.snow.svc`; modules use `snow = self.lib.snow;` and `inherit (snow.svc) …`.

| Helper | Purpose |
|---|---|
| `mkServiceHardening { writablePaths; allowNetwork; allowUnixSockets; allowDevices; allowJIT; extraHardening; }` | the systemd sandbox set; returns an attrset to merge with `{ ExecStart = …; }` |
| `mkNginxVirtualHost` | a consistent reverse-proxy vhost (optional `domain`, SSL) |
| `mkFirewallPorts` | the TCP ports to open for a service (nothing when bound to loopback) |
| `mkSslAssertion` | assertion that SSL options are consistent |
| `mkDataDirPermissionsService` | oneshot that waits for a (possibly late) mount, then fixes ownership of `dataDir` |
| `mkWalSelfHeal` | quarantine a corrupt write-ahead log after a crash loop (cooldown, retention) |
| `keyed key module` | gives a module a stable identity so importing it twice is harmless |

Services that render config also publish pure values for CI and stacks: `lib.snow.alloyRendered`, `lokiRendered`, `prometheusRendered`, `prometheusMaintenanceAlerts`'s consumer-side counterpart, `grafanaDashboards`, `maintenanceLoggerScript`.

### Secrets Are Paths

```nix
snow.services.glance.secretsEnvFile = "/run/secrets/glance.env";   # a path; the file's content never enters the Nix store
```
How the file gets there (sops-nix, agenix, a hand-placed file) is the consumer's business.

### Consumer Values Come From Policy

A module ships with a neutral default; the consuming repository sets its own. Precedence, highest first: the host's plain assignment, then the consumer's policy (`lib.mkDefault`/`mkOverride 900`), then the module's default. Lists that must merge are assigned plainly (a priority-wrapped list *replaces*).

---

## Repository Layout

```
snowbank/
├── flake.nix                 # pure delegation to flake-parts + import-tree
├── flake.lock
├── core/
│   ├── options.nix           # declares flake.lib as a mergeable option
│   ├── svc.nix               # snow.svc helpers
│   └── keyed.nix             # snow.keyed
├── services/
│   └── <name>/
│       ├── default.nix       # options + config + flake.nixosModules.servc--<name>
│       ├── _internals/       # private helper files (never evaluated on their own)
│       └── README.md         # (optional) options, expected secrets, ports, state paths
├── flake/ci/harness.nix      # one check per service (see Testing)
├── docs/
│   ├── service-module-template.md
│   └── architecture/decisions/   # ADRs (e.g. the hermes-agent input)
└── CHANGELOG.md
```

---

## Inputs

`nixpkgs`, `flake-parts`, `import-tree`, and **`hermes-agent`** (the upstream flake that the `hermes` service wraps). The last is the single deliberate departure from "nixpkgs only"; it is pinned by tag and consumers make theirs `follows = "snowbank/hermes-agent"` so the lock holds one revision.

---

## Using snowbank

```nix
# consumer flake.nix
inputs.snowbank = {
  url = "github:Temhr/snowbank/<tag>";            # always a tag, never a branch
  inputs.nixpkgs.follows = "nixpkgs";
  inputs.flake-parts.follows = "flake-parts";
  inputs.import-tree.follows = "import-tree";
};
```
```nix
# a host
modules = [
  inputs.snowbank.nixosModules.servc--glance
  { snow.services.glance = { enable = true; secretsEnvFile = "/run/secrets/glance.env"; }; }
];
```
Consumers with many hosts re-export all services once (nixlab's `external/services.nix`):
```nix
{ inputs, lib, ... }: {
  flake.nixosModules = lib.filterAttrs (n: _: lib.hasPrefix "servc--" n) inputs.snowbank.nixosModules;
}
```
and set their fleet values in policy modules that assign `snow.services.<name>.*` only when the service module is present on that host (`lib.optionalAttrs (lib.hasAttrByPath ["snow" "services" "<name>"] options)`).

---

## Adding a Service

1. **Branch.** `git switch -c add-<name>`.
2. **Write `services/<name>/default.nix`** (template: `docs/service-module-template.md`):
   ```nix
   { self, ... }: let snow = self.lib.snow; in {
     flake.nixosModules.servc--<name> = { config, lib, pkgs, ... }:
     let
       cfg = config.snow.services.<name>;
       inherit (snow.svc) mkServiceHardening mkFirewallPorts;
     in {
       options.snow.services.<name> = {
         enable = lib.mkEnableOption "<name>";
         port = lib.mkOption { type = lib.types.port; default = 8080; description = "…"; };
         listenAddress = lib.mkOption { type = lib.types.str; default = "127.0.0.1"; description = "…"; };
         dataDir = lib.mkOption { type = lib.types.str; default = "/var/lib/<name>"; description = "…"; };
         openFirewall = lib.mkOption { type = lib.types.bool; default = false; description = "…"; };
         extraUsers = lib.mkOption { type = lib.types.listOf lib.types.str; default = []; description = "Users added to the service group."; };
         secretsEnvFile = lib.mkOption { type = lib.types.nullOr lib.types.path; default = null; description = "Environment file with secrets (a path)."; };
       };
       config = lib.mkIf cfg.enable {
         # users/groups, tmpfiles, systemd.services.<name> with serviceConfig = mkServiceHardening { … } // { … }
       };
     };
   }
   ```
3. **Register it in the harness.** In `flake/ci/harness.nix`, inside `groups = { … };` add `<name> = ["servc--<name>"];` (list companions too).
4. **Check.** `git add -A && nix build .#checks.x86_64-linux.harness-<name> --no-link`, then `grep -rniE 'nixlab|specialArgs|allHosts|hostMeta' services/<name>` (must print nothing).
5. **Document.** One line in the catalogue above; a CHANGELOG entry.
6. **Release.** Merge, tag the next version, push the tag (see below). The consumer then bumps its pin and adds policy values.

**Changing a service.** A refactor must leave every consumer's build unchanged (compare derivations). Renaming an option or module is breaking: say so in the CHANGELOG and bump the minor; aliases are not provided because a module that declares an option under an aliased path would conflict with it.

---

## Testing

`nix flake check` builds, for every entry in `groups`, a minimal NixOS system (no overlays, no `specialArgs`, no consumer modules) that imports the service module with the service **disabled**. It proves the module evaluates and builds standing alone, which is what catches leftover coupling (`nixlab` names, `specialArgs`, consumer overlays). A service that needs required options (such as comfyui's `package`) is only checked disabled.

```bash
nix build .#checks.x86_64-linux.harness-<name> --no-link    # one service
nix flake check                                             # all
nix fmt                                                     # alejandra
```

Consumers are the real integration test: before tagging a change that alters rendered units, build the consumer against your working copy (`--override-input snowbank path:…`) and compare derivations.

---

## Releasing & Versioning

- Semantic version **tags** (`vMAJOR.MINOR.PATCH`) on `main`. Pre-1.0: a minor release may break. Never move or reuse a tag; a bad release gets a new patch.
- The public interface is: exported module names, documented options, state paths, unit/user names. Changing a unit name or state path is breaking.
- Order across the repositories: **snowbank first**, then snowstack (bump its snowbank pin), then the fleet.
- `CHANGELOG.md` lists additions, changes and removals per version.

Supported: `x86_64-linux`, `nixos-26.05`.

---

## Known Exceptions & Roadmap

- **`hermes-agent` input** — the only dependency beyond nixpkgs (see Inputs).
- **Hardware label in `ollama`** — `acceleration` still accepts a CUDA value named after the consumer's GPU; a neutral enum plus a `package` override is the planned cleanup.
- **Fleet-flavoured content inside `prometheus`** — the maintenance alert rules and exporter now live in the observability stack (snowstack) and reach Prometheus through `ruleGroups`; nothing fleet-specific should be added to the service.
- **Not yet built (add when a second consumer or stack needs it):** a claims mechanism (ports/paths/topic names must be unique across services, with errors naming both owners), a per-host service registry (`snow.registry`) replacing the two copies of the homepage registry, a shared dev-tools module for consumers, and a multi-tenant model for ntfy (several stacks sharing one server).
