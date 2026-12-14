module "caddyfile" {
  source = "./caddyfile"
}

# What every http container runs with but its ports
locals {
  http_env = {
    FW_CRAWLER_AGENTS  = "(?i)(bot|spider|crawl|Claude-Web|meta-external)",
    FW_GOOGLE_CRAWLERS = join(" ", [for l in split("\n", file("../serving/google-crawlers.txt")) : l if trimspace(l) != "" && !startswith(l, "#")]),

    # Exempts loopback and Chrome on iOS from the image's default; see femiwiki#523
    FW_BOTLIKE             = "!remote_ip('127.0.0.0/8') && ((header_regexp('User-Agent', '(Chrome|Chromium|Edg|CriOS)/') && ((!header_regexp('Sec-Ch-Ua', '.') && !header_regexp('User-Agent', 'CriOS/')) || !header_regexp('Priority', '.') || header_regexp('Accept-Language', 'q=0\\\\.5'))) || !header_regexp('User-Agent', '(Mozilla/5\\\\.0|Opera)'))"
    FW_CRAWLER_EVENTS      = "10",
    FW_CRAWLER_LEAN_EVENTS = "3",
    FW_DYNAMIC_EVENTS      = "120",
    FW_EXPENSIVE_EVENTS    = "60",
    FW_EXPENSIVE_IP_EVENTS = "15",

    FW_CADDYFILE        = module.caddyfile.text,
    FW_ROBOTS_TXT       = file("../serving/robots.txt"),
    FW_DEAD_URLS        = join("\n", [for l in split("\n", file("../serving/dead-urls.txt")) : l if trimspace(l) != "" && !startswith(l, "#")]),
    AWS_REGION          = "ap-northeast-2",
    S3_USE_IAM_PROVIDER = "true",
    S3_HOST             = data.terraform_remote_state.aws.outputs.caddy_certs_s3_host,
    S3_BUCKET           = data.terraform_remote_state.aws.outputs.caddy_certs_bucket,
    S3_PREFIX           = "caddycerts",

    AWS_SHARED_CREDENTIALS_FILE = "${local.roles_anywhere_dir}/credentials",
    AWS_CONFIG_FILE             = "${local.roles_anywhere_dir}/credentials",
    AWS_EC2_METADATA_DISABLED   = "true",

    FW_RATE_LIMIT_S3_HOST   = data.terraform_remote_state.aws.outputs.rate_limit_s3_host,
    FW_RATE_LIMIT_S3_BUCKET = data.terraform_remote_state.aws.outputs.rate_limit_bucket,

    FW_CHART_PROXY_PORT    = local.chart_proxy_port,
    FW_CHART_RENDERER_HOST = trimsuffix(trimprefix(data.terraform_remote_state.aws.outputs.chart_renderer_url, "https://"), "/"),

    # Used only when Caddy cannot fetch CloudFront's ranges from AWS at start
    FW_TRUSTED_PROXIES = join(" ", split("\n", trimspace(file("../serving/cloudfront-origin-facing.txt")))),
  }
}

