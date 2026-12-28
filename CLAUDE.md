# WordPress Plugin Boilerplate - MASTER tooling guide

This repository is the **single source of truth for the tooling used by every Fullworks free
plugin**. Each plugin repository's `CLAUDE.md` links here. Two rules follow from that:

1. **Fix tooling here first, then roll out.** Never patch a workflow, test runner or config
   in an individual plugin repository. Change `tooling/` here, commit, then run
   `bin/sync-tooling.sh` against each plugin repository and commit the result there.
2. **Managed files are overwritten on every sync.** Do not hand-edit them in a plugin repo.

## Standard repository layout

```
<repo>/                                # root = development tooling, never shipped
├── .github/workflows/checks.yml       # push / PR: PHPCS, version consistency, build, Plugin Check, PHPUnit
├── .github/workflows/release.yml      # tag vX.Y.Z: checks, GitHub release + zip, deploys per readme Type:
├── tests/bootstrap.php                # loads the plugin into the WordPress core test library
├── tests/test-*.php | **/*Test.php    # PHPUnit tests (WP_UnitTestCase available)
├── phpunit.xml.dist                   # PHPUnit config (root)
├── run-tests.sh                       # runs PHPUnit inside the wp-env tests container
├── .wp-env.json                       # dev site :PORT, tests site :TESTS_PORT, maps tests/ vendor/ phpunit.xml.dist
├── .wp-env.override.json.example      # local-only overrides (PHP version, sibling plugins) - copy to .wp-env.override.json
├── composer.json                      # dev deps (phpcs, wpcs, phpcompatibility, phpunit, polyfills) + scripts
├── package.json                       # @wordpress/env + npm scripts
├── phpcs.xml / phpcs_sec.xml          # WordPress-Extra (local) / security sniffs (CI)
├── scripts/release/*.sh               # /tk-release hooks: bump-version, check-dependencies, run-tests-and-mark
├── .claude/commands/deploy-live.md    # /tk-deploy live for this plugin's release pipeline
├── .claude/commands/security-hardening.md  # /security-hardening: whole-plugin review for researcher-reportable weaknesses
├── .claude/agents/second-reader.md    # read-only adversarial review before release (consent, payment, credentials, deletion)
├── .claude/hooks/second-reader-guard.py  # limits second-reader's Bash to read-only git
├── .sdlc/releases/X.Y.Z/              # release evidence (notes, TESTS_PASSED, DEPENDENCY_AUDIT)
├── CLAUDE.md, README.md
└── <plugin-dir>/                      # the plugin exactly as shipped (wp dist-archive + .distignore)
    ├── <plugin-dir>.php               # main file: Version, Requires PHP, Requires at least, Text Domain
    ├── readme.txt                     # Stable tag must equal the header Version
    ├── changelog.txt                  # THE changelog (wp.org style), ships in the zip
    ├── .distignore
    └── composer.json (optional)       # production dependencies -> <plugin-dir>/vendor or includes/vendor
                                       #   (no composer.lock: plugin deps resolve fresh on every build)
```

## Managed files (rendered from `tooling/`)

