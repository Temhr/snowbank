{
  description = "snowbank: reusable service modules and the shared helper library";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";

    hermes-agent.url = "github:NousResearch/hermes-agent/v2026.8.3";
  };

  outputs = inputs @ {flake-parts, ...}:
    flake-parts.lib.mkFlake {inherit inputs;} {
      systems = ["x86_64-linux"];
      imports = [
        (inputs.import-tree ./core)
        (inputs.import-tree ./services)
        (inputs.import-tree ./flake)
      ];
    };
}