resource "docker_container" "http" {
  for_each = toset(local.app_hosts.containers)

  docker_host  = local.docker_hosts[each.key]
  name         = "http-${local.fastcgi_generation}"
  log_driver   = "fluentd"
  log_opts     = local.log_opts
  image        = local.femiwiki_image
  command      = ["caddy-run"]
  restart      = "always"
  init         = true
  network_mode = "host"
  memory       = 384
  memory_swap  = 768

  wait                  = true
  wait_timeout          = 120
  stop_signal           = "SIGTERM"
  destroy_grace_seconds = 30

  lifecycle {
    create_before_destroy = true
  }

  # caddy-run checks real pages at start, so it needs a warm fastcgi
  depends_on = [docker_container.fastcgi]

  healthcheck {
    test         = ["CMD-SHELL", "curl -sf http://127.0.0.1:$${FW_PROBE_PORT}/health-check"]
    interval     = "5s"
    timeout      = "3s"
    retries      = 7
    start_period = "1m0s"
  }

  env = [
    for k, v in merge(local.http_env, {
      FW_PROBE_PORT   = 8080 + local.fastcgi_generation % 2,
      FW_METRICS_PORT = 9180 + local.fastcgi_generation % 2,
      FW_PURGE_PORT   = local.purge_port,

      PHP_FPM_LISTEN        = 9000 + local.fastcgi_generation % 2,
      PHP_FPM_STATUS_LISTEN = 9200 + local.fastcgi_generation % 2,
    }) : "${k}=${v}"
  ]

  upload {
    file        = "${local.roles_anywhere_dir}/certificate.pem"
    content     = tls_locally_signed_cert.roles_anywhere["caddy"].cert_pem
    permissions = "0644"
  }

  upload {
    file        = "${local.roles_anywhere_dir}/private-key.pem"
    content     = tls_private_key.roles_anywhere["caddy"].private_key_pem
    permissions = "0600"
  }

  upload {
    file        = "${local.roles_anywhere_dir}/credentials"
    content     = "[default]\ncredential_process = ${local.caddy_aws_credentials}\n"
    permissions = "0644"
  }

  ulimit {
    hard = 65536
    name = "nofile"
    soft = 32768
  }

  labels {
    label = "autoheal"
    value = "true"
  }
}

# The otter side of the side-by-side run in femiwiki/caddy-mwcache#225: a second
# Caddy on :80 beside the live ristretto one, on ports of its own
resource "docker_container" "http_otter" {
  for_each = local.mwcache_compare ? toset(local.app_hosts.containers) : toset([])

  docker_host  = local.docker_hosts[each.key]
  name         = "http-otter"
  log_driver   = "fluentd"
  log_opts     = local.log_opts
  image        = local.femiwiki_image
  command      = ["caddy-run"]
  restart      = "always"
  init         = true
  network_mode = "host"
  memory       = 384
  memory_swap  = 768

  wait                  = true
  wait_timeout          = 60
  stop_signal           = "SIGTERM"
  destroy_grace_seconds = 30

  # Its ports and name stay, so it is replaced after the new http is up
  depends_on = [docker_container.fastcgi, docker_container.http]

  healthcheck {
    test         = ["CMD-SHELL", "curl -sf http://127.0.0.1:$${FW_PROBE_PORT}/health-check"]
    interval     = "5s"
    timeout      = "3s"
    retries      = 7
    start_period = "1m0s"
  }

  env = [
    for k, v in merge(local.http_env, {
      FW_PROBE_PORT   = 8082,
      FW_METRICS_PORT = 9182,
      FW_PURGE_PORT   = local.otter_purge_port,

      # The live generation's php-fpm, which it shares with that http
      PHP_FPM_LISTEN        = 9000 + local.fastcgi_generation % 2,
      PHP_FPM_STATUS_LISTEN = 9200 + local.fastcgi_generation % 2,

      FW_MWCACHE_BACKEND = "otter",
    }) : "${k}=${v}"
  ]

  upload {
    file        = "${local.roles_anywhere_dir}/certificate.pem"
    content     = tls_locally_signed_cert.roles_anywhere["caddy"].cert_pem
    permissions = "0644"
  }

  upload {
    file        = "${local.roles_anywhere_dir}/private-key.pem"
    content     = tls_private_key.roles_anywhere["caddy"].private_key_pem
    permissions = "0600"
  }

  upload {
    file        = "${local.roles_anywhere_dir}/credentials"
    content     = "[default]\ncredential_process = ${local.caddy_aws_credentials}\n"
    permissions = "0644"
  }

  ulimit {
    hard = 65536
    name = "nofile"
    soft = 32768
  }

  labels {
    label = "autoheal"
    value = "true"
  }
}

