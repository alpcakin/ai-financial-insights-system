<div align="center">

# AI-Powered Personalized Financial Insights and Alert System

Android app and FastAPI backend that collect financial news, analyze each story with several AI models and deliver it to the users whose portfolio, watchlist or topics it concerns.

![Python](https://img.shields.io/badge/Python-3.12-3776AB?logo=python&logoColor=white)
![FastAPI](https://img.shields.io/badge/FastAPI-009688?logo=fastapi&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-Android-02569B?logo=flutter&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-PostgreSQL%20%2B%20pgvector-3FCF8E?logo=supabase&logoColor=white)
![Firebase](https://img.shields.io/badge/Firebase-Cloud%20Messaging-FFCA28?logo=firebase&logoColor=black)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)

</div>

---

## What it does

The backend reads a fixed list of RSS feeds. When several outlets report the same event, it groups them into one story. Every enabled AI model analyzes the story for sentiment, importance level and impact on each asset. The Android app then shows each user only the stories that touch their portfolio, watchlist and followed topics, through the AI model that user picked.

| Feature | Description |
|---|---|
| Story grouping | Embeddings and a same-event judge merge reports from different outlets into one story. |
| Multi-model analysis | GPT, Gemini and Claude analyze every story with the same prompt and schema; each user picks whose analysis they read. |
| Personal feed | Portfolio, watchlist and followed topics decide what a user sees. Low-importance stories are shown only if the user turns them on. |
| Alerts | Push notifications for impact news and for unusual price moves (RiskMetrics volatility). |
| Manual mode | The user's own RSS feeds and API keys, in a workspace no one else sees. |
| Weekly report | A weekly summary of the user's portfolio and its news. |

---

## Architecture

```mermaid
flowchart TB
    APP["Flutter app (Android)"]
    API["FastAPI backend<br/>routers → services"]
    SCH["APScheduler<br/>news · volatility · report · cleanup"]
    RSS["RSS feeds"]
    DB[("Supabase<br/>PostgreSQL + pgvector")]
    AI["Analysis models<br/>GPT · Gemini · Claude"]
    SNAP["SubQ Snap<br/>same event · topics"]
    FCM["Firebase Cloud Messaging"]

    APP <-->|"REST + JWT"| API
    RSS --> SCH --> API
    API --> DB
    API --> AI
    API --> SNAP
    API --> FCM -->|push| APP
```

| Layer | Stack |
|---|---|
| **Mobile** | Flutter (Android), Riverpod. Layers: provider → repository → http |
| **Backend** | Python 3.12, FastAPI, in-process APScheduler. Layers: router → service → Supabase client |
| **Database** | Supabase (PostgreSQL), GIN indexes on array columns, pgvector for story matching |
| **AI** | OpenAI GPT (`gpt-6-luna`), Google Gemini (`gemini-3.5-flash-lite`), Anthropic Claude (`claude-haiku-5-5`); model names are set in `.env` |
| **Notifications** | Firebase Cloud Messaging |

---

## News pipeline

Every `NEWS_FETCH_INTERVAL_MINUTES` (the app runs it at 5) the backend runs one cycle (`backend/app/tasks/news_tasks.py`).

```mermaid
flowchart TD
    A["Fetch new RSS items"] --> B["Embed the article"]
    B --> C{"Similar story<br/>in the last 48 h?"}
    C -- no --> NEW["New story"]
    C -- yes --> D{"Snap: same event?"}
    D -- no --> NEW
    D -- yes --> DUP["Extra source of that story<br/>no new analysis or alert"]
    NEW --> E["Every model analyzes it"]
    NEW --> F["Snap matches topics"]
    E --> G["Shared validation"]
    G --> H[("article_analyses")]
    F --> H
    H --> I{"Importance?"}
    I -- "medium+" --> J["Feed + push alert"]
    I -- low --> K["Feed only, if enabled"]
```

<details>
<summary><b>Step details</b></summary>

1. **Fetch** (`news_service.py`): the feeds in `FEEDS` are read with conditional requests, so an unchanged feed costs a 304. Items older than 24 hours, sponsored items and non-web links are dropped; URLs are normalized so the same article reached through two feeds is seen once.
2. **Group** (`dedup_service.py`): each new article is embedded and compared with the first article ("lead") of every stored story, and with stories started earlier in the same cycle. All leads at or above `DEDUP_CANDIDATE_THRESHOLD` (0.50) within `DEDUP_WINDOW_HOURS` (48) go to SubQ Snap (`subq-snap-1.3`, key in `SUBQ_API_KEY`). Each candidate is a separate request that returns the probability of the same event; the highest one at or above `DEDUP_MATCH_PROBABILITY` (0.940) joins the story, and a failed request counts as "not the same". Similarity alone never joins a story: recurring reports such as daily roundups read almost the same from one day to the next. Users' own API keys are never used here; manual mode can only turn this step on or off.
3. **Analyze**: a new story is analyzed once by every provider. Reports of it that arrived in the same cycle go into the same prompt. Reports that arrive later are attached as extra sources: no new analysis, no new notification. At the same time SubQ Snap decides which categories and followed topics the story relates to.
4. **Distribute**: stories rated medium or above reach users through their portfolio, watchlist and followed topics. Stories rated low are stored and reach only users who chose to see low stories (`feed_level`, "Show in feed" in the app); they never raise an alert.

The feed returns every outlet that reported a story (`sources`), and `GET /feed/sources` lists the feeds for the app's News Sources screen.

Once a day, feed entries and alerts older than `RETENTION_DAYS` (30) are deleted, together with stories no feed entry points to any more (`purge_old_data`).

</details>

---

## AI providers

Analysis is centralized: one prompt, one JSON schema and one validation routine, shared by every provider (`backend/app/services/ai_service.py`). A provider only implements the transport call (`backend/app/services/ai/`).

```mermaid
flowchart LR
    P["Shared prompt + schema"] --> O["OpenAI transport"]
    P --> G["Gemini transport"]
    P --> C["Claude transport"]
    O & G & C --> V["Shared validation"]
    V --> T[("article_analyses")]
    T --> U{"User's chosen model<br/>has a result?"}
    U -- yes --> F1["Feed shows that model"]
    U -- no --> F2["Default model, flagged as fallback"]
```

- A provider is enabled when its API key is set in `.env`. `DEFAULT_AI_PROVIDER` names the one used for new accounts and as the fallback.
- Every result is stored in `article_analyses` with the raw response, latency, prompt version and token counts, so providers can be compared on the same articles (`GET /feed/{article_id}/analyses`).
- Users pick a provider in the profile screen (`PATCH /users/me` with `ai_provider`; `GET /users/ai-providers` lists the options). Every article card and alert shows a badge naming the model that analyzed it.
- Each request has a timeout of `AI_REQUEST_TIMEOUT_SECONDS` (60), so a provider that hangs cannot stall the news cycle.

**Adding a provider:** subclass `AIProvider` with a `complete(system_prompt, user_prompt)` method, register it in `build_registry`, and add its display name to `DISPLAY_NAMES`.

---

## Two modes

```mermaid
flowchart LR
    subgraph PKG["Package mode"]
        direction TB
        P1["App's RSS feeds"] --> P2["System keys"]
        P2 --> P3["Shared articles<br/>owner_id = NULL"]
        P3 --> P4["All users"]
    end
    subgraph MAN["Manual mode"]
        direction TB
        M1["User's own RSS feeds"] --> M2["User's own keys"]
        M2 --> M3["Private articles<br/>owner_id = user"]
        M3 --> M4["Only that user"]
    end
```

| | Package mode | Manual mode |
|---|---|---|
| **Sources** | Fixed list of app feeds | Up to 20 RSS/Atom addresses, optionally plus the app's feeds |
| **Analysis keys** | System keys, each story analyzed once and shared | The user's own keys, used only on the user's stories |
| **Models** | GPT, Gemini, Claude | OpenAI, Gemini, Claude or any OpenAI-compatible https address |
| **Same-event grouping** | Always on | Off by default; same frozen system, only within the user's articles |
| **Topic matching** | SubQ Snap | SubQ Snap, or one of the user's own models |
| **Who sees it** | Every user | Only that user |

Portfolio, watchlist and topics are shared by both modes.

<details>
<summary><b>Manual mode details</b></summary>

Endpoints are under `/manual/*`; the cycle is `backend/app/tasks/manual_tasks.py`.

- **Sources:** each address is checked when added and read at its own interval (at least 1 minute, which needs `MANUAL_CHECK_INTERVAL_MINUTES=1`; the app's own feeds keep at least 5 minutes, because this server also reads them for the package). One URL is fetched once however many users follow it. What a feed holds when it is added or switched back on counts as seen; only what arrives later is analyzed.
- **The app's feeds:** one switch (`follow_package_feeds` in `/manual/settings`) adds the package's feeds as the user's sources (`user_sources.from_package`), read every 5 minutes with the user's own models. It points at `FEEDS` rather than copying it: every backend start adds feeds the app gained and drops the ones it lost. These rows do not count towards the 20 and cannot be changed one by one; a feed the user had already added stays theirs.
- **Models:** adding one makes one test call that has to pass the shared validation. Every working model analyzes every new story with the shared prompt; the feed and alerts use the one the user picked, and fall back only among their own models, flagged.
- **Grouping:** turning it on runs the same frozen system as the package (system keys, embedding and Snap), comparing only within the user's own articles. If it cannot run, the user's articles wait for the next fetch instead of being analyzed one by one.
- **Failures:** a rejected key or an empty account stops that model until the user tries it again, with a notification; with no working model left, fetching stops. Rate limits and outages wait for the next fetch. A story every model failed on alone appears marked "Analysis failed".
- **Isolation:** `articles.owner_id` is NULL for the package and the owner otherwise. The seen check, candidate search, distribution and `asset_news` all stay inside one workspace, and deleting the account removes the workspace.
- **Security:** user-supplied addresses go through `core/safe_http.py`: http(s) only, no credentials, every request and redirect resolves the host, refuses non-public addresses and connects to the address it checked, with size and time limits. Keys are encrypted with `USER_KEY_ENCRYPTION_KEY` (`core/key_vault.py`), are never returned (only the last 4 characters), and only the error type and status of a user model are logged.

To run it, set `USER_KEY_ENCRYPTION_KEY` and `MANUAL_CHECK_INTERVAL_MINUTES` (see `.env.example`), and serve the backend over HTTPS before anyone enters a real key: the app warns when its connection is not encrypted. Back up the encryption key outside the database; if it is lost, users have to enter their keys again.

</details>

---

## Topics

Categories are not in the analysis prompt. For every new story, SubQ Snap answers one yes/no question per topic: *"Is this news article related to the topic ...?"*, with no further definition. How wide a topic is comes from its name ("New York" against "New York elections").

```mermaid
flowchart LR
    S["New story"] --> R1["Request 1:<br/>33 fixed categories<br/>+ sentinel question"]
    S --> R2["Request 2..n:<br/>topics users follow<br/>+ sentinel question"]
    R1 & R2 --> T{"p ≥ 0.5?"}
    T -- yes --> M["Stored in article_topics<br/>shown on the card"]
    T -- no --> X["Not related"]
```

- Every request ends with a fixed question whose answer is ignored, because Snap inflates the last question of a request. The question, the layout and the 0.5 threshold come from the topic test (`app/services/topic_matching.py`, `story_topics.py`).
- A feed entry keeps the followed topics that brought the story (`topic_ids`). When Snap cannot answer, the story is delivered by its assets, and later cycles ask Snap again, without analyzing it again, for up to 24 hours.
- A user adds a topic by name (`POST /topics`); existing ones are suggested while typing (`GET /topics/search`). A new text first goes through one Snap request that rejects instructions and offensive text; the answer is kept per text, so the same text is never asked twice. Up to 10 own topics per user; 2 to 40 letters, digits, spaces and `& + - . , ' ( ) /`.
- In manual mode the user can pick one of their models for topics instead (`topic_model_id` in `/manual/settings`). That model answers inside its own analysis call and returns `related_topics`; Snap answers when it gives no list, and retries always go to Snap.

---

## More features

<details>
<summary><b>Company changes</b></summary>

The models do not know acquisitions, mergers and renames that happened after their training data ends. The `company_changes` table keeps those that involve a catalog asset, and a story that names one of a record's keywords gets that record as one line in the analysis prompt, for example "Dominion Energy: NextEra Energy Inc. (NEE) agreed on 2026-05-18 to acquire it; the deal has not closed." Keywords match as whole words; one written in capitals (a ticker) matches only in capitals (`app/services/company_changes.py`).

- With `CHANGE_MODEL` set (`claude-haiku-5-5` was tested on 30 chosen stories, all right; on `ANTHROPIC_API_KEY`), a package story that reads like a deal or a rename is checked by that model with web search. It records changes through a fixed schema with two sources from different sites; the code checks every field before writing. A pending deal is updated when news of its closing or termination arrives. Records are never edited: `replace_company_change` stores a new version and closes the old one.
- Manual-mode stories read the table but never write it.

</details>

<details>
<summary><b>Asset news</b></summary>

The feed is a stored log: an entry is written when a story arrives and is not rewritten later, so adding or removing an asset or changing the model only affects what comes next. To read about any catalog asset, the app calls `GET /feed/asset-news?symbol=XOM`, which reads stored analyses on demand (last 30 days, the user's model, low importance included) through the `asset_news` function and makes no AI call. The asset can be added to the watchlist from that screen.

</details>

<details>
<summary><b>Assets and alerts</b></summary>

- Portfolio and watchlist accept only the symbols in the asset catalog (`assets` table). The app loads the list from `GET /assets`, and asset type and category come from the catalog, not from the request. Every catalog asset goes into the analysis prompt with its name.
- Every price is in US dollars. Yahoo gives prices in the currency of the exchange (`OTP.BD` in forint, London in pence, corn in cents), and `daily_closes` converts each close at the exchange rate of its own day, so live prices, the 30-day line and the weekly report all agree (`currency_service.py`). A purchase can be entered in the asset's currency (`GET /assets/{symbol}/currency`) with its day; the dollar cost is what is stored. When a price or a rate is missing, the holding shows no price and is left out of the totals, its cost included.
- A user adds a missing asset from the asset browser: `GET /assets/search` searches Yahoo, and `POST /assets` checks the chosen symbol again and adds it to the shared catalog (`asset_search_service.py`). Only stocks, ETFs and crypto paired with USD can be added. A symbol that a catalog asset had before a rename is refused, and another listing of a catalog asset with the same name (Apple in Frankfurt) leads to the catalog asset. Yahoo searches are limited to 30 per 10 minutes per user.
- With `ASSET_CHECK_INTERVAL_HOURS` set, a daily check confirms each symbol against Yahoo (`asset_check_service.py`). When a symbol moves to another instrument and exactly one instrument of the same type and name is found, the asset moves with its portfolio, watchlist and alert setting rows. Otherwise it is marked `needs_review` and its price alerts stop until it is resolved by hand.
- Portfolio and watchlist assets are treated the same for news and alerts; only the weekly report is portfolio-only.
- **Volatility alerts** fire when an asset moves at least 2.58 times its usual daily move (RiskMetrics volatility, λ = 0.94). Stocks, ETFs and commodities are measured against the previous close, crypto over the last 24 hours. Each move is alerted once. Per asset, a user can set a fixed percentage (1-50%) or turn price alerts off (`/alerts/settings`).
- The notification settings turn off the push for impact or volatility alerts; the alerts are still listed in the app.

</details>

<details>
<summary><b>Accounts and security</b></summary>

- Passwords are hashed with bcrypt. Refresh, email verification and password reset tokens are stored as SHA-256 hashes.
- The app renews its access token five minutes before it expires and when it returns to the foreground. Changing or resetting the password deletes every refresh token, so other phones are logged out at their next renewal.
- Login (10 attempts per 15 minutes), registration and password reset (5 per hour) are rate limited per client IP.
- Row-level security is enabled on every user-owned table. The backend connects with the service role key and enforces access in the API layer through JWT authentication; RLS is a second line of defence, so a leaked anon key can only reach the rows of the authenticated user.

</details>

---

## Project structure

```
├── backend/            FastAPI backend
│   ├── app/
│   │   ├── core/       Config, security, database, encrypted keys, guarded HTTP
│   │   ├── models/     Pydantic request/response models
│   │   ├── routers/    API route handlers
│   │   ├── services/   Business logic; ai/ holds one transport per AI provider
│   │   └── tasks/      Scheduled news cycle, manual mode cycle and weekly report
│   ├── tests/          pytest suite
│   └── requirements.txt
├── mobile/             Flutter Android application
│   ├── lib/
│   │   ├── core/       Constants
│   │   ├── data/       Models and repositories
│   │   ├── providers/  Riverpod state providers
│   │   ├── screens/    UI screens
│   │   ├── services/   Push notifications
│   │   └── widgets/    Shared widgets
│   └── test/           Flutter tests
└── database/
    └── migrations/     PostgreSQL schema and seed data
```

---

## Getting started

### 1. Database

Run the files in `database/migrations/` in number order in the Supabase SQL editor. The full list is under [Database migrations](#database-migrations).

### 2. Backend

**With Docker**, from the repository root:

```bash
cp backend/.env.example backend/.env   # Fill in your API keys
docker compose up --build
```

The compose file mounts `backend/firebase-service-account.json` into the container, so place it there first; push notifications need it. The image runs a single uvicorn worker because the scheduled jobs run inside the app.

The port is open only to the machine itself. To reach the backend from a phone on the same network, start it with `BIND_ADDRESS=0.0.0.0 docker compose up`.

**On a server**, put an HTTPS reverse proxy on the same machine in front of port 8000 and set `BACKEND_URL` in `backend/.env` to the public address of the API; the links in the emails start with it. The rate limits read the client's address from the proxy's `X-Forwarded-For` header, so keep port 8000 closed to the internet. With [Caddy](https://caddyserver.com), serving the API under `/api` and the web build on the same address:

```
your-domain.example {
    handle_path /api/* {
        reverse_proxy 127.0.0.1:8000
    }
    handle {
        root * /srv/web
        try_files {path} /index.html
        file_server
    }
}
```

`GET /health` answers 200 when the backend reaches the database and 503 when it does not, so an uptime monitor can watch it. Docker marks the container unhealthy in that case but does not restart it.

**Without Docker** (Python 3.12):

```bash
cd backend
python3.12 -m venv .venv
.venv/bin/pip install -r requirements.txt
cp .env.example .env   # Fill in your API keys; set NEWS_FETCH_INTERVAL_MINUTES=5 to start the news cycle
.venv/bin/uvicorn app.main:app --reload
```

API documentation is at `http://localhost:8000/docs` after startup.

### 3. Mobile

Requires Android Studio with an Android emulator (API 26+).

```bash
cd mobile
flutter pub get
flutter run
```

The app connects to the backend at `http://10.0.2.2:8000` (Android emulator localhost). For a physical device, pass `--dart-define=BASE_URL=http://<your-machine-ip>:8000`.

### Tests

Tests run without a `.env` file and never call a real API:

```bash
cd backend && .venv/bin/pip install -r requirements-test.txt && .venv/bin/python -m pytest -q
cd mobile && flutter analyze && flutter test
```

---

## Database migrations

<details>
<summary><b>All migrations (001-040)</b></summary>

| File | Adds |
|---|---|
| `001_initial_schema.sql` | users, categories, portfolio, followed_topics, articles, user_news_feed, alerts, reports; GIN indexes; RLS |
| `002_seed_categories.sql` | 3-level category hierarchy (10 → 29 → 34 categories) |
| `003_watchlist.sql` | watchlist table |
| `004_new_categories.sql`, `005_asset_category_column.sql`, `006_add_category_columns.sql` | category refinements and asset category mapping |
| `007_add_article_asset_impacts.sql` | per-asset impact objects on articles |
| `008_email_verification.sql` | email verification and password reset columns |
| `009_performance_indexes.sql` | indexes for alert deduplication and category lookups |
| `010_add_alerts_is_read.sql` | unread flag on alerts |
| `011_add_refresh_tokens.sql` | refresh_tokens table |
| `012_ai_providers.sql` | article_analyses table, per-user provider choice, backfill of existing analyses under `openai` |
| `013_security_and_index_review.sql` | RLS on reference tables, foreign key indexes, policy tuning from the Supabase linter |
| `014_rss_stories.sql` | pgvector, article descriptions and embeddings, story grouping columns, `match_story_leads` function |
| `015_retention.sql` | `purge_old_data` function for the daily cleanup of old feed entries, alerts and stories |
| `016_hash_one_time_tokens.sql` | hashes pending email verification and password reset tokens in place (data only, no schema change) |
| `017_feed_fallback_flag.sql` | `is_fallback` on feed entries, set at delivery; backfills existing entries |
| `018_story_leads_published_at.sql` | `match_story_leads` also returns `published_at` for the same-event judge (apply with the backend stopped) |
| `019_remove_bookmarks.sql` | drops the never-used `user_news_feed.bookmarked`; the cleanup no longer keeps bookmarked entries |
| `020_volatility_alert_session.sql` | alerts record the trading session of a move, one volatility alert per asset and session |
| `021_asset_alert_settings.sql` | per-asset volatility alert settings for portfolio and watchlist assets |
| `022_importance_levels.sql` | importance levels 1-4 instead of 1-10 scores; users on Grok move to the default provider |
| `023_snap_candidates.sql` | `match_story_leads` returns every lead above a similarity threshold within a publication window, for the Snap judge (apply with the backend stopped) |
| `024_asset_news.sql` | `asset_news` function: an asset's recent stored news, read on demand |
| `025_manual_mode.sql` | manual mode: mode settings on users, `user_sources`, `user_models`, `articles.owner_id` with one URL per workspace, `provider_label`, `model_stopped` alerts; `match_story_leads` and `asset_news` scoped to a workspace (apply with the backend stopped) |
| `026_asset_catalog.sql` | the asset catalog moves from code to the `assets` table with the 148 assets; `rename_asset`; `asset_news` also searches an asset's previous symbols (apply with the backend stopped) |
| `027_asset_added_by.sql` | `assets.added_by`: who added an asset to the catalog |
| `028_topics.sql` | topics: `categories.kind` (fixed category or user topic; level-3 categories become topics), `topic_checks`, `article_topics`, `articles.topics_pending_since`, `user_news_feed.topic_ids`, `users.manual_topic_model_id` (apply before starting the new backend) |
| `029_company_changes.sql` | company changes: `company_changes` with 84 seed records, `replace_company_change`, `articles.changes_pending_since` (apply before starting the new backend) |
| `030_follow_app_feeds.sql` | manual mode can follow the app's feeds: `users.manual_follow_package`, `user_sources.from_package` (apply before starting the new backend) |
| `031_one_minute_feeds.sql` | a user's own feed can be read every minute: the lower limit on `user_sources.fetch_interval_minutes` goes from 5 to 1 (apply before starting the new backend) |
| `032_feed_categories.sql` | the feed's categories are read and filtered in the database: `feed_entry_categories`, `feed_categories`, `feed_category_page` |
| `033_asset_closes.sql` | `asset_closes`: daily closes of held assets, fetched once per asset and shared by every user |
| `034_feed_category_unread.sql` | `feed_category_unread`: the unread count of one category of a user's feed |
| `035_schema_cleanup.sql` | `reports.content` becomes JSONB and only weekly reports are allowed; portfolio, watchlist and alert settings point to `assets(symbol)` with `ON UPDATE CASCADE`; `schema_migrations` logs applied files (apply before starting the new backend) |
| `036_ai_call_metrics.sql` | `article_analyses` gets `prompt_version` and token counts (`input_tokens`, `output_tokens`, `cached_tokens`); `ai_call_failures` logs failed analysis calls without their error text (apply before starting the new backend) |
| `037_purge_ai_call_failures.sql` | `purge_old_data` also deletes `ai_call_failures` rows older than the retention period and reports how many |
| `038_store_story.sql` | `store_story` stores a story's articles, analyses and topic matches in one transaction; `articles.delivery_pending_since` marks a story until its feed entries and alerts are written, so later cycles finish a delivery that failed (apply before starting the new backend) |
| `039_followed_filters.sql` | the feed's filter lists everything the user follows, own topics included, in the order followed; `feed_filter_entries` picks the stories of a category, a sector with its categories, or a topic |
| `040_closes_in_dollars.sql` | deletes the stored closes that were in another currency or in cents, so they are fetched again in dollars (apply after the new backend is running, then restart it) |

</details>

From 035 on, every migration ends by adding its own row to `schema_migrations`, so `SELECT * FROM schema_migrations ORDER BY version` shows what a database has. `backend/tests/test_migrations.py` checks this.
