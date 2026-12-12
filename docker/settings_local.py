"""
entirius-zeno settings_local.py for the service under test.

Every environment must provide its own settings_local.py — this is zeno's.
It bridges compose env vars to Django settings; baked into the image at build
and refreshed on every dev-mode start. Change .env on the host, not this file.
"""

import re
import ssl as _ssl
import sys
from pathlib import Path

import dj_database_url
from celery.schedules import crontab
from decouple import Csv, config
from django.core.mail.backends.smtp import EmailBackend as _SmtpBackend

ENVIRONMENT = "development"

SECRET_KEY = config("SECRET_KEY", default="django-insecure-zeno-dev-only")
DEBUG = config("DEBUG", default=True, cast=bool)
# The OpenAPI schema and its UIs stay public here: the stack probes (stack-reload.sh, scripts/setup.py, smoke.sh, the
# Makefile) read them. The service serves them to staff only unless this is set (access delivery, plan 10b).
API_SCHEMA_PUBLIC = True
# No proxy in front of the service: per-IP throttles key on REMOTE_ADDR. Unset fails check --deploy (volkanos.E001).
DRF_NUM_PROXIES = 0
# The CMS e2e suite signs in once per test from one address: the default 30 logins a minute fails tests at random.
# Extends the service's dict (this file is star-imported into main.settings); anon/user keep DRF's defaults.
REST_FRAMEWORK = {
    **sys.modules["main.settings"].REST_FRAMEWORK,
    "DEFAULT_THROTTLE_RATES": {
        "anon": None,
        "user": None,
        "accounts_login_ip": "1000/min",
        # One storefront e2e run signs up about six accounts from one address: the default 10 an hour fails the
        # second run of the hour.
        "accounts_signup_ip": "200/hour",
        "accounts_password_reset_ip": "200/hour",
    },
}
ALLOWED_HOSTS = config("ALLOWED_HOSTS", default="localhost,127.0.0.1,service", cast=Csv())

# The recipe (recipes/<name>/ in zeno, mounted by compose) names the modules this stack enables; unset = shop.
RECIPE = config("RECIPE", default="") or "shop"


def _recipe_apps() -> list[str]:
    """App labels of the recipe's apps.txt, in file order; `#` starts a comment, blank lines are dropped."""
    path = Path(config("ZENO_RECIPES_DIR", default="/entirius/recipes")) / RECIPE / "apps.txt"
    lines = (line.partition("#")[0].strip() for line in path.read_text().splitlines())
    return [line for line in lines if line]


# Volkanos modules adopted in this environment (entirius-django-* app labels), in the order of the service's
# module registry: every module after the modules it requires.
LOCAL_APPS = _recipe_apps()


def _enabled(*apps: str) -> bool:
    return set(apps) <= set(LOCAL_APPS)


# Compose passes DATABASE_URL pointing at the db container — no default, fail-closed.
DATABASES = {"default": dj_database_url.parse(config("DATABASE_URL"))}

# Celery — module workers (QMS quantities, PIM thumbnails); hostnames = compose services.
REDIS_URL = config("REDIS_URL", default="redis://redis:6379")
CELERY_BROKER_URL = config("CELERY_BROKER_URL", default="amqp://guest:guest@rabbitmq:5672//")
CELERY_RESULT_BACKEND = REDIS_URL + "/2"

# Dev harness: browser frontends (storefront :3100, CMS :8180) call the API cross-origin.
CORS_ALLOW_ALL_ORIGINS = True

# Dev-only: allow the in-network `fixtures` host for supplier feed downloads
# (the SSRF guard rightly blocks private hosts in production).
SUPPLIER_BLOCK_PRIVATE_HOSTS = False
# Same escape hatch for django_atlas source feeds (its own url_guard).
ATLAS_BLOCK_PRIVATE_HOSTS = False

# Storefront search forgives typos (pg_trgm). The threshold is the module default, written out.
MATRIX_FUZZY_SEARCH = True
MATRIX_FUZZY_SEARCH_THRESHOLD = 0.35

