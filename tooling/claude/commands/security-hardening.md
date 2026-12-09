<!-- Managed by wordpress-plugin-boilerplate/tooling (security-hardening.md) - fix there first, then run bin/sync-tooling.sh -->
# Security hardening review: __PLUGIN_NAME__

A whole-plugin review to find and fix every security weakness a researcher could report,
before anyone else finds it. Run it on a schedule, after a security report in any plugin, and
before a major release. Work only in a local environment (wp-env). Never test against a live
or customer site.

Arguments: `$ARGUMENTS` (optional: a path or area to concentrate on; the default is the whole
plugin in `__PLUGIN_DIR__/`).

## Goal

Find each weakness, prove it, and fix it **by pattern**: once you find one instance of a class,
search the whole plugin for every other instance. Rank findings by the lowest role that can
exploit them: unauthenticated, subscriber, contributor, author, editor, admin. Researchers
report anything reachable by contributor or below, so concentrate there.

## Step 1: map every entry point before reading any logic

List each one with file:line:

- `wp_ajax_*` and `wp_ajax_nopriv_*` actions
- `register_rest_route`: check each `permission_callback`, and flag `__return_true` and
  missing ones
- `admin_post_*` and `admin_post_nopriv_*`
- `init`, `admin_init`, `template_redirect` and `wp_loaded` handlers that read `$_GET`,
  `$_POST`, `$_REQUEST` or `$_COOKIE`. `admin_init` runs for unauthenticated admin-ajax
  requests.
- Shortcodes, block render callbacks and block attributes, widgets
- Cron hooks, webhooks, custom query vars and rewrite endpoints
- File uploads, imports and exports
- Abilities API registrations, WP-CLI commands, XML-RPC methods
- PHP files that can be requested directly (check for a `defined( 'ABSPATH' )` guard)

## Step 2: check each entry point against these classes

1. **Authorisation**
   - `current_user_can()` with the right capability, and a per-object check where needed
     (`edit_post` with the ID, not just `edit_posts`).
   - `is_admin()` is not an authorisation check.
   - A nonce is not an authorisation check.
2. **CSRF**
   - Every state change verifies a nonce: `check_admin_referer`, `check_ajax_referer` or
     `wp_verify_nonce`.
   - Nothing changes state on GET without a nonce.
3. **Stored and reflected XSS**
   - Escape late, at output: `esc_html`, `esc_attr`, `esc_url`, `esc_textarea`,
     `wp_kses_post`, and `wp_json_encode` for JS.
   - Shortcode and block attributes are attacker-controlled by contributors. This is the most
     commonly reported class.
   - Also check: admin notices that echo request values, `add_query_arg` and
     `remove_query_arg` output without `esc_url`, `$_SERVER['PHP_SELF']` and `REQUEST_URI`,
     and option values echoed raw in settings pages.
   - In JavaScript, check `innerHTML`, jQuery `.html()`, and URLs built from user data.
4. **SQL injection**
   - `$wpdb->prepare` on every query that contains a variable.
   - `ORDER BY`, column names and `LIMIT` come from allowlists.
   - `LIKE` uses `$wpdb->esc_like`. `IN` lists use placeholders.
5. **Privilege escalation**
   - `update_option` or `update_user_meta` with a key the user controls.
   - `wp_update_user` or `wp_insert_user` with user-supplied role or capability fields.
   - `register_setting` without a `sanitize_callback`.
   - Options or meta exposed through `show_in_rest`.
6. **Information disclosure**
   - Private, draft, password-protected or other users' content reachable through shortcodes,
     blocks, REST or AJAX by post ID.
   - Emails, IPs, tokens or settings in public responses.
   - Debug or log files in web-readable paths with predictable names.
   - Export files left in uploads.
   - Usernames exposed where they need not be.
7. **Files**
   - Path traversal in `include`, `require`, `readfile`, `file_get_contents` and `unlink`.
   - Upload checks on extension and real MIME type (`wp_check_filetype_and_ext`,
     `wp_handle_upload`). Plugin upload directories have `index.php` and deny rules.
   - Zip extraction paths.