# The MediaWiki settings fastcgi and jobrunner share, since both run the same image
locals {
  mediawiki_env = {
    MEDIAWIKI_HOTFIX_SNIPPET = file("../serving/Hotfix.php")

    FW_JOB_TYPES_OFF_DEFAULT_QUEUE = ""
    FW_JOB_SLOW_TYPES              = ""

    # Enforce the Content-Security-Policy below; blocked loads log on the csp channel.
    # femiwiki#680
    FW_CSP_ENFORCE = "1"

    # Script hosts of the Content-Security-Policy. See femiwiki#680.
    FW_CSP_SCRIPT_SRC = join(",", [
      "*.googletagmanager.com",       # The Google tag from PageViewInfoGA
      "cdn.jsdelivr.net",             # WidgetBot's crate for the discord-widget gadget
      "www.gstatic.com",              # 위젯:구글 통계 and 위젯:인기있는 문서
      "cse.google.com",               # GoogleSiteSearch on 특수:검색
      "www.google.com",               # GoogleSiteSearch's element scripts and reCAPTCHA
      "partner.googleadservices.com", # Ads GoogleSiteSearch loads with its results
      "ep2.adtrafficquality.google",  # The same ads' traffic check
      "hcaptcha.com",                 # hCaptcha when the editor loads it after the page
      "*.hcaptcha.com",               # The same
    ])

    # Hosts for connections, frames, fonts and the rest; scripts have their own list, images *.
    # Add a host here before a feature starts loading from it. femiwiki#680
    FW_CSP_DEFAULT_SRC = join(",", [
      "*.google-analytics.com",    # Hits the Google tag sends
      "*.analytics.google.com",    # The same, on GA4's newer endpoint
      "*.googletagmanager.com",    # The same, through the tag's own host
      "cse.google.com",            # GoogleSiteSearch's result frames
      "www.google.com",            # GoogleSiteSearch's styles and reCAPTCHA frames
      "www.gstatic.com",           # Google Charts styles for 위젯:구글 통계
      "docs.google.com",           # The same charts' data
      "hcaptcha.com",              # hCaptcha's frames and checks
      "*.hcaptcha.com",            # The same
      "syndicatedsearch.goog",     # Frames for the ads GoogleSiteSearch shows
      "*.adtrafficquality.google", # The same ads' traffic check frames and hits
      "e.widgetbot.io",            # The discord-widget gadget's frame
      "www.youtube-nocookie.com",  # EmbedVideo's YouTube frames
      "www.youtube.com",           # The same, for older embeds
      "ko.wikipedia.org",          # Citoid's lookups from the visual editor
      "appdown.pstatic.net",       # Fonts the Naver app lets readers pick
      "fonts.gstatic.com",         # Google Fonts that browser extensions add for their own panels
    ])

    # MediaWiki globals LocalSettings applies after its defaults. See femiwiki#691.
    FW_SETTINGS = jsonencode({
      # Naver Search Advisor's public HTML tag key for femiwiki@naver.com
      wgNaverSiteVerificationKey = "8e17c8c264cfe03530591213361fe53c765056d3"
      wgParserCacheExpireTime    = 14 * 24 * 3600
    })

    WG_BOUNCE_HANDLER_INTERNAL_IPS = "10.20.0.0/16"
    # Each Caddy's own purge port, as :80 hands a PURGE to only one of them
    WG_CDN_SERVERS       = join(",", concat(["127.0.0.1:${local.purge_port}"], local.mwcache_compare ? ["127.0.0.1:${local.otter_purge_port}"] : []))
    WG_INTERNAL_SERVER   = "http://127.0.0.1:80"
    WG_MEMCACHED_SERVERS = "127.0.0.1:11211"
    # The C client. The pure-PHP one spends about 14% of a page's CPU on its
    # sockets (#1073); the pecl keys start cold under pecl/ (#1134)
    FW_MAIN_CACHE    = "memcached-pecl"
    FW_PARSER_CACHE  = "sqlite"
    FW_MESSAGE_CACHE = "memcached-pecl"

    WG_DB_SERVER          = var.proxysql_enabled ? "127.0.0.1:6033" : "${data.terraform_remote_state.aws.outputs.database_address}:3306"
    WG_DB_USER            = "mediawiki"
    WG_SESSION_DB_NAME    = "femiwiki_sessions"
    WG_H_CAPTCHA_SITE_KEY = "6cb24780-3282-490c-9b4e-83122cb04cda"

    SSM_SECRETS = "1"
    AWS_REGION  = "ap-northeast-2"

    FW_ROLES_ANYWHERE_TRUST_ANCHOR_ARN = data.terraform_remote_state.aws.outputs.roles_anywhere_trust_anchor_arn
    FW_ROLES_ANYWHERE_PROFILE_ARN      = data.terraform_remote_state.aws.outputs.roles_anywhere_profile_arn
    FW_ROLES_ANYWHERE_ROLE_ARN         = data.terraform_remote_state.aws.outputs.mediawiki_role_arn
    AWS_SHARED_CREDENTIALS_FILE        = "/run/aws/credentials"
    AWS_EC2_METADATA_DISABLED          = "true"

    # Through Caddy's retrying route to the Lambda; see serving/Caddyfile
    FW_CHART_RENDERER_URL = "http://127.0.0.1:${local.chart_proxy_port}/"
  }

  google_analytics_json = jsonencode({
    universe_domain    = "googleapis.com"
    type               = "external_account"
    audience           = data.terraform_remote_state.gcp.outputs.pageviewinfoga_audience
    subject_token_type = "urn:ietf:params:oauth:token-type:jwt"
    token_url          = "https://sts.googleapis.com/v1/token"
    credential_source = {
      file   = "/run/secrets/google-subject-token"
      format = { type = "text" }
    }
    service_account_impersonation_url = data.terraform_remote_state.gcp.outputs.pageviewinfoga_impersonation_url
  })
}