# Lookup module (django_lookup): image embeddings from the in-network `embed` container
# (make embed). Model/dim mirror .env — the HalfVectorField dimension must match EMBED_DIM.
#
# `/embeddings_image`, NEVER `/embeddings`. Infinity exposes both, and the text route answers 200
# for an image data URL by embedding the *string* — every catalog photo shares the
# `data:image/jpeg;base64,` prefix, so they all collapse onto one vector and image blocking dies
# without a single error in the logs. Measured on this stack 2026-08-25: through `/embeddings` a
# black and a white square come back at cosine 1.0000 (identical), through `/embeddings_image` at
# 0.9264. `manage.py lookup_doctor` is the handshake that catches this.
LOOKUP_EMBEDDING = {
    "provider": "http",
    "url": "http://embed:7997/embeddings_image",
    "model": config("EMBED_MODEL", default="google/siglip-so400m-patch14-384"),
    "dim": config("EMBED_DIM", default=1152, cast=int),
    "timeout_s": 10,
}
LOOKUP_EMBED_ALLOWED_HOSTS = ["embed"]
LOOKUP_IMAGE_ENABLED = True
# Dev-only: atlas source images live on the in-network `fixtures` host, which django_lookup's own
# SSRF guard blocks by default (same escape hatch as ATLAS_BLOCK_PRIVATE_HOSTS above).
LOOKUP_BLOCK_PRIVATE_HOSTS = False
# kind -> provider module (plan 03). Each entry is imported lazily by django_lookup's registry,
# so a missing module only breaks that kind — the rest of the stack boots. A kind follows the recipe's apps.
LOOKUP_PROVIDERS: dict[str, str] = {}
if _enabled("django_lookup", "django_pim"):
    LOOKUP_PROVIDERS["pim_product"] = "django_pim.services.lookup_provider"
    if _enabled("django_atlas"):
        LOOKUP_PROVIDERS["atlas_source_product"] = "django_atlas.services.lookup_provider"

# Enrichment bus adapters (plan 06): target_module -> dotted module path, imported lazily by
# django_enrichment's registry. `atlas` serves the duplicate_in_pim acceptance queue (SpawnRule
# `atlas-duplicate-in-pim` -> proposal -> accepted link on SourceProduct.real_product).
ENRICHMENT_ADAPTERS: dict[str, str] = {}
if _enabled("django_enrichment", "django_atlas"):
    ENRICHMENT_ADAPTERS["atlas"] = "django_atlas.services.enrichment_adapter"
if _enabled("django_enrichment", "django_pim"):
    ENRICHMENT_ADAPTERS["pim"] = "django_pim.services.enrichment_adapter"
if _enabled("django_enrichment", "django_contentdb"):
    ENRICHMENT_ADAPTERS["contentdb"] = "django_contentdb.services.enrichment_adapter"

# The Słoik demo carries 18 months of simulated history: price history and pricefighter decisions outlive the default.
PRICE_HISTORY_RETENTION_DAYS = 730
PRICEFIGHTER_DECISION_RETENTION_DAYS = 730

# Leads platform — mail goes to the in-network GreenMail sandbox (make mail), never out.
# django_email resolves SMTP per channel; the global EMAIL_HOST is the fallback for every sender except
# django_communicator, which sends nothing without the channel's entry (`communicator.smtp` check).
# ZENO_CHANNELS: the channel idxs the harness configures per channel: the Słoik Chwil ones (demo `sloik-pl`, `sloik-eu`,
# `sloik-firmy`; hidden BDD channel `sloik-bdd`) and `default-europe`, kept for a package that still uses that idx.
# A package with another channel idx needs it added here.
ZENO_CHANNELS = ("default-europe", "sloik-pl", "sloik-eu", "sloik-firmy", "sloik-bdd")
EMAIL_HOST = "greenmail"
EMAIL_PORT = 3025
DEFAULT_FROM_EMAIL = "zeno@greenmail.test"
# OUTREACH_SMTP_* in .env point every channel at a real server (a "sandbox canary": the channels stay in sandbox
# mode, so every mail still goes to its sandbox mailbox). Unset = GreenMail, the BDD baseline.
_OUTREACH_SMTP = {
    "EMAIL_HOST": config("OUTREACH_SMTP_HOST", default="greenmail"),
    "EMAIL_PORT": config("OUTREACH_SMTP_PORT", default=3025, cast=int),
    "EMAIL_HOST_USER": config("OUTREACH_SMTP_USER", default="sandbox"),
    "EMAIL_HOST_PASSWORD": config("OUTREACH_SMTP_PASSWORD", default="sandbox"),
    "EMAIL_USE_SSL": config("OUTREACH_SMTP_USE_SSL", default=False, cast=bool),
    "EMAIL_USE_TLS": config("OUTREACH_SMTP_USE_TLS", default=False, cast=bool),
    "DEFAULT_FROM_EMAIL": config("OUTREACH_SMTP_FROM", default="outreach@greenmail.test"),
}
EMAIL_SMTP_CONFIGURATION_CHANNELS = {channel: dict(_OUTREACH_SMTP) for channel in ZENO_CHANNELS}


