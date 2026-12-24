#!/usr/bin/env bash
# Makes a GPG key that only signs termi-theme releases, kept apart from your
# own keys in packaging/gnupg (which git ignores). Prints what to do next.
#   packaging/make-signing-key.sh "Your Name" you@example.com
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

name=${1:?usage: $0 "Your Name" email}
email=${2:?usage: $0 "Your Name" email}
export GNUPGHOME=$PWD/gnupg
if [[ -d $GNUPGHOME ]]; then
    echo "packaging/gnupg already exists; delete it first to make a new key." >&2
    exit 1
fi
mkdir -m 700 "$GNUPGHOME"

gpg --batch --quiet --passphrase '' --quick-generate-key \
    "$name (termi-theme release signing) <$email>" ed25519 sign 3y
fingerprint=$(gpg --list-keys --with-colons | awk -F: '/^fpr:/ { print $10; exit }')
gpg --armor --export "$fingerprint" > termi-theme.asc

cat <<NEXT
Made signing key $fingerprint (valid for 3 years).

  packaging/termi-theme.asc   public key: commit it, people verify releases with it
  packaging/gnupg/            private key: keep it safe, never commit it

To sign a local release build:
  GNUPGHOME=$GNUPGHOME GPG_KEY=$fingerprint ./build-release.sh

To let GitHub Actions sign releases and publish the apt repository, add the
private key as a repository secret named GPG_PRIVATE_KEY:
  GNUPGHOME=$GNUPGHOME gpg --armor --export-secret-keys $fingerprint | gh secret set GPG_PRIVATE_KEY
NEXT