resource "docker_container" "fastcgi" {
  for_each = toset(local.app_hosts.containers)

  docker_host  = local.docker_hosts[each.key]
  name         = "fastcgi-${local.fastcgi_generation}"
  log_driver   = "fluentd"
  log_opts     = local.log_opts
  image        = local.femiwiki_image
  network_mode = "host"
  restart      = "always"
  init         = true
  memory       = 768
  memory_swap  = 1536

  wait                  = true
  wait_timeout          = 600
  stop_signal           = "SIGTERM"
  destroy_grace_seconds = 45

  lifecycle {
    create_before_destroy = true
  }

  env = [
    for k, v in merge(local.mediawiki_env, {
      PHP_FPM_LISTEN       = 9000 + local.fastcgi_generation % 2
      PHP_FPM_PROBE_LISTEN = 9100 + local.fastcgi_generation % 2

      PHP_FPM_EMERGENCY_RESTART_THRESHOLD = "5"
      PHP_FPM_EMERGENCY_RESTART_INTERVAL  = "1m"
      PHP_FPM_PROCESS_CONTROL_TIMEOUT     = "10s"
      PHP_FPM_REQUEST_TERMINATE_TIMEOUT   = "30"

      # Includes the interned buffer below. Each language the l10n cache loads
      # adds about 0.9 MB of script and 2 MB of strings; see docker-mediawiki#1294.
      PHP_OPCACHE_MEMORY_CONSUMPTION = "320"
      # 4000 rounded up to 7963 key slots and 5,170 scripts filled them; 10000 is
      # PHP's next size, 16229. Memory was never the ceiling. See femiwiki#587.
      PHP_OPCACHE_MAX_ACCELERATED_FILES   = "10000"
      PHP_OPCACHE_INTERNED_STRINGS_BUFFER = "96"
      # An image never changes its PHP files, so opcache need not stat them
      PHP_OPCACHE_VALIDATE_TIMESTAMPS = "0"

      PHP_FPM_PM_MAX_CHILDREN      = "16"
      PHP_FPM_PM_START_SERVERS     = "16" # max_children, so a new generation takes over at full size
      PHP_FPM_PM_MIN_SPARE_SERVERS = "8"  # php-fpm forks min_spare - idle a second at most; 1 meant one child a second
      PHP_FPM_PM_MAX_SPARE_SERVERS = "16" # max_children, so the start servers are not reaped before the swap
      PHP_FPM_PM_MAX_REQUESTS      = "200"

      # Special:Upload sends chunks as large as the upload limit, and the form fields
      # around a chunk need room on top (docker-mediawiki#2023)
      PHP_POST_MAX_SIZE       = "11M"
      PHP_UPLOAD_MAX_FILESIZE = "10M"

      MEDIAWIKI_SKIP_IMPORT_SITES = "1"
      MEDIAWIKI_SKIP_INSTALL      = "1"
      MEDIAWIKI_SKIP_CRON         = "1" # jobrunner runs the jobs
      MEDIAWIKI_SKIP_UPDATE       = local.fastcgi_generation == local.schema_update_generation ? "" : "1"

      FW_PROFILER = "excimer"
      # Every request is instrumented, so nothing slow can be missed, but only
      # the ones past the threshold are written. Excimer samples on a timer, so
      # the cost is the sampling rate and not the number of requests.
      FW_PROFILER_SAMPLING = "1"
      # A normal page is under a second, so 3 keeps the ordinary traffic out of
      # the directory
      FW_PROFILER_THRESHOLD = "3"
      # Kept profiles go to Grafana Cloud Profiles; the token is in SSM (femiwiki#614)
      FW_PROFILER_PYROSCOPE_URL  = "https://profiles-prod-019.grafana.net"
      FW_PROFILER_PYROSCOPE_USER = "1059321"

      # Used by fcgi-probe.php and databasez-probe.php
      FCGI_URL = "127.0.0.1:${9100 + local.fastcgi_generation % 2}"

    }) : "${k}=${v}"
  ]

  healthcheck {
    test         = ["CMD-SHELL", "test ! -e /tmp/warming && /usr/local/bin/php /srv/fcgi-check/fcgi-probe.php && /usr/local/bin/php /srv/fcgi-check/databasez-probe.php"]
    interval     = "10s"
    timeout      = "10s"
    retries      = 3
    start_period = "4m0s"
  }

  upload {
    file    = "/usr/local/etc/php-fpm.d/zzz-backlog.conf"
    content = "[www]\nlisten.backlog = 64\n"
  }

  upload {
    file    = "/etc/mediawiki/google-analytics.json"
    content = local.google_analytics_json
  }

  upload {
    file        = "${local.roles_anywhere_dir}/certificate.pem"
    content     = tls_locally_signed_cert.roles_anywhere["mediawiki"].cert_pem
    permissions = "0644"
  }

  upload {
    file        = "${local.roles_anywhere_dir}/private-key.pem"
    content     = tls_private_key.roles_anywhere["mediawiki"].private_key_pem
    permissions = "0600"
  }

  upload {
    file        = "/etc/mediawiki/smtp/username"
    content     = aws_iam_access_key.smtp.id
    permissions = "0600"
  }

  upload {
    file        = "/etc/mediawiki/smtp/password"
    content     = aws_iam_access_key.smtp.ses_smtp_password_v4
    permissions = "0600"
  }

  mounts {
    type      = "volume"
    target    = "/tmp/cache"
    read_only = false
  }

  mounts {
    type   = "volume"
    source = "mediawiki-sqlite-cache"
    target = "/var/cache/femiwiki"
  }

  ulimit {
    hard = 65536
    name = "nofile"
    soft = 32768
  }

  labels {
    label = "autoheal"
    value = "true"
  }

  # Turned off, the old generation leaves before ProxySQL does
  depends_on = [docker_container.proxysql]
}

