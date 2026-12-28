Stop at the first failure and report it. Never retry a tag push, never force
anything, never delete a tag to "try again". Use absolute paths throughout:
`CDPATH` is set on Alan's machines and sends a relative `cd` somewhere else.

```bash
P=$(git rev-parse --show-toplevel)
GIT_TERMINAL_PROMPT=0 git -C $P fetch origin --tags
V=$(grep -m1 -oP '^[ \t]*\*?[ \t]*Version:[ \t]*\K\S+' $P/__PLUGIN_DIR__/__MAIN_FILE__)
TAG=__TAG_PREFIX__$V          # this repo's tag style (pin "tag_prefix" in .tooling.json)
PREV=$(git -C $P tag -l | grep -E '^v?[0-9]+(\.[0-9]+)+$' | awk '{t=$0; sub(/^v/,"",t); print t" "$0}' | sort -V | tail -1 | cut -d' ' -f2)
KEY=$(grep -oP '^YOUTRACK_PROJECT=["'\'']?\K[A-Za-z0-9_]+' $P/.env.youtrack 2>/dev/null)
KEY=${KEY:-__YOUTRACK_PROJECT__}   # empty: YouTrack step is skipped with a note
KB="__CHANGELOG_URL__"             # KB changelog page: the changelog_url pin, else the readme's link
KB=${KB:-$(grep -m1 -oE 'https://fullworksplugins\.com/docs/[^ )"<>]*change-log[^ )"<>]*' $P/__PLUGIN_DIR__/readme.txt)}
```

Check `git -C $P remote get-url origin` names `__REPO__` before going on.

## Preconditions

All must hold, otherwise stop:

- On `__BRANCH__` and level with `origin/__BRANCH__`
  (`git -C $P rev-parse HEAD` = `git -C $P rev-parse origin/__BRANCH__`).
- The last release is in this one: when `$PREV` is set,
  `git -C $P merge-base --is-ancestor $PREV HEAD` exits 0. Otherwise the release branch never
  had `$PREV` merged back and this release would ship without its fixes; stop.
- No tracked changes: `git -C $P status --porcelain --untracked-files=no` is empty.
- Version agreement everywhere, no prerelease suffix, changelog heading in place:
  `$P/scripts/release/bump-version.sh --check $V` exits 0.
- Tag absent locally and on origin, in either style (release.yml fires on both):
  `git -C $P tag -l "$V" "v$V"` and
  `GIT_TERMINAL_PROMPT=0 git -C $P ls-remote --tags origin "refs/tags/$V" "refs/tags/v$V"` are empty.
- Tested on the current WordPress release (Alan, 8 Dec 2026): `$P/scripts/release/check-wp-version.sh --readme-only`
  exits 0 (readme `Tested up to` = its major.minor), and `TESTS_PASSED.md` has a
  `| WordPress version | tests site X; current WordPress release X; ...` row whose tests site is
  that release (older rows say `live X`, which means the same). It is WordPress's latest public
  release, not the version on our own site: for an own-site plugin, read that from the site.
  `tests site not checked` is accepted only when PHPUnit was SKIPPED (CI's fresh wp-env installs
  the current release), or when the same row's `integration suite` is the current major.minor: an
  install-wp-tests.sh suite loads its own WordPress copy, so that value is the version the tests
  actually ran on, even with wp-env stopped.
  A plugin with its own marker script must add that row by calling `check-wp-version.sh`.
- `$P/.sdlc/releases/$V/RELEASE_NOTES.md` exists (from `/tk-release $V`).
- `$P/.sdlc/releases/$V/TESTS_PASSED.md` exists, and its commit
  `C=$(grep -oP '^\*\*Commit:\*\* \K[0-9a-f]+' $P/.sdlc/releases/$V/TESTS_PASSED.md)`
  is an ancestor of HEAD (`git -C $P merge-base --is-ancestor $C HEAD`) with no plugin
  code changed since
  (`git -C $P diff --quiet $C HEAD -- __PLUGIN_DIR__/ ':!__PLUGIN_DIR__/changelog.txt'`).
  Otherwise re-run `$P/scripts/release/run-tests-and-mark.sh $V`. If the marker shows
  PHPUnit `SKIPPED`, say so to the user when asking for confirmation.