class GreenMailBackend(_SmtpBackend):
    """Communicator mailboxes always speak TLS; GreenMail offers it only on SMTPS (greenmail:3465) with a self-signed
    certificate. Verification is skipped for the `greenmail` host alone."""

    @property
    def ssl_context(self):
        if self.host != "greenmail":
            return super().ssl_context
        context = _ssl.create_default_context()
        context.check_hostname, context.verify_mode = False, _ssl.CERT_NONE
        return context


EMAIL_BACKEND = "main.settings_local.GreenMailBackend"
# A real server shares that entry with EVERY module on the channel (notifications, contact forms, accounts,
# checkout …) — the communicator's sandbox mode alone would not stop them. So with a real host, every recipient of
# every mail is rewritten to ZENO_MAIL_REDIRECT_TO at the transport; without it the service refuses to boot.
if _OUTREACH_SMTP["EMAIL_HOST"] != "greenmail":
    from django.core.exceptions import ImproperlyConfigured

    ZENO_MAIL_REDIRECT_TO = config("ZENO_MAIL_REDIRECT_TO", default="")
    if not ZENO_MAIL_REDIRECT_TO:
        raise ImproperlyConfigured("OUTREACH_SMTP_HOST is a real server: set ZENO_MAIL_REDIRECT_TO in .env")

    class RedirectAllBackend(GreenMailBackend):
        """Every recipient becomes ZENO_MAIL_REDIRECT_TO; the original ones travel in X-Zeno-Original-To."""

        def send_messages(self, email_messages):
            for message in email_messages:
                message.extra_headers["X-Zeno-Original-To"] = ", ".join(message.recipients())
                message.to, message.cc, message.bcc = [ZENO_MAIL_REDIRECT_TO], [], []
            return super().send_messages(email_messages)

    EMAIL_BACKEND = "main.settings_local.RedirectAllBackend"
# No COMMUNICATOR_IMAP_* settings: the communicator reads its Mailbox rows, which the test package's seed points at
# greenmail:3465 (SMTPS) / 3143 — one per salesperson (`manager`, `editor`), each with its own GreenMail login.
# The one-click unsubscribe link points at the service of this stack (SERVICE_PORT); empty = no link, no headers.
COMMUNICATOR_UNSUBSCRIBE_BASE_URL = config("COMMUNICATOR_UNSUBSCRIBE_BASE_URL", default="http://localhost:8100")
COMMUNICATOR_COMPLAINT_FEEDBACK = True
COMMUNICATOR_SUPPRESSION_SCOPE = "channel"
# Address verification (MX lookups) stays off: every BDD address is under `.test`.
COMMUNICATOR_VERIFY_ENABLED = False
# Every notifications sink in zeno is a sandbox (GreenMail, blank webhook), so live sends are allowed
# outside production here only.
NOTIFICATIONS_ALLOW_LIVE_SENDS = True

# Site audits read recorded PSI/URLScan answers from the in-network `fixtures` host
# (siteintel maps `{base}/{domain}.{strategy}.json` — no trailing slash).
SITEINTEL_PSI_BASE_URL = "http://fixtures:8000/fixtures/siteintel/psi"
SITEINTEL_URLSCAN_BASE_URL = "http://fixtures:8000/fixtures/siteintel/urlscan"
# Dev-only: same SSRF escape hatch as the lookup/atlas ones above, narrowed to `fixtures`.
SITEINTEL_BLOCK_PRIVATE_HOSTS = False
SITEINTEL_ALLOWED_HOSTS = ["fixtures"]

