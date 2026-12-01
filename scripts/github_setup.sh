#!/usr/bin/env bash
# GitHub SSH access + signed commits ("Verified" on GitHub), with one Ed25519 key:
#   0. needs a git email (setup.sh --gh-email, GIT_EMAIL or git config); sets it as
#      user.email and installs gh when missing
#   1. creates ~/.ssh/id_ed25519 if missing (comment = your git email)
#   2. uploads it to GitHub as an authentication key AND a signing key with `gh`
#      (asks gh for the needed scopes once, interactively); without gh, prints the
#      manual steps instead
#   3. checks SSH access to GitHub
#   4. configures git to sign every commit and tag with the key, and to verify locally
#   5. warns when the commit email is not a verified email of your GitHub account
#      (GitHub only shows "Verified" when it is)
# Safe to re-run: keys already on GitHub are not uploaded again.
set -euo pipefail

# the key comment and the signing identity use this email; without one, nothing is set up
EMAIL="${GIT_EMAIL:-$(git config --global user.email 2>/dev/null || true)}"
SSH_KEY="$HOME/.ssh/id_ed25519"
SCOPES="admin:public_key,admin:ssh_signing_key,user:email"

if [ -z "$EMAIL" ]; then
  echo "No git email configured — skipping SSH key and commit signing setup."
  echo "Set one and re-run:  ./setup.sh --gh-email you@example.com"
  exit 0
fi
if [ "$(git config --global user.email 2>/dev/null || true)" != "$EMAIL" ]; then
  git config --global user.email "$EMAIL"
  echo "  git user.email set to $EMAIL"
fi

# gh does the GitHub side; safe mode (no --full) installs no packages, so get it here
if ! command -v gh >/dev/null 2>&1 && command -v pacman >/dev/null 2>&1; then
  echo "  installing github-cli (gh)..."
  sudo pacman -S --needed --noconfirm github-cli >/dev/null || echo "  could not install gh — continuing without it"
fi

interactive() { [ -t 0 ]; }
github_ssh_ok() {
  (ssh -o StrictHostKeyChecking=accept-new -o BatchMode=yes -T git@github.com 2>&1 || true) | grep -q "successfully authenticated"
}

echo "=== SSH key ==="
if [ -f "$SSH_KEY" ]; then
  echo "  $SSH_KEY exists"
else
  mkdir -p "$(dirname "$SSH_KEY")"
  chmod 700 "$(dirname "$SSH_KEY")"
  ssh-keygen -q -t ed25519 -C "$EMAIL" -f "$SSH_KEY" -N ""
  echo "  Generated $SSH_KEY"
fi
PUB="$(cat "${SSH_KEY}.pub")"
KEY_ID="$(awk '{print $1" "$2}' "${SSH_KEY}.pub")"   # type + key, without the comment

echo
echo "=== GitHub keys ==="
gh_ready() {
  command -v gh >/dev/null 2>&1 || return 1
  gh auth status -h github.com >/dev/null 2>&1 || {
    interactive || return 1
    echo "  Logging in to GitHub with gh (browser / device code)..."
    gh auth login -h github.com -w -s "$SCOPES" || return 1
  }
  local have
  have=$(gh auth status -h github.com 2>&1 | sed -n "s/.*Token scopes: //p")
  local s missing=()
  for s in ${SCOPES//,/ }; do
    grep -q "'$s'" <<<"$have" || missing+=("$s")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    interactive || { echo "  gh token lacks: ${missing[*]} (re-run interactively to grant them)"; return 1; }
    echo "  gh needs extra permissions once: ${missing[*]}"
    gh auth refresh -h github.com -s "$SCOPES" || return 1
  fi
}

# upload_key <authentication|signing> <api path>
upload_key() {
  local type="$1" path="$2"
  if gh api --paginate "$path" --jq '.[].key' 2>/dev/null | awk '{print $1" "$2}' | grep -qxF "$KEY_ID"; then
    echo "  ✓ already on GitHub as $type key"
  else
    gh ssh-key add "${SSH_KEY}.pub" --type "$type" --title "$(hostname) ($type)" >/dev/null
    echo "  ✓ uploaded as $type key"
  fi
}

if gh_ready; then
  upload_key authentication user/keys
  upload_key signing user/ssh_signing_keys
  GH_OK=1
else
  GH_OK=0
  if ! github_ssh_ok; then
    echo "  gh is not available or not authorized — add the key by hand:"
    echo
    echo "  $PUB"
    echo
    echo "  1. https://github.com/settings/ssh/new — Key type: Authentication key — Save"
    echo "  2. same page again                     — Key type: Signing key        — Save"
    if interactive; then
      read -rp "  Press Enter after adding both keys..."
    else
      echo "  (non-interactive run: add the key later, then re-run this script)"
    fi
  fi
fi

echo
echo "=== GitHub SSH access ==="
if github_ssh_ok; then
  echo "  ✓ ssh -T git@github.com works"
elif interactive; then
  echo "  ⚠ SSH connection to GitHub failed — check the key on https://github.com/settings/keys"
  exit 1
else
  echo "  (not verified: GitHub does not accept this key yet)"
fi

echo
echo "=== Commit signing ==="
git config --global gpg.format ssh
git config --global user.signingkey "${SSH_KEY}.pub"
git config --global commit.gpgsign true
git config --global tag.gpgsign true
echo "  ✓ every commit and tag is signed with ${SSH_KEY}.pub"

ALLOWED_SIGNERS="$HOME/.ssh/allowed_signers"
line="$EMAIL namespaces=\"git\" $KEY_ID"
# match email + key (older lines also carry the key comment)
if grep -F "$KEY_ID" "$ALLOWED_SIGNERS" 2>/dev/null | grep -qF "$EMAIL"; then
  echo "  ✓ key already in $ALLOWED_SIGNERS"
else
  echo "$line" >> "$ALLOWED_SIGNERS"
  echo "  ✓ added key to $ALLOWED_SIGNERS (git log --show-signature verifies locally)"
fi
git config --global gpg.ssh.allowedSignersFile "$ALLOWED_SIGNERS"

if [ "$GH_OK" = 1 ]; then
  verified=$(gh api user/emails --jq '.[] | select(.verified) | .email' 2>/dev/null || true)
  if [ -n "$verified" ] && ! grep -qixF "$EMAIL" <<<"$verified"; then
    echo "  ⚠ $EMAIL is not a verified email on your GitHub account, so commits will not"
    echo "    show as Verified. Add it at https://github.com/settings/emails or change"
    echo "    git config --global user.email to one of: $(paste -sd' ' <<<"$verified")"
  elif [ -n "$verified" ]; then
    echo "  ✓ $EMAIL is verified on GitHub — signed commits will show as Verified"
  fi
fi

echo
echo "=== GitHub setup complete ==="