- **Surface gate** (Alan: every rendering surface, admin and anonymous, low and high PHP,
  before any release). Applies when the plugin has a surface runner
  (`$P/tests/surfaces/surface-gate.sh` exists); otherwise note "no surface runner" and go on.
  `$P/.sdlc/releases/$V/SURFACES_PASSED.md` (written by `surface-gate.sh <conf> --release $V`)
  must have a passing row on PHP 7.x and one on PHP 8.x, each from a commit that is an
  ancestor of HEAD with only version strings changed in plugin code since (as for the alpha
  sign-off, so a run on the alpha counts). This must print `7 8`:

  ```bash
  S=$P/.sdlc/releases/$V/SURFACES_PASSED.md
  [ -f $S ] && awk -F' *\\| *' '/^\| [0-9]{4}-/{print $3, $4}' $S | while read c php; do
    git -C $P merge-base --is-ancestor $c HEAD 2>/dev/null || continue
    git -C $P diff -U0 $c HEAD -- __PLUGIN_DIR__/ ':!__PLUGIN_DIR__/changelog.txt' ':!__PLUGIN_DIR__/readme.txt' \
      | grep -E '^[+-]' | grep -vE '^(\+\+\+|---) ' | grep -vE "Version:|_VERSION|'version'|\"version\"" \
      | grep -vE '^[+-]#: |^[+-]"POT-Creation-Date: ' | grep -q . || echo ${php%%.*}
  done | sort -u | xargs
  ```

  Anything else: **stop**, say `NO SURFACE GATE PASS for $V` on its own line and which PHP is
  missing, and re-run the gate on HEAD with `--release $V`. There is no override.
- `$P/.sdlc/releases/$V/DEPENDENCY_AUDIT.md` exists (from `scripts/release/check-dependencies.sh`).
- **KB changelog page.** Every plugin published on wordpress.org has a knowledge base with at
  least a changelog article, and its `readme.txt` links to that article instead of carrying the
  changelog (Alan, 28 Dec 2026). For such a plugin both must hold:
  - `$KB` is not empty. If it is, **stop** and say `NO KB CHANGELOG PAGE` on its own line.
  - the readme's `== Changelog ==` section holds the link and no version entries. This must
    print nothing:
    `awk 'tolower($0)~/^== *changelog *==/{f=1;next} /^==[^=]/{f=0} f && /^= *v?[0-9]/' $P/__PLUGIN_DIR__/readme.txt; grep -qF "$KB" $P/__PLUGIN_DIR__/readme.txt || echo "readme does not link to the KB changelog"`.
    If it prints anything, **stop**.

  Continue past either only on an explicit yes that accepts it for this release (an urgent fix,
  say), and repeat it in the final report. For a plugin that is not on wordpress.org, an empty
  `$KB` is only noted: "no KB changelog page". If `$KB` is set, `$P/.env.wordpress` must exist and set
  both `WP_POST_ID` and `CHANGELOG_FILE`:
  `grep -qE '^(export )?WP_POST_ID=.+' $P/.env.wordpress && grep -qE '^(export )?CHANGELOG_FILE=.+' $P/.env.wordpress`.
  If not, **stop** and tell the user, on its own line:
  `CHANGELOG PAGE WILL NOT BE UPDATED: no .env.wordpress (page: $KB)` (or name the missing
  key). The file is gitignored and is lost when a repo is re-cloned or moved; a release
  without it ships with a stale public changelog. Continue only on an explicit yes that
  accepts this, and remember it for the final report.
- **No vulnerability detail in the public changelog** (Alan, 8 Nov 2026). The changelog is
  public, and many sites update late, so it must not say what a vulnerability fixed in this
  release was or how it worked. Every security fix is the one bullet
  `* Security: improved security`. This check must print nothing:
  `awk -v h="= $V =" '$0==h{f=1;next} /^= /{f=0} f && /^\* Security:/ && $0!="* Security: improved security"' $P/__PLUGIN_DIR__/changelog.txt`.
  Then read every bullet in the section. A behaviour change can stay, worded without its
  security reason, but stop on any that names an attack, an attacker's role, a payload, or
  where the hole was (for example XSS, injection, bypass, a Contributor could, `<script>`).
- The latest `checks.yml` run on `__BRANCH__` is for HEAD and succeeded:
  `gh run list -R __REPO__ --workflow checks.yml --branch __BRANCH__ --limit 1 --json headSha,status,conclusion`
  shows `headSha` = HEAD, `completed`, `success`.

Then show the user: `$PREV..HEAD` (`git -C $P log --oneline $PREV..HEAD`; no tags yet
means `$PREV` is empty, so show `git -C $P log --oneline -20` and say it is a first release), the issue ids
in range, the `= $V =` section of `__PLUGIN_DIR__/changelog.txt`, and exactly what the next
step will publish. **Ask for explicit confirmation before tagging.** Anything other than a
clear yes means stop.
