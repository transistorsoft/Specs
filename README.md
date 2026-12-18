# Transistor Software CocoaPods Specs

CocoaPods trunk has accepted no new podspecs since December 2, 2026. New versions of Transistor Software's pods are
published here instead, starting with TSLocationManager 4.9.2.

Apps that build with Swift Package Manager don't need this repo.

## CocoaPods

Add both sources at the top of your `Podfile`. Keep the CocoaPods CDN: your app's other pods still come from it.

```ruby
source 'https://specs.transistorsoft.com/'
source 'https://cdn.cocoapods.org/'
```

Then run `pod update TSLocationManager` once.

If you added a `pod 'TSLocationManager', :podspec => '…'` line earlier, remove it: it pins that one version.

`https://specs.transistorsoft.com/` is a CocoaPods CDN, like trunk's: `pod` downloads only the index files and
podspecs it needs, over HTTPS, instead of cloning a git repo.

### The git URL still works

`source 'https://github.com/transistorsoft/Specs.git'` serves the same podspecs and will keep working. You don't
have to change it. The CDN is faster on CI and on fresh machines (no clone), and it never reports
"out-of-date source repos": `pod` checks it for new versions on `pod install --repo-update` or `pod repo update`,
as it does trunk.

### Moving from the git URL to the CDN

1. In your `Podfile`, replace `source 'https://github.com/transistorsoft/Specs.git'` with
   `source 'https://specs.transistorsoft.com/'`. Keep `source 'https://cdn.cocoapods.org/'`. List the git URL and
   the CDN together only if you have to: `pod` then sees every version twice and prints "Found multiple
   specifications".
2. Run `pod update TSLocationManager TSBackgroundFetch`.

`pod install` alone keeps working, but a `Podfile.lock` remembers where each pod came from, so it keeps taking
those two pods from the git URL until you update them. After the update, `Podfile.lock` lists them under
`https://specs.transistorsoft.com/` in `SPEC REPOS`, and their `SPEC CHECKSUMS` change: the CDN serves the same
podspec as JSON. Commit the new `Podfile.lock`.

## Expo

With `expo-build-properties`, add this entry to `ios.extraPods` in your app config, then run `npx expo prebuild`:

```json
{ "name": "TSLocationManager", "source": "https://specs.transistorsoft.com/" }
```

The git URL, `https://github.com/transistorsoft/Specs.git`, works here too.

## Troubleshooting

- **`None of your spec sources contain a spec satisfying the dependency: TSLocationManager (~> 4.x.0)`.**
  The source line is missing, or your copy of its index predates the release. Run `pod repo update`, or
  `pod install --repo-update`.
- **`Unable to find a specification for TSBackgroundFetch` (or another pod).** The `Podfile` has a `source`
  line but not `source 'https://cdn.cocoapods.org/'`. With any `source` line, `pod` stops adding trunk by itself.
- **`[!] Found multiple specifications for TSBackgroundFetch (4.2.1)`.** A warning, not an error: trunk and this
  repo both have TSBackgroundFetch 4.2.1, with the same content. `pod` takes it from whichever source is listed
  first.
- **`CocoaPods could not find compatible versions for pod "TSLocationManager"` right after switching sources.**
  `Podfile.lock` pins the old version: run `pod update TSLocationManager`.
- **`pod repo list` shows a repo named `transistorsoft-1`.** Both the git URL and the CDN were added on this
  machine; `pod` names them `transistorsoft` and `transistorsoft-1`. It's harmless. Remove the one you no longer
  use with `pod repo remove <name>`.

## Contact

info@transistorsoft.com

---

# Maintainers

## Architecture

```
pod repo push transistorsoft …            (publish-ios.sh, unchanged)
        │  commits <Pod>/<version>/<Pod>.podspec to master
        ▼
github.com/transistorsoft/Specs  ──────────────▶  git source (customers on the .git URL)
        │  push to master touching a podspec
        ▼
.github/workflows/cdn.yml
   build    .cdn/build.rb  → the whole CDN, regenerated from every podspec
            rake test      → generator tests
            .cdn/verify.rb → serves the site locally, reads every pod and version back through
                             CocoaPods' own CDN client, compares with the git podspecs
   deploy   actions/configure-pages → actions/deploy-pages (GitHub Pages, github-pages environment)
   smoke    .cdn/smoke-test.sh against the deployed URL: curl, pod repo add-cdn, pod repo update, pod install
        ▼
https://specs.transistorsoft.com/  ─────────────▶  CDN source (customers on the CDN URL)
```

