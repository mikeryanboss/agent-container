#!/usr/bin/env bash
# Runs on the Docker host before the container is created (initializeCommand).
# Creates what the bind mounts in devcontainer.json need, and checks this machine's links.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
config="$HOME/.config/agent-container"

mkdir -p "$HOME/.claude" "$HOME/.gemini" "$HOME/.config/gh" "$config/links"
[[ -e "$HOME/.gitconfig" ]] || touch "$HOME/.gitconfig"

# The container's sshd accepts the keys that may log in to this machine.
if [[ -f "$HOME/.ssh/authorized_keys" ]]; then
    install -m 0600 "$HOME/.ssh/authorized_keys" "$config/authorized_keys"
elif [[ ! -e "$config/authorized_keys" ]]; then
    install -m 0600 /dev/null "$config/authorized_keys"
fi

# Each link that devcontainer.json mounts must exist on this machine and point at
# something; Docker would otherwise fail with a less helpful error.
missing=0
while read -r name; do
    [[ -n "$name" ]] || continue
    if [[ ! -e "$config/links/$name" ]]; then
        echo "agent-container: this machine has no link '$name'." >&2
        echo "  Point it at the right location, then start the container again:" >&2
        echo "    ac link $name /path/on/this/machine" >&2
        missing=1
    fi
done < <(grep -v '^\s*//' "$here/devcontainer.json" | grep -o 'agent-container/links/[A-Za-z0-9._-]*' | sed 's#.*/##' | sort -u)
exit "$missing"