8. **SSRF and redirects**
   - User-supplied URLs fetched with `wp_safe_remote_get` or `wp_safe_remote_post`.
   - Redirects use `wp_safe_redirect`, or an allowlist.
9. **Object injection**
   - No `unserialize` or `maybe_unserialize` on anything a user or remote party can
     influence. Use JSON.
10. **Injection elsewhere**
    - Email header injection through `wp_mail` headers built from input.
    - CSV formula injection in exports (prefix cells starting with `=` `+` `-` `@`).
11. **Abuse of unauthenticated endpoints**
    - nopriv actions that send email, write data or call paid APIs without rate limiting or a
      nonce.
    - Enumeration of users or records.
12. **Secrets and randomness**
    - Tokens from `wp_generate_password` or `random_bytes`.
    - Comparisons with `hash_equals`.
    - No keys or credentials in the code or the shipped zip.
13. **Paid features, for freemium plugins**
    - Premium-only actions must be enforced on the server, not just hidden in the UI.
    - Check the Freemius free build too (`scripts/freemius/`, where present).
14. **Multisite**
    - `unfiltered_html` and super-admin assumptions.
    - Network options writable by site admins.
15. **Dependencies and packaging**
    - `scripts/release/check-dependencies.sh`, plus `npm audit` on shipped JS.
    - Update or remove vulnerable vendored libraries.
    - The release zip (built through `.distignore`) carries no tests, dev tools, `.git`,
      source maps, debug scripts or example configs.

## Step 3: search mechanically as well as by reading

- Run `composer run check` (PHPCS with the WordPress standard and the WordPress.Security
  sniffs). Treat every `phpcs:ignore` on a security sniff as suspect, and justify or remove
  each one.
- Run Plugin Check (`wp plugin check __PLUGIN_DIR__` in wp-env).
- Grep at least for: `$_GET`, `$_POST`, `$_REQUEST`, `$_COOKIE`, `$_SERVER`, `$_FILES`,
  `wp_ajax_nopriv`, `permission_callback`, `__return_true`, `->query(`, `->get_results(`,
  `->get_var(`, `->get_row(`, `unserialize`, `include`, `require`, `file_get_contents`,
  `unlink`, `move_uploaded_file`, `wp_remote_`, `wp_redirect`, `update_option`,
  `update_user_meta`, `wp_update_user`, `echo`, `print`, `innerHTML`, `.html(`, `eval`,
  `base64_decode`, `extract(`.

## Step 4: prove, fix, test

- Reproduce each finding locally at the lowest role that can exploit it before you fix it.
- Write a test that fails before the fix and passes after it.
- Make the smallest fix that closes the class. Do not change unrelated behaviour, remove
  features or add new ones.
- If a fix changes behaviour users will notice, flag it to the PLUGINS Manager before merging.
- Each class found gets a YouTrack issue and goes through `/tk-verify` and `/tk-security`.
  Consent, payment, credential and deletion changes also get the `second-reader` review.
- Re-run the full test suite, then check every rendering surface as both admin and an
  anonymous visitor, on the lowest and highest supported PHP versions and the live WordPress
  version.

## Step 5: disclosure discipline (strict)

- Record the detail privately only, in YouTrack or private evidence: location, class, minimum
  role, severity, proof, fix and test. Not in `.sdlc/` if the repository is public.
- Public text says nothing about what the weakness was or how it worked. That covers the
  changelog, readme, release notes, public commit messages and code comments. The changelog
  line is only `* Security: improved security`. Word any behaviour change it brings without
  giving the reason.
- No new comments in shipped code that describe an attack.
- No customer notices and no reporter credit come from this review.

## Output

1. The entry-point map.
2. A private findings table (in YouTrack, not in public files): ID, file:line, class, minimum
   role, severity, status, test name.
3. The classes you checked and found clean, so the coverage can be seen.
4. What you could not verify, and why.

Done means every entry point is mapped and checked against every class, all findings are fixed
with tests, the scans are clean or each exception is justified, and the release zip is checked.
Report the summary (counts by class and minimum role, no detail) to the PLUGINS Manager.