The git repo is the only source of truth. The CDN is a build artifact: it is never committed, and every deploy
rebuilds it from scratch, so deleting or fixing a podspec in git fixes the CDN on the next run.

What the CDN serves (the layout cocoapods-core's `CDNSource` reads, and that `cdn.cocoapods.org` publishes):

| File | Content |
|---|---|
| `CocoaPods-version.yml` | `min`, `last`, `prefix_lengths: [1, 1, 1]`. `pod` calls a URL a CDN only if this file has `last:`; otherwise it tries to `git clone` it. |
| `all_pods.txt` | Every pod name. |
| `all_pods_versions_<a>_<b>_<c>.txt` | One line per pod in that shard: `TSLocationManager/4.10.0/4.9.2/4.9.3`. `<a><b><c>` are the first three hex digits of the MD5 of the pod name (TSLocationManager: `f_8_e`, TSBackgroundFetch: `c_4_1`, the same shards trunk uses). A pod whose shard file is missing (404) is simply not in this source. |
| `deprecated_podspecs.txt` | Paths of podspecs marked deprecated; empty today. `pod repo update` fails if it is missing. |
| `Specs/<a>/<b>/<c>/<Pod>/<version>/<Pod>.podspec.json` | Each podspec, converted with cocoapods-core's `Specification#to_pretty_json`: byte-for-byte what trunk stored for TSBackgroundFetch 4.2.1. |
| `index.html` | A page for people who open the URL in a browser. |

The tooling lives in `.cdn/`, a hidden folder, on purpose. This repo has no `Specs/` folder, so `pod` reads every
non-hidden folder at the root as a pod: a `scripts/` folder would appear to customers on the git URL as a pod
named `scripts`, and `pod search` would fail on it. For the same reason `CocoaPods-version.yml` exists only in
the generated site, never in the repo. `rake test` checks both.

## Publishing a release

Nothing changes. `publish-ios.sh` (or `pod repo push transistorsoft <Pod>.podspec --skip-import-validation
--allow-warnings --no-overwrite`) commits the podspec to master. The push starts the **CDN** workflow, and the
new version is on `https://specs.transistorsoft.com/` when it finishes, usually within two minutes. GitHub
Pages caches files for up to 10 minutes (`cache-control: max-age=600`). Customers see it after
`pod repo update` or `pod install --repo-update`.

To rebuild without a new podspec (after a fix in `.cdn/`, or to redeploy): **Actions → CDN → Run workflow** on
`master`.

## Working on the generator

Needs Ruby 3.3 and Bundler.

```bash
cd .cdn
bundle install
bundle exec ruby build.rb        # writes .cdn/_site (git-ignored)
bundle exec rake test            # generator tests
bundle exec ruby verify.rb       # validates .cdn/_site against the repo
bundle exec ruby serve.rb        # serves .cdn/_site at http://127.0.0.1:8765/ (ETags and 304s, like Pages)
bundle exec ./smoke-test.sh http://127.0.0.1:8765/   # in a second terminal
```

`build.rb` refuses a podspec whose name or version doesn't match its folder, a podspec that doesn't load, and a
root folder with no versions in it. Two builds from the same podspecs are byte-identical (`build.rb` prints a
digest of the site).

Pinned: CocoaPods 1.16.2 in `.cdn/Gemfile.lock`; every action in `cdn.yml` by commit SHA.

## One-time setup: GitHub Pages and DNS

In this order, so the subdomain is never pointed at GitHub before this repo claims it.

1. **Verify the domain for the organization** (recommended; stops another GitHub account from claiming
   `specs.transistorsoft.com`). Organization **Settings → Pages → Add a domain** → `transistorsoft.com`. GitHub
   shows a TXT record. In Namecheap (**Domain List → transistorsoft.com → Manage → Advanced DNS → Add New
   Record**): type **TXT Record**, host `_github-pages-challenge-transistorsoft`, value as GitHub shows it, TTL
   Automatic. Back in GitHub, **Verify**. Verifying `transistorsoft.com` also covers `specs.transistorsoft.com`.
2. **Turn on Pages for this repo.** Repository **Settings → Pages → Build and deployment → Source: GitHub
   Actions**.
3. **Set the custom domain.** Same page, **Custom domain**: `specs.transistorsoft.com` → **Save**. With an
   Actions-deployed site there is no `CNAME` file; this setting is the whole configuration.
4. **Add the DNS record** in Namecheap Advanced DNS → **Add New Record**:

   | Type | Host | Value | TTL |
   |---|---|---|---|
   | CNAME Record | `specs` | `transistorsoft.github.io.` | Automatic |

   Delete any other record for `specs` first (A, AAAA, URL Redirect). The value is the organization's Pages host,
   without `/Specs`. Don't add a wildcard (`*`) record. If `transistorsoft.com` has CAA records, one must allow
   `letsencrypt.org`.
5. **Check DNS:** `dig specs.transistorsoft.com +noall +answer` should show
   `specs.transistorsoft.com. … CNAME transistorsoft.github.io.`. The Pages settings page shows "DNS check
   successful".
6. **Enforce HTTPS** on the same page once the checkbox is available (GitHub provisions the certificate; this can
   take up to 24 hours, usually minutes).
7. **Deploy:** merge to master, or **Actions → CDN → Run workflow**. The `github-pages` environment that Pages
   creates allows deployments from `master` only; keep that rule.

## Post-deployment smoke test

The workflow's **smoke** job runs this after every deploy. To run it by hand (macOS or Linux; uses a throwaway
CocoaPods home, so `~/.cocoapods` is untouched):

