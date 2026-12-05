locals {
  # The ProxySQL switch rolls the wiki like a deploy, so it moves the generation too
  fastcgi_generation = 240 + (var.proxysql_enabled ? 1 : 0)
  # The generation whose fastcgi runs update.php as it starts, set with an image
  # that changes the schema; it lapses once the generation moves on
  schema_update_generation = 234

  # Caddy's route to the chart renderer, the same every generation
  chart_proxy_port = 8090
  # Where the http container of this generation takes MediaWiki's PURGEs
  purge_port = 8070 + local.fastcgi_generation % 2

  # Runs http_otter beside http, for femiwiki/caddy-mwcache#225
  mwcache_compare  = false
  otter_purge_port = 8072

  # To the OpenTelemetry Collector on the host, which ships them to Loki. Async,
  # so a container still starts while the Collector is down.
  log_opts = {
    "fluentd-address" = "127.0.0.1:24224"
    "fluentd-async"   = "true"
  }

  memcached_default_mib  = 64 # the -m default memcached has been running on
  memcached_observed_mib = 28 # buffers, hash table and stacks it allocates outside -m today

  memcached_item_mib     = local.memcached_default_mib * 3  # as far as the host's ~470 MiB spare goes
  memcached_overhead_mib = local.memcached_observed_mib * 2 # the hash table grows with the budget
  memcached_mib          = local.memcached_item_mib + local.memcached_overhead_mib

  # The image http, fastcgi and jobrunner all run. The femiwiki/docker-mediawiki
  # bump job rewrites it, together with fastcgi_generation.
  femiwiki_image = "ghcr.io/femiwiki/femiwiki:2026-12-05T07-16-202fd4a3"
}