# The job queue and scheduled maintenance, apart from page requests (femiwiki/docker-mediawiki#968)
resource "docker_container" "jobrunner" {
  for_each = toset([local.app_hosts.serving])

  docker_host  = local.docker_hosts[each.key]
  name         = "jobrunner"
  log_driver   = "fluentd"
  log_opts     = local.log_opts
  image        = local.femiwiki_image
  command      = ["jobrunner"]
  network_mode = "host"
  restart      = "always"
  init         = true
  # A batch of jobs peaked at 91 MiB; swap is room for publish-dump, never measured
  memory      = 256
  memory_swap = 512

  # It finishes the batch in progress, which stops within its 60 s --maxtime
  stop_signal           = "SIGTERM"
  destroy_grace_seconds = 90

  env = [for k, v in local.mediawiki_env : "${k}=${v}"]

  upload {
    file    = "/etc/mediawiki/google-analytics.json"
    content = local.google_analytics_json
  }

  upload {
    file        = "${local.roles_anywhere_dir}/certificate.pem"
    content     = tls_locally_signed_cert.roles_anywhere["mediawiki"].cert_pem
    permissions = "0644"
  }

  upload {
    file        = "${local.roles_anywhere_dir}/private-key.pem"
    content     = tls_private_key.roles_anywhere["mediawiki"].private_key_pem
    permissions = "0600"
  }

  upload {
    file        = "/etc/mediawiki/smtp/username"
    content     = aws_iam_access_key.smtp.id
    permissions = "0600"
  }

  upload {
    file        = "/etc/mediawiki/smtp/password"
    content     = aws_iam_access_key.smtp.ses_smtp_password_v4
    permissions = "0600"
  }

  mounts {
    type   = "volume"
    source = "mediawiki-sqlite-cache"
    target = "/var/cache/femiwiki"
  }

  ulimit {
    hard = 65536
    name = "nofile"
    soft = 32768
  }

  depends_on = [docker_container.proxysql]
}