| Target | Source | Sync behaviour |
|---|---|---|
| `.github/workflows/checks.yml`, `release.yml` | `tooling/workflows/` | overwritten; legacy `php.yml`, `plugincheck.yml`, `test-svn.yml`, `*.yml.example` removed |
| `.github/workflows/tested-up-to.yml`, `scripts/release/update-tested-up-to.sh` | `tooling/workflows/`, `tooling/scripts/release/` | only with `Type: free` or `freemium`; overwritten. Run by hand to set "Tested up to" on WordPress.org without a release: test the released code first, change `readme.txt` in the repo too, and run it once without "publish" |
| `run-tests.sh`, `phpunit.xml.dist` | `tooling/` | overwritten (`tests/phpunit.xml.dist` removed) |
| `tests/bootstrap.php` | `tooling/tests/` | overwritten unless it is a custom bootstrap (then kept and reported) |
| `tests/test-plugin-load.php` | `tooling/tests/` | added only when the repo has no tests |
| `composer.json`, `package.json` | `tooling/` | regenerated; extra dev packages and non-legacy extra scripts are kept |
| `.wp-env.json` | merged | ports, plugins and config kept; `phpVersion` set to 8.4; test mappings added; sibling `../` plugins moved to the override example |
| `<plugin>/.distignore`, `.gitignore` | union | canonical lines plus repo-specific extras |
| `phpcs.xml`, `phpcs_sec.xml` | `tooling/` | added if missing (`phpcs.xml.dist` renamed) |
| `CLAUDE.md`, `README.md` | `tooling/*.block` | block between `<!-- tooling:start -->` / `<!-- tooling:end -->` replaced; rest untouched |
| `<plugin>/changelog.txt` | generated / merged | created if missing (from readme.txt `== Changelog ==` version entries, else a `* Baseline.` entry); a root `CHANGELOG.md` is merged in (`## [x.y.z]` -> `= x.y.z =`, `### Fixed` + `- item` -> `* Fixed: item`, Unreleased kept, baseline placeholders dropped) and deleted. Idempotent |
| `scripts/release/{bump-version,check-dependencies,check-wp-version,wp-env-php74,run-tests-and-mark}.sh` | `tooling/scripts/release/` | overwritten, executable (release-only too, except an unmanaged `run-tests-and-mark.sh`, which is kept: it must call `check-wp-version.sh` itself) |
| `.claude/commands/deploy-live.md` | `tooling/claude/commands/deploy-live.<pipeline>.md` | overwritten; template chosen from the pipeline (below) |
| `.claude/commands/security-hardening.md` | `tooling/claude/commands/security-hardening.md` | overwritten (release-only too). `/security-hardening`: maps every entry point, checks 15 weakness classes, proves and fixes by pattern, detail kept private |
| `.claude/agents/second-reader.md`, `.claude/hooks/second-reader-guard.py` | `tooling/claude/agents/`, `tooling/claude/hooks/` | overwritten (release-only too). Read-only adversarial review subagent; the guard limits its Bash to read-only git |
| `<plugin>/includes/class-github-updater.php`, `tests/test-github-updater.php`, `Update URI:` header, guarded `require` block at the end of the main file | `tooling/github-updater.php`, `tooling/tests/` | GitHub-only plugins (no `Type:` in readme.txt): overwritten, header set from the git remote. Any `Type:`: all removed |

Per-repo values are detected (plugin dir, main file, default branch, `*_VERSION` constant,
existing wp-env ports) and can be pinned in `.tooling.json` at the target root:

```json
{"svn_slug": "wp-org-slug", "port": 8710, "tests_port": 8711, "php_version": "8.4",
 "phpunit_exclude": ["helper-script.php"], "tag_prefix": "v", "youtrack_project": "KEY"}
```

`pro_plugins` lists licensed premium plugins (`advanced-custom-fields-pro`, `gravityforms`) the
tests should load instead of free ones. `bin/pro-plugins.sh` copies them from a local WordPress
container that keeps them licensed and updated (`PRO_PLUGINS_CONTAINER`, default
`pro-plugins-wordpress-1`) into gitignored `.pro-plugins/` and points `.wp-env.override.json` at
them; `run-tests.sh` calls it. With no container (CI) nothing changes, so tests needing a premium
plugin must skip without it. Release-only repos add `.pro-plugins/` to `.gitignore` and run it
before `wp-env start` themselves.

`bin/browser-gate.sh <command>` (rendered into every plugin, release-only too) is the required
wrapper for any heavy browser job on a shared host: one job at a time across all repos (shared
flock), waits while load is high, low CPU/I/O priority, `BROWSER_GATE_WORKERS` (1, max 2) for
the job's worker count. Reuse one browser across pages; never launch one per page.

`tag_prefix` defaults to the style of the newest existing version tag (`v` if none).
`free_tag_prefix` (two-tag Freemius only) is the free repo's own tag style; it defaults to
`tag_prefix`. DEE tags `v6.7.2` in its dev repo but `6.7.2` in the free repo.
`youtrack_project` is only used when the repo has no `.env.youtrack`.
`changelog_url` names the plugin's KB changelog page; without it the deploy command finds the
`fullworksplugins.com/docs/...change-log...` link in `readme.txt`. A plugin with a KB page will
not tag without a `.env.wordpress` that sets `WP_POST_ID` and `CHANGELOG_FILE` unless the user
explicitly accepts a stale page, and the final report then says `CHANGELOG PAGE NOT UPDATED`.

## Release pipelines (`/tk-release`, `/tk-deploy live`)