```bash
cd .cdn && bundle exec ./smoke-test.sh https://specs.transistorsoft.com/
```

Or step by step, with a customer's tools:

```bash
curl -fsS https://specs.transistorsoft.com/CocoaPods-version.yml
curl -fsS https://specs.transistorsoft.com/all_pods.txt
curl -fsS https://specs.transistorsoft.com/all_pods_versions_f_8_e.txt          # TSLocationManager/4.10.0/…
curl -fsS https://specs.transistorsoft.com/Specs/f/8/e/TSLocationManager/4.10.0/TSLocationManager.podspec.json
curl -sI  https://specs.transistorsoft.com/all_pods_versions_0_0_0.txt | head -1  # 404: not in this source
curl -sI  http://specs.transistorsoft.com/ | grep -i location                     # redirects to https once enforced

export CP_HOME_DIR="$(mktemp -d)"        # a throwaway CocoaPods home
pod repo add-cdn transistorsoft https://specs.transistorsoft.com/
pod repo update transistorsoft
pod repo list                            # transistorsoft - Type: CDN

# In an app whose Podfile starts with both source lines and has pod 'TSLocationManager', '~> 4.10.0':
pod install --repo-update
grep -A3 'SPEC REPOS' Podfile.lock       # TSLocationManager under https://specs.transistorsoft.com/
```

## Rollback

- **A bad podspec:** `git revert` its commit on master (or fix it and push). The workflow rebuilds and redeploys
  the whole CDN from the corrected repo, and the git URL gets the same fix.
- **A bad deploy from a tooling change:** revert the `.cdn/` change, or open the last good **CDN** run in
  Actions and **Re-run all jobs**: it rebuilds from that run's commit and redeploys.
- **The CDN is down or wrong and can't be fixed quickly:** tell customers to switch their `source` line back to
  `https://github.com/transistorsoft/Specs.git`, which never depends on the CDN. To take the CDN offline,
  **Settings → Pages → Unpublish site**; keep the custom domain set (and the domain verified) so nobody else can
  claim `specs.transistorsoft.com`.
- **Removing the CDN entirely:** delete `.github/workflows/cdn.yml`, unpublish, then remove the CNAME record in
  Namecheap and the custom domain in Settings, in that order. The git URL is unaffected throughout.

## Troubleshooting the CDN

- **The workflow didn't run after `pod repo push`.** It runs only when a `*/*/*.podspec(.json)`, `.cdn/` or the
  workflow file changes on master. Run it by hand from Actions.
- **`build.rb: … declares X 1.2.3, but sits in X/1.2.4/`.** The podspec in that folder names another version.
  Fix the file; the deploy stays on the previous site until then.
- **`build.rb: scripts/ holds no version folders`.** A non-hidden folder at the repo root is a pod to `pod`. Move
  it under `.cdn/` or another hidden folder.
- **Deploy fails with "Get Pages site failed" or "Not Found".** Pages isn't enabled with Source: GitHub Actions
  (setup step 2).
- **Deploy is refused by the environment.** The `github-pages` environment only allows `master`.
- **The site is live but HTTPS fails.** The certificate is still being issued, or DNS doesn't point at
  `transistorsoft.github.io`. Check with `dig`; in Settings → Pages, remove and re-add the custom domain to
  restart the certificate.
- **A customer gets an old index.** GitHub Pages caches for 10 minutes, and `pod` caches the index in
  `~/.cocoapods/repos/<name>` until `pod repo update`.