# Parks the wiki's queries while the database replacement workflow promotes a
# replica, so no write fails. It runs only while the switch is on.
resource "docker_container" "proxysql" {
  for_each = var.proxysql_enabled ? toset(local.app_hosts.containers) : toset([])

  docker_host = local.docker_hosts[each.key]

  name         = "proxysql"
  log_driver   = "fluentd"
  log_opts     = local.log_opts
  image        = "proxysql/proxysql:3.0.11"
  network_mode = "host"
  restart      = "always"
  memory       = 128
  memory_swap  = 256

  # Read on every start, since the container keeps no database of its own
  upload {
    file = "/etc/proxysql.cnf"
    content = templatefile("proxysql.cnf.tftpl", {
      database_address   = data.terraform_remote_state.aws.outputs.database_address
      mediawiki_password = var.mediawiki_db_password
    })
  }

  ulimit {
    hard = 65536
    name = "nofile"
    soft = 32768
  }
}

resource "docker_container" "memcached" {
  for_each = toset(local.app_hosts.containers)

  docker_host  = local.docker_hosts[each.key]
  name         = "memcached"
  log_driver   = "fluentd"
  log_opts     = local.log_opts
  image        = "memcached:1.6.23-alpine"
  command      = ["memcached", "-m", tostring(local.memcached_item_mib)]
  network_mode = "host"
  restart      = "always"
  memory       = local.memcached_mib
  memory_swap  = local.memcached_mib

  labels {
    label = "autoheal"
    value = "true"
  }

  healthcheck {
    test     = terraform_data.memcached_healthcheck.input.test
    interval = terraform_data.memcached_healthcheck.input.interval
    timeout  = terraform_data.memcached_healthcheck.input.timeout
    retries  = terraform_data.memcached_healthcheck.input.retries
  }

  ulimit {
    hard = 65536
    name = "nofile"
    soft = 32768
  }

  lifecycle {
    replace_triggered_by = [terraform_data.memcached_healthcheck]
  }
}

# The provider plans a changed healthcheck as an in-place update that never reaches the container
resource "terraform_data" "memcached_healthcheck" {
  input = {
    test     = ["CMD-SHELL", "printf 'version\\r\\n' | nc -w 2 127.0.0.1 11211 | grep -q '^VERSION'"]
    interval = "30s"
    timeout  = "5s"
    retries  = 3
  }
}

resource "docker_container" "autoheal" {
  for_each = toset(local.app_hosts.containers)

  docker_host  = local.docker_hosts[each.key]
  name         = "autoheal"
  log_driver   = "fluentd"
  log_opts     = local.log_opts
  image        = "willfarrell/autoheal:1.1.0"
  network_mode = "none"
  restart      = "always"
  memory       = 64
  memory_swap  = 64
  env          = ["AUTOHEAL_CONTAINER_LABEL=autoheal"]

  mounts {
    type      = "bind"
    source    = "/etc/localtime"
    target    = "/etc/localtime"
    read_only = true
  }

  mounts {
    type      = "bind"
    source    = "/var/run/docker.sock"
    target    = "/var/run/docker.sock"
    read_only = false
  }

  ulimit {
    hard = 65536
    name = "nofile"
    soft = 32768
  }
}

# The read-only Docker API is an SSM association in aws now, so a new host has
# it before any apply. The running container is left to the association.
removed {
  from = docker_container.docker_api_readonly

  lifecycle {
    destroy = false
  }
}