`/tk-release X.Y.Z` runs the synced hooks: `bump-version.sh` sets header, version constant,
Stable tag, package.json (root and plugin dir, where it has a version) and the
`package-lock.json` beside it (top level and `packages[""]`), `.pot` Project-Id-Version and renames
`= Unreleased =` in changelog.txt, then reads every one back and fails on a mismatch (refuses
`-` prerelease versions; X.Y only where the plugin already uses it). In a Freemius plugin, run
`bump-version.sh --pot` and commit it before each alpha: the release refuses a `.pot` that is
missing strings, because plugin code can't change after the alpha sign-off. `check-dependencies.sh`
resolves the plugin's composer deps fresh (a committed lock is audited as-is; an untracked
local one is set aside, since it may be stale) and blocks on any advisory, warning only for root
composer and npm; `run-tests-and-mark.sh` runs checks.yml's gates locally (PHPUnit needs
wp-env running, or `--no-wp-env` records it as skipped) and writes `TESTS_PASSED.md` with the
commit. Run it after the release commit. `/tk-deploy live` then follows the rendered
`deploy-live.md`, chosen per plugin:

| Pipeline | When | Template |
|---|---|---|
| GitHub only | no `Type:` header | `deploy-live.github.md`: tag, release.yml, confirm the `<plugin-dir>-X.Y.Z.zip` asset, self-updater picks it up |
| single tag | `Type: free`, `freemium`, `premium` | `deploy-live.free.md`: tag, release.yml, SVN tag check (wp.org types), manual wp.org confirmation / Freemius |
| two-tag Freemius | `"pipeline": "freemius-two-tag"` + `free_repo`, `freemius_id`, `changelog_url` | `deploy-live.freemius-two-tag.md`: QPP's flow, tag here then the free repo |
| own site | `"pipeline": "own-site"` + `hosting` | `deploy-live.own-site.md`: build the zip and hand off to HOSTING DevOps; never deploys |

Every template checks the same preconditions (`_preconditions.md`: level with origin, clean,
`bump-version.sh --check`, tag absent both styles, evidence present and fresh, checks.yml
green on HEAD, and, for a plugin with `tests/surfaces/surface-gate.sh`, a `SURFACES_PASSED.md`
with PHP 7.x and 8.x passes on the release code), asks for explicit confirmation before tagging, stops at the first failure,
never retries a tag push, and ends with the KB changelog (`update-changelog.sh`, only with
`.env.wordpress`, `_changelog.md`) and YouTrack (`_youtrack.md`).