# AI toolbox outside zeno (make toolbox-check); compose passes these from .env. AI_TOOLBOX_ENABLED=0 switches
# the AI features off on purpose (munin reports the toolbox as `disabled`); unset keeps it enabled.
AI_TOOLBOX_ENABLED = config("AI_TOOLBOX_ENABLED", default=True, cast=bool)
AI_TOOLBOX_BASE_URL = config("AI_TOOLBOX_BASE_URL", default="http://host.docker.internal:8300")
AI_TOOLBOX_API_KEY = config("AI_TOOLBOX_API_KEY", default="")
AI_TOOLBOX_CHANNEL = config("AI_TOOLBOX_CHANNEL", default="zeno-test")
# Dev-only outage switch (django_utils.toolbox.outage): communicator `test/toolbox-outage/` fails every toolbox
# call as a refused connection — `@toolbox-down` BDD simulates an outage without stopping the toolbox.
AI_TOOLBOX_TEST_SWITCH = True

# Checkout's test gateway (provider `test_gateway`): counts as an online gateway, never calls a payment provider.
# Allowed only with this setting and a non-production ENVIRONMENT; the `@order-mail` online-payment scenarios use it.
CHECKOUT_TEST_GATEWAY = True
# The cart lists a gift rule it does not qualify for yet, with the amount missing: the storefront's "add X more to get a
# gift" hint (and its e2e) needs it; off by default in checkout.
SHOW_INVALID_GRATIS = True

# Leads platform: rotation, retention and form consent keys the funnel relies on.
LEADS_ROTATION_MAX = 2
LEADS_RETENTION_DAYS = 180
LEADS_FORM_CONSENT_KEYS = ["marketing_consent"]
# A queued CSV import is written by `service` and read by `worker`: the path is the `leads_import_tmp`
# volume mounted into both (docker-compose.yml and docker-compose.dev.yml).
LEADS_IMPORT_TMP_DIR = "/tmp/django_leads"

# Real cadence for the `beat` container (default file scheduler, no django-celery-beat).
# BDD drives the same tasks through the modules' test endpoints instead of waiting for beat.
CELERY_BEAT_SCHEDULE = {
    "communicator-send-due": {"task": "django_communicator.send_due", "schedule": 300},
    "communicator-poll-inbox": {"task": "django_communicator.poll_inbox", "schedule": 300},
    "communicator-schedule-follow-ups": {"task": "django_communicator.schedule_follow_ups", "schedule": 3600},
    # After a toolbox outage: transiently failed drafts / intel analyses retried once the toolbox answers.
    "communicator-retry-drafts": {"task": "django_communicator.retry_failed_drafts", "schedule": 600},
    # Sequences paused until a return date ("out of office", "not now") resume; addresses are checked again.
    "communicator-resume-paused": {"task": "django_communicator.resume_paused_sequences", "schedule": 3600},
    "communicator-reverify-addresses": {
        "task": "django_communicator.reverify_addresses",
        "schedule": crontab(hour=2, minute=30),
    },
    "siteintel-expire-audits": {"task": "django_siteintel.expire_audits", "schedule": crontab(hour=3, minute=0)},
    "siteintel-sweep-stuck": {"task": "django_siteintel.sweep_stuck_audits", "schedule": crontab(minute="*/10")},
    "leads-fail-stale-imports": {"task": "django_leads.fail_stale_import_batches", "schedule": 600},
    "leads-retry-analyses": {"task": "django_leads.retry_failed_analyses", "schedule": 600},
    "leads-anonymise-inactive": {"task": "django_leads.anonymise_inactive", "schedule": crontab(hour=4, minute=0)},
    "leads-rotate-unresponsive": {"task": "django_leads.rotate_unresponsive", "schedule": crontab(hour=5, minute=0)},
    "leads-draft-waiting": {"task": "django_leads.draft_waiting", "schedule": crontab(minute=1)},
    "notifications-escalate": {"task": "django_notifications.escalate", "schedule": 60},
    # Tasks: one bell notification to the owner when a task comes due.
    "todo-remind-due": {"task": "django_todo.remind_due", "schedule": 900},
    # Work queue: expired leases back to the queue, stalled work escalated, consumers restarted after a crash.
    "enrichment-reap": {"task": "enrichment.reap", "schedule": 60},
    # Back-in-stock alerts: the daily retention only. The restock check is NOT on the beat here: fired into the
    # wave scenario of @stock-alerts it sends the next wave early (2 of 4 re-runnable runs failed on 2026-11-28). The
    # suite and the storefront e2e run the check themselves; by hand: the task `django_stock_alerts.check`.
    "stock-alerts-retention": {"task": "django_stock_alerts.retention", "schedule": crontab(hour=3, minute=30)},
}
# An entry stays only when the app of its task is enabled. Most task names are `django_<x>.…`; the enrichment
# tasks are `enrichment.…`, so the prefixes that differ from their app are mapped explicitly.
_BEAT_TASK_APPS = {"enrichment": "django_enrichment"}
CELERY_BEAT_SCHEDULE = {
    name: entry
    for name, entry in CELERY_BEAT_SCHEDULE.items()
    if _enabled(_BEAT_TASK_APPS.get(prefix := entry["task"].split(".")[0], prefix))
}

