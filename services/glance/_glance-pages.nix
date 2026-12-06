# _glance-pages.nix
# Glance pages and widget configuration.
# Docs: https://github.com/glanceapp/glance/blob/main/docs/configuration.md
#
# This file returns a list of pages. Each page has a name and a list of
# columns. Each column has a size ("small" | "full" | "large") and a list
# of widgets. The structure maps 1-to-1 onto glance.yml — it is converted
# to YAML and appended to the server block by glance.nix.
{allHosts}: [
  {
    # ──────────────────────────────────────────────
    # PAGE: Home
    # ──────────────────────────────────────────────
    name = "Home";
    columns = [
      {
        # ── Left column ──────────
        size = "small";
        widgets = [
          {
            type = "monitor";
            cache = "1m";
            title = "Homepage";
            sites = [
              {
                title = "nixace services";
                url = "http://${allHosts.nixace.address}:3000/";
                icon = "si:homepage";
              }
              {
                title = "nixnas1 services";
                url = "http://${allHosts.nixnas1.address}:3000/";
                icon = "si:homepage";
              }
              {
                title = "nixnas2 services";
                url = "http://${allHosts.nixnas2.address}:3000/";
                icon = "si:homepage";
              }
              {
                title = "nixsun services";
                url = "http://${allHosts.nixsun.address}:3000/";
                icon = "si:homepage";
              }
              {
                title = "nixtop services";
                url = "http://${allHosts.nixtop.address}:3000/";
                icon = "si:homepage";
              }
              {
                title = "nixvat services";
                url = "http://${allHosts.nixvat.address}:3000/";
                icon = "si:homepage";
              }
              {
                title = "nixzen services";
                url = "http://${allHosts.nixzen.address}:3000/";
                icon = "si:homepage";
              }
            ];
          }
        ];
      }
      {
        # ── Main column ──────────────
        size = "full";
        widgets = [
          {
            type = "rss";
            limit = 50;
            "collapse-after" = 4;
            cache = "3h";
            feeds = [
              {
                url = "https://feather.onl/feeds/all";
                title = "Wing's stuff";
              }
              {
                url = "https://chriswere.wales/rss.xml";
                title = "Chris Were's stuff";
              }
              {
                url = "https://friendo.monster/rss.xml";
                title = "Drew's blog";
              }
              {
                url = "https://subdermalcassetteloader.com/rss.xml";
                title = "Subdermal's blog";
              }
              {
                url = "https://blog.thefrenchghosty.me/index.xml";
                title = "The French Ghosty's blog";
              }
            ];
          }
          {
            type = "rss";
            limit = 50;
            "collapse-after" = 4;
            cache = "3h";
            feeds = [
              {
                url = "https://frontrowcrew.com/geeknights/podcast-rss/";
                title = "GeekNights (podcast)";
              }
              {
                url = "https://freebooters.uk/rss.xml";
                title = "Freebooters (podcast)";
              }
              {
                url = "https://video.thepolarbear.co.uk/feeds/videos.xml?videoChannelId=2";
                title = "PolarBear TV";
              }
              {
                url = "https://video.thepolarbear.co.uk/feeds/videos.xml?videoChannelId=6097";
                title = "Freebooters (Peertube)";
              }
              {
                url = "https://video.fedihost.co/feeds/videos.xml?videoChannelId=8";
                title = "FediHost Podcast (Peertube)";
              }
              {
                url = "https://video.canadiancivil.com/feeds/videos.xml?videoChannelId=1378";
                title = "Canadian Civil (Peertube)";
              }
              {
                url = "https://video.canadiancivil.com/feeds/videos.xml?videoChannelId=304";
                title = "Paige Saunders (Peertube)";
              }
            ];
          }
          {
            type = "rss";
            limit = 50;
            "collapse-after" = 30;
            cache = "3h";
            feeds = [
              #{
              #  url = "https://brennan.day/feed.xml";
              #  title = "blog - Brennan Day";
              #}
              {
                url = "https://emilygorcenski.com/index.xml";
                title = "blog - Emily Gorcenski";
              }
              {
                url = "https://blog.ewancroft.uk/rss";
                title = "blog - Ewan Croft";
              }
              {
                url = "https://xeiaso.net/blog.rss";
                title = "blog - Xe Iaso";
              }
              {
                url = "https://fabionatali.com/rss.xml";
                title = "Guix - Fabio Natali";
              }
              {
                url = "https://coopi.neocities.org/feed.xml";
                title = "Guix - coopi's corner of the web!";
              }
              {
                url = "https://trop.in/feed/blog.xml";
                title = "Guix - Andrew Tropin's blog";
              }
              {
                url = "https://nixos.org/blog/announcements-rss.xml";
                title = "Nixos.org/blog/ announcements";
              }
              {
                url = "https://mane.quest/index.xml";
                title = "NixOS - The Lion's Den";
              }
              {
                url = "https://unmovedcentre.com/feed.xml";
                title = "NixOS - Unmoved Centre";
              }
              {
                url = "https://natkr.com/atom.xml";
                title = "NixOS - natkr's ramblings";
              }
              {
                url = "https://britter.dev/feed.xml";
                title = "NixOS - Reproducible Thoughts.";
              }
              {
                url = "https://fzakaria.com/feed.xml";
                title = "NixOS -  Farid Zakaria's Blog";
              }
              {
                url = "https://not-a-number.io/index.xml";
                title = "NixOS -  Not A Number - Pol Dellaiera";
              }
              {
                url = "https://luj.fr/feed.xml";
                title = "NixOS -  Julien Malka (aka Luj)'s Blog";
              }
              {
                url = "https://point.free/rss.xml";
                title = "NixOS -  point.free - Christina Sørensen (aka cafkafk)";
              }
            ];
          }
        ];
      }
      {
        # ── Right column ──────────
        size = "small";
        widgets = [
          {
            type = "clock";
            hour-format = "24h";
          }
          {
            type = "calendar";
          }
          {
            type = "rss";
            limit = 50;
            "collapse-after" = 30;
            cache = "3h";
            feeds = [
              {
                url = "https://bitbra.in/atom.xml";
                title = "Bit Brain (godot)";
              }
              {
                url = "https://selfh.st/rss/";
                title = "Selfh.st newsletter (Ethan Sholly)";
              }
            ];
          }
        ];
      }
    ];
  }
]