**Release-only sync.** The `freemius-two-tag` and `own-site` pipelines (or `--release-only`)
sync only `<plugin>/changelog.txt`, `scripts/release/bump-version.sh`, `check-dependencies.sh`
and `.claude/commands/deploy-live.md`, plus a `checks.yml` or `release.yml` that still carries the managed mark
(an unmarked workflow is the plugin's own and is never touched), and the same for `run-tests.sh` and `tests/bootstrap.php`. Their workflows, composer/test setup and docs differ on
purpose (QPP's release.yml deploys to Freemius and syncs the free repo), so nothing else is
touched. A `run-tests-and-mark.sh` without the `Managed by wordpress-plugin-boilerplate/tooling`
marker is kept, since those plugins' test gates are their own; if there is none, the generic one
is rendered with a warning to check its commands against the plugin's composer scripts.
A Freemius plugin (any `fs_dynamic_init(` in the plugin dir) with no `pipeline` in
`.tooling.json` is refused outright: pin `freemius-two-tag` or `single-tag` first, so a
missing pin can never overwrite its own workflows with a full sync.

**Single-tag Freemius plugin with its own Freemius upload.** Pin `"pipeline": "single-tag"`,
`"freemius_deploy": "workflow"` and `freemius_id`, set `Type: premium` (or `freemium`), and sync
with `--release-only` so its own workflows are kept. `/tk-deploy live` then expects release.yml
to have uploaded a beta and leaves only "promote to released" as manual. Without the pin, a
single-tag Freemius plugin is told to upload the zip by hand.

## Freemius free build check (Freemius plugins with a free version)

Freemius makes the wordpress.org build by stripping the premium code from our premium zip:
functions, methods, files and folders whose names contain exactly `__premium_only`, the paths in
the main file's `@fs_premium_only` header, and blocks guarded by `is__premium_only()` or
`can_use_premium_code__premium_only()`. A missed guard does one of two things, and both reach
wordpress.org unless the free zip itself is checked:

- **ships premium code**: a typo (`__premum_only`), or a compound condition the stripper does not
  recognise, leaves paid code in the free build, which gives it away and breaches the
  wordpress.org guidelines;
- **fatals**: free code still calls something that was stripped.

So the free zip Freemius generates is checked, never our own source. The sync renders
`scripts/freemius/` into every plugin with `"pipeline": "freemius-two-tag"` or `Type: freemium`
(it needs `freemius_id`):

| File | What it does |
|---|---|
| `freemius-free-build.js` | uploads a **prerelease** (`X.Y.Z-alpha.N` or `-beta.N`, never a release version) to Freemius and downloads the free zip it generates, and the premium zip as Freemius serves it (`PREMIUM_ZIP_OUT`), printing both sha256s for `ALPHA_SIGNOFF.md`. `FREEMIUS_TAG_ID=<id>` fetches an existing tag's zips without uploading. Freemius keeps the upload **pending**, offered to nobody unless released in the dashboard, so developers may run it freely (Alan, 2026-10-29) |
| `check-free-build.sh <free.zip> [<premium.zip>]` | `php -l` on every file; every `@fs_premium_only` path absent; no premium-named files; `free-build-scan.php`; the project's `.freemius-free-denylist` (regexes that must never ship) |
| `free-build-scan.php` | token scan, ignoring comments: premium-named definitions that survived (`leak-def`), guards left in an `if` (`guard-left`), calls to stripped `__premium_only` code (`dangling-call`), functions or classes defined only in premium code (`only-premium`). Names checked with `function_exists()` / `class_exists()` / `method_exists()` count as guarded. Accepted findings go in `.freemius-free-scan-ignore` as `<kind> <name> <reason>`; a line with no reason is refused and `leak-def` can never be ignored |
| `smoke-free-build.sh <free.zip>` | installs the free zip alone on a clean wp-env WordPress (`WP_DEBUG` on), activates it, loads the front page, wp-admin, Plugins and every `?page=` menu screen, before and after skipping the Freemius opt-in (Freemius hides some menus until then), plus the `url` and `shortcode` lines of the project's `.freemius-free-smoke`. The sweep does not see every screen (QPP's top-level messages screen), so list the plugin's main screens and shortcodes there. Don't list `/wp-admin/widgets.php`: the test site runs a block theme, where that screen is a `wp_die` 500 with or without the plugin (it blocked a DEE beta release as a false positive); fails on HTTP 500, the critical error page, or a fatal in debug.log. Then `smoke-browser.js` (Playwright, headless Chromium) loads the same pages and the block editor: fails on an uncaught error from the plugin's own scripts, a plugin asset that does not load, or a block not registered in the editor (DEE 6.9.0-beta.4's missing block, which PHP checks cannot see). Blocks come from every `block.json` in the build; a block registered in JavaScript with no `block.json` (QPP's `legacy/block.js`) must be listed as a `block namespace/name` line in `.freemius-free-smoke`, or nothing checks it. Other scripts' errors and the plugin's console errors are warnings. Takes the environment down afterwards |
| `freemius-free-check.yml.example` | the workflow to copy to `.github/workflows/freemius-free-check.yml`; its BUILD step is replaced with the plugin's own premium build from release.yml |

Two places run it:

1. **During development**, on a prerelease version (keep the suffix above any already uploaded: after `6.9.0-beta.2`, use `-beta.3`, since `-alpha` sorts lower): push the commit to a branch named
   for the version (`git push origin HEAD:free-check/6.9.0-alpha.3`), which runs
   `freemius-free-check.yml`, then delete that branch,
   before asking for a release. "Run workflow" and `gh workflow run` only work once the workflow
   is on the default branch, which in a two-tag repo is the release branch. A rejected upload
   ("already exists") means bump the prerelease number. The readme `Stable tag` follows the
   prerelease version on develop (Plugin Check fails `stable_tag_mismatch` otherwise, and CI
   requires header = Stable tag); `bump-version.sh` sets both to the release version.
2. **In release.yml**, as a blocking step between downloading the free version and pushing it to
   the free repo or wordpress.org, so a release cannot skip it. The example's header has the step;
   run `check-free-build.sh` on both the lowest supported PHP and 8.4, as the check workflow does.

Install `scripts/freemius/`'s dependencies in their own step with no secrets and
`--ignore-scripts`, never in the step that has `FREEMIUS_SECRET_KEY`: a compromised
dependency's install script could otherwise read the developer key and release to customers.

Run locally against any free zip, for example the live one:
`curl -sLO https://downloads.wordpress.org/plugin/<slug>.latest-stable.zip && scripts/freemius/check-free-build.sh <slug>.latest-stable.zip`.

## Alan's alpha install (every Freemius plugin)

Alan signs no Freemius release until he has installed the alpha himself (Alan, 27 Nov 2026).
The developer pushes the release candidate to Freemius as `X.Y.Z-alpha.N`, built from the
commit that will ship (only version strings and the changelog may change after it). For a
plugin with a free version, the free build check must pass on it. Alan then downloads the
premium zip and the Freemius-generated free zip from the Freemius dashboard and installs and
activates each on a clean site. Once he says, in the developer's own window, that both
installed with no critical error, the developer writes `.sdlc/releases/X.Y.Z/ALPHA_SIGNOFF.md`
(alpha, commit, zip hashes, free build check run, his words). `/tk-deploy live` checks it
before tagging (`tooling/claude/commands/_alpha_signoff.md`), and there is no override. A code
change after the alpha means a new alpha and a new install.

## Commands (identical in every plugin repository)

```bash
composer install && npm install    # dev tools
composer run check                 # PHPCompatibility for every PHP version from Requires PHP up to 8.4, then security sniffs
composer run phpcs                 # security sniffs only
npm run start | stop | destroy     # wp-env
npm test                           # PHPUnit in the wp-env tests container (starts wp-env if needed)
npm test -- --filter Name          # PHPUnit arguments pass through
composer run build                 # zipped/<plugin-dir>-free.zip via wp dist-archive (respects .distignore)
composer run make-pot              # regenerate languages/<text-domain>.pot
```

`wp dist-archive` needs WP-CLI 2.x and `wp package install wp-cli/dist-archive-command:v3.1.0` once locally.

## CI

**checks.yml** (push and PR on the default branch, also called by release.yml)

- `checks` job: PHP from `Requires PHP`; `composer validate --strict`; `composer run check`;
  version consistency (header `Version:` = `readme.txt` `Stable tag:` = `*_VERSION` constant if
  the plugin has one); build the zip; `wordpress/plugin-check-action@v1` on the unzipped build.
- `tests` job: composer + plugin production deps + `npm ci`, `npx wp-env start`, `npm test`.

**release.yml** (tags `vX.Y.Z` or `X.Y.Z`)

- Re-runs checks, builds, verifies the tag equals the plugin version and is not a prerelease,
  creates the GitHub release with `zipped/<plugin-dir>-X.Y.Z.zip` attached, then deploys to
  the targets the plugin asks for.

  **Deploy targets come from the plugin, not the workflow.** `Build Release` reads a `Type:`
  header from `<plugin-dir>/readme.txt` so one CI serves every repo and no plugin needs a
  hand-edited workflow: no header means GitHub only, `free` adds WordPress.org, `freemium`
  adds WordPress.org and Freemius, `premium` is GitHub and Freemius. WordPress.org tolerates
  non-standard readme headers, so `Type:` is safe to ship. An unrecognised value fails the
  release rather than falling back, since a typo that silently skips WordPress.org is not
  discovered until someone asks why the update never landed. The resolved targets are printed
  in the job log and the run summary.

  WordPress.org deploys need repository secrets `SVN_USERNAME` and `SVN_PASSWORD`; the step
  fails loudly if they are missing or the SVN tag already exists.

  **Listing assets** (banners, icon, screenshots, `blueprints/blueprint.json`) live in
  `.wordpress-org/` at project root, never inside the plugin directory, so they cannot reach
  the zip. The WordPress.org deploy rsyncs that folder (minus its `README.md`) to SVN
  `assets/` in the same commit as `trunk` and the tag, so a listing change ships with the
  next release.

Known traps already handled in the templates (do not regress them):

- WP-CLI's bundled Composer 2.2 rejects the runner token that setup-php persists in
  auth.json, and anonymous installs hit GitHub's rate limit. The dist-archive step strips
  the persisted auth and passes the token back as http-basic, pinned to v3.1.0.
  Release-only repos (Freemius, own-site) keep their own workflows, so this fix has to be
  ported by hand; an anonymous install (`COMPOSER_AUTH: "{}"`) flakes in CI.
- WP-CLI is pinned to 2.12.0 (`tools: composer, wp-cli:2.12.0` and the fallback phar), because
  dist-archive-command v3.1.0 requires `wp-cli ^2` and WP-CLI 3.0.0 (1 Dec 2026) made every
  install of it fail. Release-only repos port this by hand too. Moving to WP-CLI 3 means
  dist-archive v3.2.x (`wp-cli ^3.0`, `ext-zip`) and checking the zip contents are unchanged.
- `softprops/action-gh-release` does not support `path#name`; the zip is copied to its
  versioned name before upload.
- Plugin Check runs on the *built* zip so `.distignore` mistakes surface in CI.
- Jobs run on `ubuntu-24.04`, not `ubuntu-latest`, so a GitHub image change (Ubuntu 26 from
  19 October 2026) cannot silently change every plugin's CI at once. Moving image is a
  deliberate tooling change here, rolled out like any other.
- Actions are on their Node 24 majors (`checkout@v7`, `cache@v6`, `setup-node@v7`,
  `action-gh-release@v3`; `setup-php@v2` floats to a Node 24 build). A Node 20
  deprecation annotation that remains comes from inside `wordpress/plugin-check-action`,
  which is a composite action outside our control.

## GitHub self-update (GitHub-only plugins)

A plugin with no `Type:` header in `readme.txt` is released only on GitHub, so it updates
itself from its releases through the normal WordPress update screens. The sync renders a
per-plugin copy of `tooling/github-updater.php` (namespace `<PREFIX>\Updater`, from the
`*_VERSION` constant, so copies in different plugins never collide), sets
`Update URI: https://github.com/<owner>/<repo>` from the git remote, appends a guarded
`require` to the main file, and excludes Plugin Check's `plugin_updater` check in
checks.yml. Setting `Type: free|freemium|premium` and re-syncing removes all of it:
WordPress.org forbids off-site updates and Freemius updates premium plugins itself.

How it works: core (5.8+) skips WordPress.org for a plugin whose `Update URI` host is
`github.com` and fires `update_plugins_github.com` instead. The updater reads the
`Location` of `github.com/<repo>/releases/latest` (HEAD, no redirects, 5 s timeout; no
GitHub API, token or rate limit), builds the package URL
`releases/download/<tag>/<plugin-dir>-<version>.zip` (what release.yml always attaches),
and caches the lookup in a site transient for 6 h, or 1 h after a failure. It also answers
"View details", installs into the folder the plugin already lives in (a `-main` source
install does not get a second copy), and "Check again" on Dashboard → Updates refreshes it.

Why a synced copy rather than a Composer library (like `free_plugin_lib`): a shared class
loaded by several plugins resolves to whichever plugin loads first, so one stale copy would
run the update channel for all of them; the sync is already the fix-once, roll-out-everywhere
path; and the sync can add or remove the updater per plugin from `Type:`.

## Tests

`tests/bootstrap.php` loads the plugin on `muplugins_loaded`, fires its activation hook,
disables Action Scheduler's async runner, and sets a valid `wp_mail_from` (wp-env's tests site
is `localhost`, which PHPMailer rejects). Tests extend `WP_UnitTestCase`; mock HTTP with the
`pre_http_request` filter so the suite never touches the network. The WordPress test installer
resets core tables only, so clear plugin tables in `set_up` if tests depend on them.

