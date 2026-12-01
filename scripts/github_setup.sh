#!/usr/bin/env bash
set -euo pipefail

# the key comment and the signing identity use this email; without one, nothing is set up
EMAIL="${GIT_EMAIL:-$(git config --global user.email 2>/dev/null || true)}"
SSH_KEY="$HOME/.ssh/id_ed25519"

if [ -z "$EMAIL" ]; then
  echo "No git email configured — skipping SSH key and commit signing setup."
  echo "Set one and re-run:  git config --global user.email you@example.com   (or GIT_EMAIL=...)"
  exit 0
fi

github_auth_ok() {
  (ssh -o StrictHostKeyChecking=accept-new -T git@github.com 2>&1 || true) | grep -q "successfully authenticated"
}

if github_auth_ok; then
  echo "GitHub SSH already configured — skipping key setup"
else

if [ -f "$SSH_KEY" ]; then
  echo "SSH key already exists at $SSH_KEY"
else
  echo "Generating a new Ed25519 SSH key..."
  mkdir -p "$(dirname "$SSH_KEY")"
  chmod 700 "$(dirname "$SSH_KEY")"
  ssh-keygen -t ed25519 -C "$EMAIL" -f "$SSH_KEY" -N ""
fi

echo
echo "=== Your public SSH key ==="
cat "${SSH_KEY}.pub"
echo
echo "1. Copy the key above"
echo "2. Go to https://github.com/settings/ssh/new"
echo "3. Add it as an Authentication key (for Git push/pull) — click Save"
echo "4. Add it again as a Signing key   (for commit verification) — click Save"
echo
echo "   The same key can be used for both; just choose the Key type"
echo "   from the dropdown in GitHub when adding each one."
echo
if [ -t 0 ]; then
  read -rp "Press Enter after you have added the key to GitHub..."

  echo
  echo "Testing connection to GitHub..."
  if github_auth_ok; then
    echo "  ✓ Authentication works"
  else
    echo "  ⚠ SSH connection failed — check your key"
    exit 1
  fi
else
  echo "  (non-interactive run: add the key to GitHub later, then re-run this script to test it)"
fi

fi  # end key setup

if [ ! -f "${SSH_KEY}.pub" ]; then
  echo "  ⚠ ${SSH_KEY}.pub not found — skipping commit signing setup"
  exit 0
fi

echo
echo "=== Configuring Git for SSH commit signing ==="

git config --global gpg.format ssh
git config --global user.signingkey "${SSH_KEY}.pub"
git config --global commit.gpgsign true
git config --global tag.gpgsign true
echo "  ✓ Git is now configured to sign all commits and tags with your SSH key"

ALLOWED_SIGNERS="$HOME/.ssh/allowed_signers"
if ! grep -q "$EMAIL" "$ALLOWED_SIGNERS" 2>/dev/null; then
  echo "$EMAIL namespaces=\"git\" $(cat "${SSH_KEY}.pub")" >> "$ALLOWED_SIGNERS"
  echo "  ✓ Added your key to $ALLOWED_SIGNERS for local verification"
else
  echo "  ✓ Your key is already in $ALLOWED_SIGNERS"
fi
git config --global gpg.ssh.allowedSignersFile "$ALLOWED_SIGNERS"
echo "  ✓ Git is configured to use $ALLOWED_SIGNERS"

echo
echo "=== SSH signing setup complete ==="
echo "Your next commit can be signed with: git commit -S -m \"message\""
