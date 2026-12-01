# Single source of truth for: which config option enables each service key,
# and which display group it belongs to. Both services.nix and settings.nix
# import this instead of maintaining their own copies.
{config}: {
  enabled = {
    "ollama-cpu" = config.snow.services.ollama.acceleration or null == "cpu";
    "ollama-gpu" = config.snow.services.ollama.acceleration or null == "cuda-p5000";
    "comfyui" = config.snow.services.comfyui.enable or false;
    "hermes" = config.snow.services.hermes.enable or false;
    "bookstack" = config.snow.services.bookstack.enable or false;
    "wikijs" = config.snow.services.wiki-js.enable or false;
    "zola" = config.snow.services.zola.enable or false;
    "alertmanager" = config.services.observability-alertmanager.enable or false;
    "grafana" = config.services.observability-grafana.enable or false;
    "ntfy" = config.services.observability-ntfy.enable or false;
    "prometheus" = config.services.observability-prometheus.enable or false;
    "loki" = config.services.observability-loki.enable or false;
    "home-assistant" = config.snow.services.home-assistant.enable or false;
    "node-red" = config.snow.services.node-red.enable or false;
    "syncthing" = config.snow.services.syncthing.enable or false;
    "glance" = config.snow.services.glance.enable or false;
  };

  groups = {
    "ollama-cpu" = "AI & Inference";
    "ollama-gpu" = "AI & Inference";
    "comfyui" = "AI & Inference";
    "hermes" = "AI & Inference";
    "bookstack" = "Knowledge & Docs";
    "wikijs" = "Knowledge & Docs";
    "zola" = "Knowledge & Docs";
    "alertmanager" = "Monitoring & Logs";
    "grafana" = "Monitoring & Logs";
    "ntfy" = "Monitoring & Logs";
    "prometheus" = "Monitoring & Logs";
    "loki" = "Monitoring & Logs";
    "home-assistant" = "Home & Automation";
    "node-red" = "Home & Automation";
    "syncthing" = "Sync and Storage";
    "glance" = "Social & Feeds";
  };

  # Ports for the services that have one; used by the observability stack to probe them.
  endpoints = {
    "comfyui" = {port = config.snow.services.comfyui.port or 8188;};
    "ollama-cpu" = {port = config.snow.services.ollama.ollamaPort or 11434;};
    "ollama-gpu" = {port = config.snow.services.ollama.ollamaPort or 11434;};
    "hermes" = {port = config.snow.services.hermes.dashboard.port or 9119;};
    "bookstack" = {port = config.snow.services.bookstack.port or 6875;};
    "wikijs" = {port = config.snow.services.wiki-js.port or 3001;};
    "zola" = {port = config.snow.services.zola.port or 3003;};
    "home-assistant" = {port = config.snow.services.home-assistant.port or 8123;};
    "node-red" = {port = config.snow.services.node-red.port or 1880;};
    "syncthing" = {port = config.snow.services.syncthing.guiPort or 8384;};
    "glance" = {port = config.snow.services.glance.port or 3004;};
  };
}