Either naming convention is picked up: `tests/test-foo.php` or `tests/**/FooTest.php`.

**`wp-env start` fails with "Your local changes ... would be overwritten by checkout".** WordPress
was updated in place (`wp core update` in a container), so wp-env's core cache
(`<wp-env install-path>/WordPress`, a git checkout) holds release-package files on top of an older
tag, and wp-env's checkout of the new tag is refused, leaving only mysql running. Don't force the
checkout or `git checkout -- .`: that swaps the package for the git tree and can lose site files.
Recover by pinning core in the gitignored `.wp-env.override.json` to the tag the cache is on
(`"core": "WordPress/WordPress#<git -C <install-path>/WordPress describe --tags>"`); wp-env then
checks out its own HEAD and the site comes up on the updated version unchanged. Update WordPress
with `npx wp-env start --update` instead, as `check-wp-version.sh` says.

**`wp-env start` fails with EACCES on `wp-content/debug.log` (rootless Docker, often after a
reboot).** PHP created `debug.log` as the container uid with mode 644, which drops the ACL mask, so
the host user can't open it. The afterStart hook pre-creates `debug.log`
as the host user, or makes a container-owned one group-writable from inside the container, so it
doesn't recur. To recover a site already stuck: `docker start` its stopped `tests-wordpress` (or
`wordpress`) container, `docker exec -u $(id -u) <container> chmod 664
/var/www/html/wp-content/debug.log`, then `npx wp-env start`. If the containers were removed,
use a throwaway one on any cached image instead: `docker run --rm -u 0 -v
<install-path>/tests-WordPress/wp-content:/w wordpress:php7.4 chmod 664 /w/debug.log` (root in a
rootless container owns the subuid range, so it can). Don't sudo-delete it.

