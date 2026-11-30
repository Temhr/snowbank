# snowbank
Reusable NixOS service modules (`services/<name>/`) and the shared helper library (`core/`).
Modules are exposed as `nixosModules.servc--<name>`; options live under `snow.services.<name>`.
Rules: no module may mention a specific fleet, read host metadata, or import secrets modules.
