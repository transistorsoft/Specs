#!/usr/bin/env bash
# End-to-end check of a deployed (or locally served) CDN, with the tools customers use.
#
#   .cdn/smoke-test.sh [URL] [POD]
#
#   URL  defaults to https://specs.transistorsoft.com/
#   POD  defaults to TSLocationManager
#
# 1. curl: the protocol files, the newest podspec, a 404 for a pod that isn't there.
# 2. pod repo add-cdn + pod repo update against it.
# 3. pod install in a throwaway app whose Podfile lists this source and trunk, as customers will,
#    and Podfile.lock must take POD's newest version from this source and its dependencies from
#    wherever they live.
#
# Everything happens in a temp folder with its own CocoaPods home (CP_HOME_DIR, unless you set
# one), so your ~/.cocoapods is untouched. Needs curl, ruby and pod (run it through `bundle exec` in .cdn/ to
# use the pinned CocoaPods). Exits non-zero on the first failure.

set -euo pipefail

URL="${1:-https://specs.transistorsoft.com/}"
URL="${URL%/}/"
POD="${2:-TSLocationManager}"
POD_CMD="${POD_CMD:-pod}"
export LANG="${LANG:-en_US.UTF-8}" LC_ALL="${LC_ALL:-en_US.UTF-8}"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cdn-smoke.XXXXXX")"
# A CP_HOME_DIR you set is used as is; otherwise a fresh one in the temp folder.
export CP_HOME_DIR="${CP_HOME_DIR:-$WORK/cocoapods-home}"
trap 'rm -rf "$WORK"' EXIT
ROOT_FLAG=()
[ "$(id -u)" = 0 ] && ROOT_FLAG=(--allow-root)

step() { printf '\n==> %s\n' "$*"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
md5() { if command -v md5sum >/dev/null; then printf %s "$1" | md5sum | cut -c1-3; else printf %s "$1" | md5 | cut -c1-3; fi; }

step "curl $URL"
curl -fsS "${URL}CocoaPods-version.yml" -o "$WORK/version.yml" || fail "CocoaPods-version.yml not served"
grep -q '^last: ' "$WORK/version.yml" || fail "CocoaPods-version.yml has no last: (pod would treat the URL as git)"
grep -q '^- 1$' "$WORK/version.yml" || fail "CocoaPods-version.yml has no prefix_lengths"
curl -fsS "${URL}all_pods.txt" | grep -qx "$POD" || fail "$POD missing from all_pods.txt"
curl -fsS -o /dev/null "${URL}deprecated_podspecs.txt" || fail "deprecated_podspecs.txt not served"

H="$(md5 "$POD")"
SHARD="${H:0:1}_${H:1:1}_${H:2:1}"
LINE="$(curl -fsS "${URL}all_pods_versions_${SHARD}.txt" | grep "^${POD}/")" || fail "$POD missing from all_pods_versions_${SHARD}.txt"
VERSION="$(printf %s "$LINE" | tr '/' '\n' | tail -n +2 | ruby -e 'puts STDIN.read.split.max_by { |v| Gem::Version.new(v) }')"
echo "$POD: shard $SHARD, versions ${LINE#*/}, newest $VERSION"

SPEC_URL="${URL}Specs/${H:0:1}/${H:1:1}/${H:2:1}/${POD}/${VERSION}/${POD}.podspec.json"
curl -fsS "$SPEC_URL" | ruby -rjson -e 'j = JSON.parse(STDIN.read); abort "bad podspec #{j["name"]} #{j["version"]}" unless j["name"] == ARGV[0] && j["version"] == ARGV[1]; puts "podspec OK: #{j["name"]} #{j["version"]}, source #{j["source"].values.first}"' "$POD" "$VERSION" \
  || fail "$SPEC_URL"
CODE="$(curl -sS -o /dev/null -w '%{http_code}' "${URL}Specs/0/0/0/TSNoSuchPod/1.0.0/TSNoSuchPod.podspec.json")"
[ "$CODE" = 404 ] || fail "a missing podspec answered $CODE, not 404"
echo "missing podspec: 404 OK"
if [[ "$URL" == https://* ]]; then
  curl -fsSI "${URL}all_pods.txt" | grep -iE '^(etag|cache-control|last-modified):' || true
fi

step "pod repo add-cdn / pod repo update"
"$POD_CMD" repo add-cdn smoke "$URL" "${ROOT_FLAG[@]}"
"$POD_CMD" repo update smoke "${ROOT_FLAG[@]}"
"$POD_CMD" repo list "${ROOT_FLAG[@]}" | grep -A3 '^smoke' || fail "repo not listed"
"$POD_CMD" repo remove smoke "${ROOT_FLAG[@]}"

step "pod install (this source + trunk)"
mkdir -p "$WORK/app" && cd "$WORK/app"
ruby -rxcodeproj -e 'p = Xcodeproj::Project.new("App.xcodeproj"); p.new_target(:application, "App", :ios, "15.0"); p.save'
cat > Podfile <<EOF
source '${URL}'
source 'https://cdn.cocoapods.org/'

platform :ios, '15.0'
target 'App' do
  pod '${POD}', '${VERSION}'
end
EOF
"$POD_CMD" install "${ROOT_FLAG[@]}"
cat Podfile.lock
grep -q "^  - ${POD} (${VERSION})" Podfile.lock || fail "Podfile.lock does not have ${POD} ${VERSION}"
ruby -ryaml -e 'l = YAML.load_file("Podfile.lock"); repo = l["SPEC REPOS"].find { |_, pods| pods.include?(ARGV[1]) }&.first
  abort "#{ARGV[1]} came from #{repo.inspect}, not #{ARGV[0]}" unless repo == ARGV[0]
  puts "#{ARGV[1]} resolved from #{repo}"' "$URL" "$POD"
[ -d "Pods/${POD}" ] || fail "Pods/${POD} was not downloaded"

step "pod install --repo-update (second run, cached source)"
"$POD_CMD" install --repo-update "${ROOT_FLAG[@]}" >/dev/null

printf '\nSmoke test passed: %s serves %s %s and resolves alongside trunk.\n' "$URL" "$POD" "$VERSION"