**First `wp-env start` after a sync fails with EACCES.** Docker creates the newly mapped paths
(`phpunit.xml.dist`, `tests`, `vendor`, `.htaccess`) as empty root-owned stubs in
`~/wp-env/<hash>/WordPress` and `tests-WordPress`, then can't write to them. Delete those stubs
(`sudo rm` if needed; `ls -l` shows which are root-owned and 0 bytes) and start again. It only
happens once per repo, the first time a mapping appears.

## Versioning and changelog

Version lives in the plugin header, `readme.txt` Stable tag and the `*_VERSION` constant (if
present); CI fails when they disagree. During development carry a prerelease suffix
(`1.4.0-alpha.1`); release.yml refuses to publish a version containing `-`.

Each plugin has exactly one changelog, `<plugin-dir>/changelog.txt`, in wp.org style: headings
`= X.Y.Z =`, work in progress under `= Unreleased =` at the top, typed bullets (`* Added:`,
`* Changed:`, `* Deprecated:`, `* Removed:`, `* Fixed:`, `* Security:`). It ships in the zip and
is what `update-changelog.sh` publishes to the KB. No root `CHANGELOG.md` in plugin repos;
`readme.txt`'s `== Changelog ==` may link to the KB page or repeat recent entries. This
repository's own `CHANGELOG.md` is the boilerplate project's history, not `plugin-name`'s.

