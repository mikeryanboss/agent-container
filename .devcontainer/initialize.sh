#!/usr/bin/env bash
# Runs on the Docker host before the container is created (initializeCommand).
# Creates what the bind mounts in devcontainer.json need.
set -euo pipefail

config="$HOME/.config/agent-container"

mkdir -p \
    "$HOME/.claude" \
    "$HOME/.codex" \
    "$HOME/.gemini" \
    "$HOME/.omp" \
    "$HOME/.config/gh" \
    "$config/links"
[[ -e "$HOME/.gitconfig" ]] || touch "$HOME/.gitconfig"

# The container's sshd accepts the keys that may log in to this machine.
if [[ -f "$HOME/.ssh/authorized_keys" ]]; then
    install -m 0600 "$HOME/.ssh/authorized_keys" "$config/authorized_keys"
elif [[ ! -e "$config/authorized_keys" ]]; then
    install -m 0600 /dev/null "$config/authorized_keys"
fi
