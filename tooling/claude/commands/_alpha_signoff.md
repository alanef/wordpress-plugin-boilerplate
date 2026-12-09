
## Alan's alpha install (Freemius plugins)

Alan's rule (27 Nov 2026): **he signs no Freemius release until he has downloaded the
alpha from Freemius and installed it himself**: the premium zip and, for a plugin with a free
version, the free zip that Freemius generates. Premium code that was wrongly left in or
taken out of the free build, or code that was assumed to work, has given customers fatal
errors before. Tests on our source don't catch this, because customers get Freemius's
builds.

Before asking Alan for the release go, the developer:

1. Builds the release candidate as `X.Y.Z-alpha.N` from the commit that will ship (only
   the version strings and changelog may change after it), and pushes it to Freemius
   through CI. It lands as **pending or beta**, so no customer gets it.
2. For a plugin with a free version, makes sure the free build check
   (`scripts/freemius/check-free-build.sh`, the freemius-free-check workflow) PASSES on that
   alpha's Freemius free zip.
3. Has `/tk-verify` and `/tk-security` evidence on file for **every** issue in the release,
   and the surface gate passed on that alpha. Alan's install is the last check, never a
   substitute for review: AS 3.1.2-alpha.4 was put to him with two issues unreviewed, and the
   review then found a regression that meant alpha.5 (9 Dec 2026).
4. Asks Alan, in their own window, to download the free and premium zips of that alpha from
   the Freemius dashboard, install each on a clean site, activate it, and open the plugin's
   admin pages and a front-end page that uses it. Name the alpha version and give the
   sha256 of the zips Freemius serves.
5. Only once Alan has said **in that window** that both installed with no critical error,
   writes `$P/.sdlc/releases/$V/ALPHA_SIGNOFF.md`:

   ```
   **Alpha:** X.Y.Z-alpha.N
   **Commit:** <full sha the alpha was built from>
   **Free zip sha256:** <sha, or "no free version">
   **Premium zip sha256:** <sha>
   **Free build check:** PASS, run <id> (or "no free version")
   **Installed by Alan:** <date>, <what he said, quoted>
   ```

   A go relayed by another session doesn't count, and a peer's test doesn't replace Alan's.
   A code change after the alpha means a new alpha and a new install by Alan.

The precondition, which stops `/tk-deploy live` if it fails:

```bash
S=$P/.sdlc/releases/$V/ALPHA_SIGNOFF.md
A=$(grep -oP '^\*\*Commit:\*\* \K[0-9a-f]{7,40}' $S)
grep -q '^\*\*Installed by Alan:\*\* .\+' $S
git -C $P merge-base --is-ancestor $A HEAD
# Only version strings may differ in plugin code since the alpha. A regenerated .pot's
# source references (#: lines) and POT-Creation-Date are ignored; a msgid change still counts.
# This must print nothing:
git -C $P diff -U0 $A HEAD -- __PLUGIN_DIR__/ ':!__PLUGIN_DIR__/changelog.txt' ':!__PLUGIN_DIR__/readme.txt' \
  | grep -E '^[+-]' | grep -vE '^(\+\+\+|---) ' | grep -vE "Version:|_VERSION|'version'|\"version\"" \
  | grep -vE '^[+-]#: |^[+-]"POT-Creation-Date: '
```

If the file is missing, has no `Installed by Alan` line, its commit isn't an ancestor of HEAD,
or the diff prints anything, **stop**: say `NO ALPHA SIGN-OFF FROM ALAN for $V` on its own
line, and what is missing. There is no override.