# QMS strategy: the demo package channels are XRAY (CSV-driven quantities);
# without this the default (ZULU) runs the wrong chain and no catalog stock appears.
QMS_TYPE = "XRAY"

# django_matrix signal batching expects the django-redis client API on the default cache.
CACHES = {
    "default": {
        "BACKEND": "django_redis.cache.RedisCache",
        "LOCATION": REDIS_URL + "/1",
        "OPTIONS": {"CLIENT_CLASS": "django_redis.client.DefaultClient"},
        "KEY_PREFIX": "zeno",
    }
}

# Guard until the service release registers it itself: django_accounts customer views (@authenticate) call
# django.contrib.auth.authenticate(request), which only tries these backends. Without JWTAccessBackend the
# customer Bearer token is never read and customer/me, profile, addresses, wishlist, checkout are all 401.
# ModelBackend stays for the admin login.
AUTHENTICATION_BACKENDS = ["django.contrib.auth.backends.ModelBackend"]
if "django_accounts" in LOCAL_APPS:
    AUTHENTICATION_BACKENDS.insert(0, "django_accounts.backends.JWTAccessBackend")

# Access gate (django_access): enforce | observe | off; compose passes ACCESS_GATE_MODE from .env.
ACCESS_GATE_MODE = config("ACCESS_GATE_MODE", default="enforce")

# django_accounts signup (EMAIL_DOUBLE_OPTIN) builds the confirmation link from this; unset, every signup is a 500.
# The storefront (:3100) receives it at /user-handler?key=&uid= and activates the account.
NEW_ACCOUNT_REDIRECT_URL = config("NEW_ACCOUNT_REDIRECT_URL", default="http://localhost:3100/user-handler")
# The password reset mail (customer/password/reset/) links to this with ?key=; unset, every reset request is a 500.
# The storefront receives it at /reset-password and POSTs the new password to customer/password/reset/<key>/.
RESET_PASSWORD_REDIRECT_URL = config("RESET_PASSWORD_REDIRECT_URL", default="http://localhost:3100/reset-password")
# Staff (is_staff) get the CMS page instead; unset, their reset link would point at the storefront.
# The CMS (:8180) receives it at /password-reset?key=.
CMS_RESET_PASSWORD_REDIRECT_URL = config("CMS_RESET_PASSWORD_REDIRECT_URL", default="http://localhost:8180/password-reset")

# django_agreements starts the newsletter confirmation and unsubscribe links with this; unset, they point at :3000.
STOREFRONT_BASE_URL = config("STOREFRONT_BASE_URL", default="http://localhost:3100")
# The key a storefront sends to newsletter/subscribe/ (zeno dev-only value; compose passes it to the service and bakes
# it into the storefront). migrate imports it as an access token with the publishable scope agreements.subscribe
# (access_import_legacy_keys); without it a guest cannot subscribe.
if _enabled("django_agreements"):
    AGREEMENTS_API_KEY = config("AGREEMENTS_API_KEY", default="zeno-dev-only-newsletter-subscribe-key")

