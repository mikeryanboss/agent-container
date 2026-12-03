#!/usr/bin/env bash
# Runs as the container user each time the container starts (postStartCommand).
# Every step is best effort: a failure prints a warning but does not stop the container.
set -uo pipefail

warn() { echo "agent-container: $*" >&2; }

# --- SSH host key ----------------------------------------------------------------
# The key lives in a Docker volume shared by every agent container on this machine,
# so it survives rebuilds and SSH clients see the same key each time.
keydir=/etc/agent-container/ssh-host-keys
if ! sudo test -f "$keydir/ssh_host_ed25519_key"; then
    sudo ssh-keygen -q -t ed25519 -N '' -C "agent-container@$(hostname)" -f "$keydir/ssh_host_ed25519_key" \
        || warn "could not create the SSH host key"
fi
sudo mkdir -p /run/sshd

# --- Environment for SSH sessions --------------------------------------------------
# docker exec sessions get the container's environment, but SSH sessions start from
# a clean one. pam_env reads /etc/environment, so copy the container's environment
# there, with the user's own bin directories in front of PATH.
{
    sudo cat /proc/1/environ | tr '\0' '\n' \
        | grep -E '^[A-Za-z_][A-Za-z0-9_]*=' \
        | grep -vE '^(HOME|HOSTNAME|LOGNAME|OLDPWD|PATH|PWD|SHELL|SHLVL|TERM|USER|_)=' \
        | grep -v '"' \
        | sed 's/^\([^=]*\)=\(.*\)$/\1="\2"/'
    echo "PATH=\"$HOME/.local/bin:$HOME/.npm-global/bin:$HOME/.gemini/antigravity-cli/bin:${PATH}\""
} > /tmp/agent-container-environment \
    && sudo install -m 0644 /tmp/agent-container-environment /etc/environment \
    || warn "could not write /etc/environment"
rm -f /tmp/agent-container-environment

sudo tee /etc/profile.d/agent-container.sh >/dev/null <<EOF || warn "could not write /etc/profile.d/agent-container.sh"
case ":\$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$HOME/.local/bin:\$PATH" ;; esac
case ":\$PATH:" in *":$HOME/.npm-global/bin:"*) ;; *) PATH="$HOME/.npm-global/bin:\$PATH" ;; esac
case ":\$PATH:" in *":$HOME/.gemini/antigravity-cli/bin:"*) ;; *) PATH="$HOME/.gemini/antigravity-cli/bin:\$PATH" ;; esac
export PATH
EOF

# --- GitHub CLI --------------------------------------------------------------------
# The host's gh config is mounted read-only, so token refreshes in the container
# cannot corrupt it. gh needs a writable config directory, so work on a copy.
if [[ -d "$HOME/.config/gh-host" ]] && [[ -n "$(ls -A "$HOME/.config/gh-host" 2>/dev/null)" ]]; then
    mkdir -p "$HOME/.config/gh"
    cp -a "$HOME/.config/gh-host/." "$HOME/.config/gh/" || warn "could not copy the gh config"
    chmod 700 "$HOME/.config/gh"
    chmod 600 "$HOME/.config/gh/"*.yml 2>/dev/null || true
fi

# --- Antigravity CLI ---------------------------------------------------------------
# agy sets itself up under ~/.gemini, which the host's ~/.gemini now covers. Run its
# setup again when that left it without its files.
if command -v agy >/dev/null && [[ ! -d "$HOME/.gemini/antigravity-cli" ]]; then
    agy install >/dev/null 2>&1 || warn "agy install failed; run it by hand to see why"
fi

exit 0