No public text may describe a vulnerability (Alan, 8 Nov 2026): a security fix is only
`* Security: improved security`, and a behaviour change it brings is worded without the
security reason. That covers the changelog, KB page and GitHub releases, and commit messages
in public repos. The detail lives in YouTrack and private evidence. The deploy preconditions
check the version's section before tagging.

## Release

A plugin: `/tk-release X.Y.Z`, commit, `/tk-deploy live` (see Release pipelines). This
repository itself: move `## [Unreleased]` in `CHANGELOG.md` to the version, commit, tag. The
tag fires this repo's own release.yml.

## Rolling out a tooling change

```bash
# 1. change tooling/ here, verify on this repo
composer run check && npm test
git commit -am "tooling: ..." && git push
# 2. roll out
for repo in ~/projects/github.com/alanef/<plugin-repo> ...; do
  bin/sync-tooling.sh "$repo" && (cd "$repo" && composer update && npm install && composer run check && npm test)
done
# 3. commit and push each plugin repo, then watch its Plugin Check run
```

Before syncing a plugin that is on WordPress.org, check its `readme.txt` has `Type: free` (or
`freemium`). Without it the sync treats the plugin as GitHub-only: it adds the self-updater,
which WordPress.org forbids, and renders the GitHub-only deploy command. Several older wp.org
plugins predate the header.

## Creating a new plugin from this boilerplate

`./bin/setup-plugin.sh "Plugin Name" "plugin-slug"` renames everything and renders the standard
tooling for the new slug. Then `composer install && npm install && npm run start`.

## Plugin code guidelines

Read `AI-WORDPRESS-PLUGIN-PROMPT.md` before writing plugin code: sanitise every input, escape
every output at the last moment, nonces and capability checks on every form and AJAX handler,
unique 4+ character prefixes for functions, constants, classes and namespaces, WordPress
functions over PHP natives (`wp_remote_get` not curl), scripts and styles enqueued, and no
"WordPress" in plugin names. Composer classmap autoloading for classes.
