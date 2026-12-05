# UpPrism

**Brighter paths together.**

UpPrism is a caregiver support app for parents and guardians of children aged
1 to 5. A parent completes a short developmental check-in, chooses three focus
areas, and gets practical, age-appropriate activities to do at home, with a
history they can come back to. UpPrism describes observable skills and
practice opportunities. It does not diagnose and does not replace a qualified
professional.

UpPrism is built by Amazing Path Kids for iOS and Android, with Ontario, Canada
as the first market.

## What V1 does

- **Account and consent**: email and password with a 6-digit verification code,
  Google, and Sign in with Apple; a plain-language product notice before any
  child data is stored.
- **Child profile**: name or nickname, date of birth with live age
  confirmation, optional gender, caregiver relationship.
- **Developmental check-in**: 40 question slots across 8 domains (Fine Motor,
  Gross Motor, Daily Living, Sensory, Attention & Play, Cognitive, Social &
  Emotional, Communication), answered Not yet / Sometimes / Consistently, with
  a communication fallback chain, autosave and resume.
- **Results and focus areas**: domains ranked into Domains to focus on, Still
  building and Strengths; the parent keeps final control of the three focus
  areas.
- **Plan and activities**: curated activities chosen by server-side rules;
  Anthropic writes the parent-friendly wording only, from the backend.
- **Dashboard, progress and profile**: today's pick, activity feedback,
  check-in history kept separate from practice, Light / Dark / System
  appearance, and child or account deletion.

The product source of truth is the UpPrism PRD, Technical Architecture,
Security and Access, Frontend Specification and Feature Ticket List (v2 / v3).
Work is tracked in Jira (project SCRUM).

## Tech stack

| Layer | Technology |
|---|---|
| Mobile | Flutter + Dart, Riverpod, GoRouter, Material 3 with the Sprout design system (Manrope + Inter) |
| Backend | Node.js 24 + TypeScript + Express 5 (`backend/`), hosted on Railway |
| Data and auth | Supabase: PostgreSQL, Auth and Row-Level Security (`supabase/migrations/`) |
| AI | Anthropic Messages API, called from the backend only |
| Monitoring | Sentry (errors) and PostHog (product analytics), session replay off |
| CI | GitHub Actions (`.github/workflows/ci.yml`) |

## App identity

| Item | Value |
|---|---|
| Product name | UpPrism |
| Tagline | Brighter paths together |
| iOS bundle ID / Android application ID | `com.upprism.app` |
| Dart package | `upprism` |
| Domains | upprism.ca (product), amazingpathkids.com (company) |
| Legal entity | Amazing Path Kids |

App icons (light, dark and tinted) are generated from the source art in
[`branding/`](branding/) with `python3 branding/generate_app_icons.py`.

## Quick start

```bash
git clone https://github.com/AmazingPathKids/UpPrism.git
cd UpPrism
git checkout mvp
```