# django_email turns the product pictures of the e-mails into absolute links with this (the service's host port);
# unset, they go out without a picture.
EMAIL_MEDIA_BASE_URL = config("EMAIL_MEDIA_BASE_URL", default="http://localhost:8100/")

# Back-in-stock alerts (django_stock_alerts): the e-mail links point at the storefront. They use the storefront's
# `default` profile, whose addresses carry no country segment (the `pl` profile's carry `/pl/`), so the
# templates leave {country} out.
if _enabled("django_stock_alerts"):
    STOCK_ALERTS_PRODUCT_URL = {
        channel: f"{STOREFRONT_BASE_URL}/product/{{url_key}}?variant={{sku}}" for channel in ZENO_CHANNELS
    }
    STOCK_ALERTS_CANCEL_URL = {
        channel: f"{STOREFRONT_BASE_URL}/stock-alert/cancel?token={{token}}" for channel in ZENO_CHANNELS
    }
    # Two people per available piece and wave: a wave is testable with three requests and one piece.
    STOCK_ALERTS_WAVE_FACTOR = 2
    # The key a storefront sends to stock-alerts/v2/<channel>/subscriptions/ (zeno dev-only value; compose passes it to
    # the service and bakes it into the storefront). The seed stores it as an access token with the publishable scope
    # stock_alerts.subscribe: access imports only AGREEMENTS_API_KEY from settings.
    STOCK_ALERTS_API_KEY = config("STOCK_ALERTS_API_KEY", default="zeno-dev-only-stock-alerts-subscribe-key")

# Thumbnails of product and category pictures (pim-thumbs-generate, run by the seed); unset, the seed skips the step and
# the API's source_set carries only the original file. Square WebP 90% on white, the sizes of entirius-docker's
# settings_local (the test package README: 5 sizes, 160-1400 px).
THUMBS_CONFIG = [(size, size, "resize ratio, white", "webp", 90) for size in (160, 320, 768, 1024, 1400)]

# django_crypt Fernet key (zeno dev-only value).
CRYPT_SALT = config("CRYPT_SALT", default="rBMA89uk1jFlCu-Z-c_0z2rFENZwx83hRCbIw53eZOg=")

# Public OpenAPI specs (make schema): audience split, v2 filter, tag groups; used only through spectacular
# --custom-settings.
SCHEMA_AUTH_PATHS = ("/api/token/", "/api/token/refresh/")
SCHEMA_ADMIN_EXTRA_PREFIXES = ("/api/munin/v2/health/",)
# Development-only BDD routes (404 outside development): never published.
_SCHEMA_DEV_ROUTE = re.compile(r"^/api/[^/]+/v2/admin/\{channel_idx\}/test/")
_SCHEMA_CHANNEL = "{channel_idx}"
_SCHEMA_METHODS = ("get", "put", "post", "delete", "options", "head", "patch", "trace")
_SCHEMA_UNSORTED = "Unsorted"
# Group -> module slugs (the path segment after /api/), in display order.
SCHEMA_TAG_GROUPS: dict[str, tuple[str, ...]] = {
    "Authentication": ("token",),
    "Catalog": ("pim", "pricemanager", "qms", "matrix", "lookup", "enrichment"),
    "Content and Translation": ("contentdb", "faq", "pim-translator", "contentdb-translator"),
    "Checkout": ("checkout", "deliverypoints"),
    "Customers and Consents": ("accounts", "agreements"),
    "Suppliers and Market Data": ("suppliers", "atlas", "pricefighter"),
    "Leads and Forms": ("leads", "communicator", "todo", "siteintel", "contact-forms"),
    "Platform": ("access", "munin", "regional", "email", "notifications"),
}


def _schema_keeps(path: str) -> bool:
    versioned = path.startswith("/api/") and "/v2/" in path
    return (versioned or path in SCHEMA_AUTH_PATHS) and not _SCHEMA_DEV_ROUTE.match(path)


def _schema_public(endpoints: list[tuple]) -> list[tuple]:
    """v2 routes plus the token pair; a global GET goes when its channel-scoped twin exists (writes stay)."""
    kept = [endpoint for endpoint in endpoints if _schema_keeps(endpoint[0])]
    splits = (endpoint[0].partition(_SCHEMA_CHANNEL) for endpoint in kept)
    twins = {before.rstrip("/") + after for before, found, after in splits if found}
    return [endpoint for endpoint in kept if not (endpoint[2] == "GET" and endpoint[0] in twins)]


