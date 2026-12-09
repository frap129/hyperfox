#!/bin/sh
set -eu

version=$1
release=$2

# Patch checksums of third_party patched crates
sed -i 's/017b37be9f14f7343231ed59981251e01c73daa1711e7083037f48b780b26c58/f600a70b78e78691a74234d73ef6153b87955d4fb789ce99ae8fbd0fe409524f/g' third_party/rust/glean-core/.cargo-checksum.json
sed -i 's/521584af38784f8d65f677b37d668258135080c329ca998c58e9f8aaf2810241/45ccc61ec2b68e31386ef972581b58d59fe81fcf909df887286b8b55d64b9bcb/g' third_party/rust/glean-core/.cargo-checksum.json

# Have all pings follow the datareporting preference
find . -type f -name '*.yaml' -exec sed -i 's/follows_collection_enabled: false/follows_collection_enabled: true/g' {} +

# Remove OpenAI integration
rm -vf toolkit/components/ml/content/backends/OpenAIPipeline.mjs
rm -vrf toolkit/components/ml/vendor/openai/

# Add our display versioning for MOZ_PKG_VERSION
sed -i "s/^export MOZ_PKG_VERSION=.*/export MOZ_PKG_VERSION=${version}-${release}/" ../assets/mozconfig.new

# Create the right mozconfig file..
cp -v ../assets/mozconfig.new mozconfig

# Copy branding files..
cp -vr ../themes/browser/ .

# Copy our patch icons
cp -v ../assets/icons/* browser/themes/shared/icons/

# Copy the right search-config.json-v2 file and search-config-icons file
cp -v ../assets/search-config-v2.json services/settings/dumps/main/search-config-v2.json
cp -v ../assets/search-config-icons.json services/settings/dumps/main/search-config-icons.json

# Add mojeek
cp -v ../assets/2c4b8834-030c-4097-a887-c7506689095c services/settings/dumps/main/search-config-icons
cp -v ../assets/2c4b8834-030c-4097-a887-c7506689095c.meta.json services/settings/dumps/main/search-config-icons

# Copy our public signing keys
cp -v ../assets/marsigner.der toolkit/mozapps/update/updater/release_primary.der
cp -v ../assets/marsigner2.der toolkit/mozapps/update/updater/release_secondary.der

# Copy `about:librewolf` pages
cp -v ../assets/librewolf.html toolkit/content/librewolf.html
cp -v ../assets/aboutLibreWolf.css toolkit/content/aboutLibreWolf.css

# Apply most recent `settings` repository files.
mkdir -p lw
cp -v ../settings/librewolf.cfg lw/
cp -v ../settings/distribution/policies.json lw/
cp -v ../settings/defaults/pref/local-settings.js lw/

# Apply our patches
if command -v gpatch >/dev/null 2>&1; then
  patch_cmd=gpatch
elif command -v patch >/dev/null 2>&1; then
  patch_cmd=patch
else
  echo "error: neither gpatch nor patch is installed" >&2
  exit 1
fi

while read -r file || [ -n "$file" ]; do
  printf 'Applying %s\n' "$file"
  "$patch_cmd" -p1 -i "../$file"
done < "../assets/patches.txt"

# Override the firefox version
printf '%s' "$version" > browser/config/version.txt
printf '%s-%s' "$version" "$release" > browser/config/version_display.txt

if [ "${SKIP_FETCHING_LOCALES+x}" != x ]; then
    echo "-> Downloading locales from https://librewolf.dev/mirror/firefox-l10n"
    tmpdir=$(mktemp -d)
    trap 'rm -rf "$tmpdir"' EXIT
    git clone --depth=1 https://librewolf.dev/mirror/firefox-l10n "$tmpdir/l10n"
    rm -rf "$tmpdir/l10n/.git" "$tmpdir/l10n/.github" "$tmpdir/l10n/LICENSE" "$tmpdir/l10n/README"
    mv "$tmpdir/l10n" "lw/l10n"
else
    echo "-> Using pre-fetched locales"
fi

# Replace hardcoded "Firefox" strings
echo "-> Patching appstrings.properties"
find . -path '*/appstrings.properties' -exec sed -i 's/Firefox/LibreWolf/g' {} \;

echo "-> Applying LibreWolf locales"
find ../l10n -type f ! -name '*.md' -print |
while read -r src; do
    rel=${src#../l10n/}

    case "$rel" in
        en-US/*)
            rest=${rel#en-US/}
            locale=${rest%%/*}
            target=$locale/locales/en-US${rest#"$locale"}
            ;;
        *)
            target=lw/l10n/$rel
            ;;
    esac

    mkdir -p "${target%/*}"

    case "${target##*/}" in
        *".inc"*)
            name=$(printf '%s\n' "${target##*/}" | sed 's/\.inc//g')
            target=${target%/*}/$name

            printf '%s >> %s\n' "$src" "$target"
            [ -f "$target" ] || printf "warning: target file %s doesn't exist\n" "$target"
            printf '\n\n' >> "$target"
            cat "$src" >> "$target"
            ;;
        *)
            printf '%s > %s\n' "$src" "$target"
            cat "$src" > "$target"
            ;;
    esac
done