Then follow [Development Setup](#-development-setup) before running
`flutter pub get` / `flutter run`.

## 🛠️ **Development Setup**

This section is the source of truth for Flutter/Dart/Node versions and
environment configuration (FT-001). See `docs/audit-findings.md` for the
audit this closes out.

### Flutter/Dart version (pinned via FVM)

- **Flutter: `3.50.2`** / **Dart: `3.14`** (the Dart version Flutter 3.50.2 ships with) — pinned in the committed [`.fvmrc`](.fvmrc) and in `pubspec.yaml`'s `environment.sdk` constraint (`>=3.14.0 <4.0.0`). Older Flutter releases can't build iOS with Xcode 27.
- This matches what [`.github/workflows/ci.yml`](.github/workflows/ci.yml) hardcodes in its three `flutter-version: '3.50.2'` steps. **If you ever bump the Flutter version, update `.fvmrc` and all three CI steps together** — they are not currently wired to read from one place (see "Known follow-ups" below).
- To use the pin locally:
  ```bash
  dart pub global activate fvm   # one-time
  fvm install                    # installs 3.50.2 per .fvmrc
  fvm flutter pub get
  fvm flutter run
  ```
  (Prefix any `flutter`/`dart` command with `fvm` to use the pinned version. Without `fvm`, your global Flutter install is used, which may not match 3.50.2.)
- iOS plugins are installed with CocoaPods; Swift Package Manager is turned off in `pubspec.yaml` (`flutter: config: enable-swift-package-manager: false`) because the automatic migration fails on firebase_core 4.1.0.

### Node/backend version

- `backend/package-lock.json` is committed — always run `npm ci` (not `npm install`) in `backend/` for reproducible installs matching that lockfile.

### Environment configuration (dev/staging/production)

There are three **source** files, one per environment — but only ever
**one** of them is ever bundled into a build. `pubspec.yaml` declares just
`.env` as a Flutter asset (never `.env.development`/`.env.staging`/
`.env.production` directly), so a compiled app — including a "release"
build — only ever contains the single environment's values it was built
for, never all three. This matters because `SUPABASE_ANON_KEY` etc. are
public-tier but still environment-specific — a production binary must not
ship dev credentials.

| Environment | Source file | Selected via | Backing infra |
|---|---|---|---|
| development (default) | `.env.development` | `scripts/select_env.sh development` (or no arg), + `--dart-define=APP_ENV=development` or no flag | existing dev Supabase project |
| staging | `.env.staging` | `scripts/select_env.sh staging` + `--dart-define=APP_ENV=staging` | **does not exist yet** — placeholder values only |
| production | `.env.production` | `scripts/select_env.sh production` + `--dart-define=APP_ENV=production` | **does not exist yet** — placeholder values only |

Setup:

```bash
cp .env.development.example .env.development   # fill in real dev values (ask a teammate)
cp .env.staging.example .env.staging            # leave as placeholders until staging infra exists
cp .env.production.example .env.production       # leave as placeholders until production infra exists
```

Before every `flutter run`/`flutter build`, copy the target environment's
file to `.env` (the one file pubspec.yaml actually bundles) with
[`scripts/select_env.sh`](scripts/select_env.sh), passing the **same**
environment name you're about to pass via `--dart-define`:

```bash
scripts/select_env.sh development && flutter run
scripts/select_env.sh staging && flutter run --dart-define=APP_ENV=staging       # shows the config-error screen today (expected — staging infra doesn't exist yet)
scripts/select_env.sh production && flutter build apk --release --dart-define=APP_ENV=production
```

If these two ever disagree (e.g. you forget to re-run the script after
switching `--dart-define`), the app detects the mismatch at startup and
shows the Configuration Error screen rather than silently running
against the wrong environment's data — see
[`lib/main.dart`](lib/main.dart).

`.env` and all three `.env.<environment>` source files are gitignored —
never commit any of them.

Backend:

```bash
cp backend/.env.example backend/.env
# fill in real values, then:
cd backend && npm ci && npm run dev
```

See [Mobile App Configuration](#-mobile-app-configuration) below for what each mobile variable is and its public/secret classification.

### Known follow-ups (intentionally out of FT-001's scope)

- CI still hardcodes `3.50.2` directly in three `flutter-action` steps rather than reading `.fvmrc`; switching CI to `fvm flutter` was judged a non-trivial workflow restructuring and left for a follow-up.
- CI's staging/production values (where used) are hardcoded placeholders in the workflow file, not pulled from GitHub Secrets — once real staging/production infra and secrets exist, update the corresponding CI steps to source them from secrets instead.
- `scripts/select_env.sh` is a manual step before `flutter run`/`flutter build` today; folding it into a `flutter run` wrapper or IDE launch config would remove the chance of forgetting it (mitigated for now by the startup mismatch check described above).

## 📱 **Mobile App Configuration**

Every public config variable the Flutter app reads, defined in
[`lib/core/config/app_config.dart`](lib/core/config/app_config.dart). All of
these are **public-tier** — safe to ship inside the compiled app — per the
Security & Access doc's classification (see `docs/audit-findings.md`
Section A/E): Supabase's anon/publishable key and Google's OAuth client IDs
are designed to be embedded client-side; RLS (not key secrecy) is the real
access boundary for Supabase, and Google client IDs are not secrets.

| Variable | Purpose | Source |
|---|---|---|
| `APP_ENV` | Which environment this build/run targets (`development`/`staging`/`production`) | Set inside `.env.<environment>`, copied into the bundled `.env` by `scripts/select_env.sh`; cross-checked at startup against the `--dart-define=APP_ENV=...` flag |
| `API_BASE_URL` | Base URL of the Node/Express backend API | `.env.<environment>`, via `.env` (see above) |
| `SUPABASE_URL` | Supabase project URL | `.env.<environment>`, via `.env` (see above) |
| `SUPABASE_ANON_KEY` | Supabase anon/publishable key (public by design — RLS is the real boundary) | `.env.<environment>`, via `.env` (see above) |
| `GOOGLE_IOS_CLIENT_ID` | Google Sign-In OAuth client ID (iOS) | Compile-time `--dart-define`, with a checked-in default in `app_config.dart` (not per-environment today) |
| `GOOGLE_WEB_CLIENT_ID` | Google Sign-In OAuth client ID (web/server) | Compile-time `--dart-define`, with a checked-in default in `app_config.dart` (not per-environment today) |

**Never add an AI provider key (Anthropic or otherwise) to any
`.env.<environment>` file or to `app_config.dart`.** That class of key is
server-only — see `backend/.env.example` — and must never be bundled into
the Flutter app. This is enforced by omission: there is no AI-provider-key
getter in `app_config.dart` and none of the `.env.<environment>` files
contain one. (A prior `OPENAI_API_KEY`/`openAiApiKey` pairing existed here
and shipped inside CI's release builds' bundled `.env`; both were removed
as part of FT-001 — see `docs/audit-findings.md` Section A/E.)

Required vs. optional: `API_BASE_URL`, `SUPABASE_URL`, and
`SUPABASE_ANON_KEY` are required — the app fails fast with a readable
**Configuration Error** screen at startup (see
[`lib/core/config/config_error_screen.dart`](lib/core/config/config_error_screen.dart))
if any is missing or still a `REPLACE_WITH_*` placeholder for the selected
environment. `GOOGLE_IOS_CLIENT_ID`/`GOOGLE_WEB_CLIENT_ID` have checked-in
defaults and are not part of that fail-fast check.

### Google Sign-In (FT-012)

The app signs in with the native Google SDK (`google_sign_in` 7.x) and
hands the ID token to Supabase (`signInWithIdToken`), with a fresh nonce
per attempt. Only the ID token is used: the app never requests or stores a
Google access token, and the OAuth client secret lives only in Supabase.

Each Supabase project (dev, staging, production) needs:

1. **Authentication → Sign In / Providers → Google**: enabled, with the
   **web** client ID and its secret. Put the iOS client ID in
   **Authorized Client IDs** too, after the web one. Leave **Skip nonce
   check** off.
2. In Google Cloud, under the same project as the client IDs:
   - a **Web** OAuth client (its ID is `GOOGLE_WEB_CLIENT_ID`);
   - an **iOS** client for the bundle ID (its ID is `GOOGLE_IOS_CLIENT_ID`;
     its reversed form is the URL scheme in `ios/Runner/Info.plist`);
   - an **Android** client for `com.upprism.app` with the SHA-1 of every
     signing key that installs the app (debug keystore, upload key, and
     Play App Signing). Without it Android fails with a configuration
     error and the parent sees the A-06 message.

Same email, different method: if an UpPrism account already exists for
the Google account's email, Supabase links Google to that same user, so
there is no second profile or duplicate child data. If that account never
verified its email, Supabase drops the unverified email/password login
first (so nobody can pre-register someone else's address), and the parent
continues with Google. Creating an email account for an address already
used with Google shows A-04 ("An account may already exist").

### Sign in with Apple (FT-013)

iOS only for launch: the button isn't shown on Android. The app uses the
native Apple sheet (`sign_in_with_apple`) and hands the identity token to
Supabase (`signInWithIdToken`), with the same per-attempt nonce as Google.
Native iOS needs no Services ID, key or secret.

1. **Apple Developer → Identifiers → `com.upprism.app`** (team
   `78J8XP63GB`): tick **Sign in with Apple**. The app already carries the
   entitlement (`ios/Runner/Runner.entitlements`).
2. **Supabase → Authentication → Sign In / Providers → Apple**: enabled,
   with `com.upprism.app` in **Client IDs**. The secret key fields are only
   for web/Android OAuth and can stay empty. Leave **Skip nonce check**
   off.
3. Simulator: sign in to an Apple ID under **Settings** first, or the sheet
   can't complete.

Apple sends the parent's name only the first time they authorize the app,
and never inside the token. The app saves it to the user's metadata right
after sign-in, and the `on_auth_user_metadata_updated` trigger copies it
into `profiles.display_name` while that's still empty. To test the first
run again, remove UpPrism under **Settings → Apple ID → Sign-In & Security
→ Sign in with Apple**.

If the parent picks **Hide My Email**, the account's email is an
`@privaterelay.appleid.com` address. To reach it, the sending domain has
to be registered under Apple Developer → **Services → Sign in with Apple
for Email Communication**. Account linking works as for Google: a shared
real email links to the same user, a relay address won't match an
existing account.

## 📁 **Project Structure**

```
UpPrism/
├── lib/              # Flutter app (core/ design system, router, network; features/)
├── test/             # Flutter unit and widget tests
├── backend/          # Node.js + TypeScript + Express API
├── supabase/         # Migrations (schema source of truth), config, RLS tests
├── database/         # Legacy schema reference
├── branding/         # App icon source art and generator
├── scripts/          # Developer utilities (for example select_env.sh)
├── android/ ios/     # Mobile platform projects
└── macos/ windows/ linux/ web/   # Flutter desktop/web scaffolding
```

## 📞 **Contact**

- **Company**: Amazing Path Kids
- **App**: UpPrism
- **Repository**: [https://github.com/AmazingPathKids/UpPrism](https://github.com/AmazingPathKids/UpPrism)
- **Support**: founder@amazingpathkids.com