def _schema_is_admin(path: str) -> bool:
    return "/v2/admin/" in path or path.startswith(SCHEMA_ADMIN_EXTRA_PREFIXES) or path in SCHEMA_AUTH_PATHS


def schema_admin_endpoints(endpoints: list[tuple]) -> list[tuple]:
    return [endpoint for endpoint in _schema_public(endpoints) if _schema_is_admin(endpoint[0])]


def schema_storefront_endpoints(endpoints: list[tuple]) -> list[tuple]:
    return [endpoint for endpoint in _schema_public(endpoints) if not _schema_is_admin(endpoint[0])]


def _schema_groups_by_tag(result: dict) -> dict[str, set[str]]:
    """Tag -> the groups of the modules whose operations carry it."""
    module_group = {module: group for group, modules in SCHEMA_TAG_GROUPS.items() for module in modules}
    groups: dict[str, set[str]] = {}
    for path, item in result["paths"].items():
        group = module_group.get(path.split("/")[2], _SCHEMA_UNSORTED)
        operations = (operation for method, operation in item.items() if method in _SCHEMA_METHODS)
        for tag in (tag for operation in operations for tag in operation.get("tags", [])):
            groups.setdefault(tag, set()).add(group)
    return groups


def _schema_tag_groups(result: dict) -> dict:
    """Declare every used tag and group it; a tag over two groups or of an unmapped module is Unsorted."""
    tags: dict[str, list[str]] = {group: [] for group in (*SCHEMA_TAG_GROUPS, _SCHEMA_UNSORTED)}
    for tag, groups in sorted(_schema_groups_by_tag(result).items()):
        tags[next(iter(groups)) if len(groups) == 1 else _SCHEMA_UNSORTED].append(tag)
    result["tags"] = [{"name": tag} for names in tags.values() for tag in names]
    result["x-tagGroups"] = [{"name": group, "tags": names} for group, names in tags.items() if names]
    return result


def schema_postprocess(result: dict, generator: object, **kwargs: object) -> dict:
    """The service's own post-processing hooks first (read at call time), then the tag groups."""
    from django.conf import settings
    from django.utils.module_loading import import_string
    from drf_spectacular.settings import SPECTACULAR_DEFAULTS

    hooks = settings.SPECTACULAR_SETTINGS.get("POSTPROCESSING_HOOKS", SPECTACULAR_DEFAULTS["POSTPROCESSING_HOOKS"])
    for hook in hooks:
        hook = import_string(hook) if isinstance(hook, str) else hook
        result = hook(result=result, generator=generator, **kwargs)
    return _schema_tag_groups(result)


SCHEMA_ADMIN = {
    "SCHEMA_PATH_PREFIX": r"/api/",
    "PREPROCESSING_HOOKS": ["main.settings_local.schema_admin_endpoints"],
    "POSTPROCESSING_HOOKS": ["main.settings_local.schema_postprocess"],
    "TITLE": "Entirius Admin API",
    "DESCRIPTION": (
        "Admin REST API of the Entirius backend: the endpoints the admin CMS uses for catalog, content, checkout, "
        "customers, suppliers, leads and platform settings. Admin endpoints require a staff user: get a JWT pair "
        "from `POST /api/token/` and send `Authorization: Bearer <access>`. Guides: https://docs.entirius.com/api/"
    ),
}
SCHEMA_STOREFRONT = {
    "SCHEMA_PATH_PREFIX": r"/api/",
    "PREPROCESSING_HOOKS": ["main.settings_local.schema_storefront_endpoints"],
    "POSTPROCESSING_HOOKS": ["main.settings_local.schema_postprocess"],
    "TITLE": "Entirius Storefront API",
    "DESCRIPTION": (
        "Storefront REST API of the Entirius backend: catalog and search, cart and checkout, content, forms, consents "
        "and delivery points, scoped to a sales channel (`channel_idx` in the path). Authentication differs per "
        "endpoint: each operation lists the schemes it accepts, and https://docs.entirius.com/api/authentication/ "
        "explains them."
    ),
}
