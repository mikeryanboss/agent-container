#!/usr/bin/env bash
# Installs the agent-tools Feature. Feature scripts run as root at image build time.
set -euo pipefail

CLAUDE="${CLAUDE:-true}"
ANTIGRAVITY="${ANTIGRAVITY:-true}"
BYPASSPERMISSIONS="${BYPASSPERMISSIONS:-true}"
VINEYARDVERSION="${VINEYARDVERSION:-latest}"
GRAPESVERSION="${GRAPESVERSION:-latest}"

FEATURE_DIR="$(cd "$(dirname "$0")" && pwd)"
SHARE_DIR=/usr/local/share/agent-container

die() { echo "agent-tools: $*" >&2; exit 1; }
log() { echo "agent-tools: $*"; }

# Claude Code refuses bypassPermissions as root, and the SSH entry point logs in as
# this user, so the Feature needs the non-root user the container runs as.
USERNAME="${_REMOTE_USER:-}"
USER_HOME="${_REMOTE_USER_HOME:-}"
if [[ -z "$USERNAME" || "$USERNAME" == root ]]; then
    die "set remoteUser to a non-root user; Claude Code refuses bypass mode as root"
fi
id "$USERNAME" >/dev/null 2>&1 || die "remoteUser '$USERNAME' does not exist in the image"
[[ -n "$USER_HOME" ]] || USER_HOME="$(getent passwd "$USERNAME" | cut -d: -f6)"

command -v apt-get >/dev/null || die "only Debian and Ubuntu base images are supported"

as_user() { su - "$USERNAME" -s /bin/bash -c "$1"; }

ARCH="$(dpkg --print-architecture)"
case "$ARCH" in
    amd64|arm64) ;;
    *) die "unsupported architecture $ARCH" ;;
esac

export DEBIAN_FRONTEND=noninteractive

# --- System packages -------------------------------------------------------------
log "installing system packages"
apt-get update
apt-get install -y --no-install-recommends \
    bash-completion \
    ca-certificates \
    curl \
    fd-find \
    git \
    gnupg \
    jq \
    less \
    locales \
    openssh-server \
    procps \
    ripgrep \
    rsync \
    sudo \
    tmux \
    unzip
ln -sf /usr/bin/fdfind /usr/local/bin/fd

# vineyard uses `git worktree add --relative-paths`, which needs git 2.48.
git_version="$(git --version | awk '{print $3}')"
if [[ "$(printf '%s\n' 2.48 "$git_version" | sort -V | head -1)" != 2.48 ]]; then
    die "git $git_version is older than 2.48, which vineyard needs; use a newer base image (ubuntu:26.04) or add ghcr.io/devcontainers/features/git"
fi

# Terminals send LANG=en_US.UTF-8, and minimal images ship only C and POSIX.
sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen
locale-gen >/dev/null
update-locale LANG=en_US.UTF-8

# --- GitHub CLI, and GitHub remotes over HTTPS through it ---------------------------
log "installing gh"
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    -o /etc/apt/keyrings/githubcli-archive-keyring.gpg
chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    > /etc/apt/sources.list.d/github-cli.list
apt-get update
apt-get install -y --no-install-recommends gh

# No SSH keys enter the container: SSH remotes for GitHub go over HTTPS with the gh token.
git config --system --replace-all url."https://github.com/".insteadOf "git@github.com:"
git config --system --add url."https://github.com/".insteadOf "ssh://git@github.com/"
git config --system --replace-all credential."https://github.com".helper ""
git config --system --add credential."https://github.com".helper "!/usr/bin/gh auth git-credential"
git config --system --replace-all credential."https://gist.github.com".helper ""
git config --system --add credential."https://gist.github.com".helper "!/usr/bin/gh auth git-credential"

rm -rf /var/lib/apt/lists/*

# --- User ------------------------------------------------------------------------
echo "$USERNAME ALL=(root) NOPASSWD:ALL" > "/etc/sudoers.d/agent-container-$USERNAME"
chmod 0440 "/etc/sudoers.d/agent-container-$USERNAME"

# A password of '*' unlocks the account for public-key login without allowing any password.
usermod -p '*' "$USERNAME"

# Mount targets under the home directory: if Docker created their parents, root would own them.
# Parents come first, because install -d gives only the last directory the owner.
for dir in .config .cache .local .local/bin .local/share .local/state .ssh; do
    install -d -o "$USERNAME" -g "$(id -gn "$USERNAME")" "$USER_HOME/$dir"
done
chmod 700 "$USER_HOME/.ssh"

# --- vineyard and grapes -----------------------------------------------------------
if [[ "$VINEYARDVERSION" != none ]]; then
    tag="$VINEYARDVERSION"
    if [[ "$tag" == latest ]]; then
        tag="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/mikeryanboss/vineyard/releases/latest)"
        tag="${tag##*/}"
    fi
    [[ "$tag" == v* ]] || tag="v$tag"
    log "installing vineyard $tag"
    tmp="$(mktemp -d)"
    archive="vineyard_${tag#v}_linux_${ARCH}.tar.gz"
    curl -fsSL -o "$tmp/$archive" "https://github.com/mikeryanboss/vineyard/releases/download/$tag/$archive"
    curl -fsSL -o "$tmp/checksums.txt" "https://github.com/mikeryanboss/vineyard/releases/download/$tag/checksums.txt"
    (cd "$tmp" && grep " $archive\$" checksums.txt | sha256sum -c -)
    tar -xzf "$tmp/$archive" -C "$tmp" vineyard
    install -m 0755 "$tmp/vineyard" /usr/local/bin/vineyard
    rm -rf "$tmp"
fi

if [[ "$GRAPESVERSION" != none ]]; then
    # grapes publishes no release binaries, so build it with a Go toolchain that is
    # removed afterwards. Its module path is still github.com/Mibokess/grapes.
    version="$GRAPESVERSION"
    if [[ "$version" == latest ]]; then
        version="$(curl -fsSL 'https://proxy.golang.org/github.com/!mibokess/grapes/@latest' | jq -r .Version)"
    fi
    [[ "$version" == v* ]] || version="v$version"
    log "installing grapes $version"
    tmp="$(mktemp -d)"
    go_version="$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -1)"
    curl -fsSL "https://go.dev/dl/${go_version}.linux-${ARCH}.tar.gz" | tar -xz -C "$tmp"
    GOPATH="$tmp/gopath" GOCACHE="$tmp/gocache" GOBIN=/usr/local/bin CGO_ENABLED=0 GOTOOLCHAIN=local \
        "$tmp/go/bin/go" install -ldflags "-s -w -X main.version=${version#v}" "github.com/Mibokess/grapes@$version"
    rm -rf "$tmp"
fi

# --- Agents ----------------------------------------------------------------------
# Agents install into the user's home so they can update themselves. Links in
# /usr/local/bin put them on PATH for every kind of session, including SSH commands
# that read no shell profile.
if [[ "$CLAUDE" == true ]]; then
    log "installing Claude Code"
    as_user 'curl -fsSL https://claude.ai/install.sh | bash -s stable'
    ln -sf "$USER_HOME/.local/bin/claude" /usr/local/bin/claude
fi

# Managed settings live in the image, so they apply in the container only, also
# with ~/.claude bound from the host, and in every client: the CLI, the VS Code
# extension, and agents that vineyard starts.
mkdir -p /etc/claude-code
if [[ "$BYPASSPERMISSIONS" == true ]]; then
    cp "$FEATURE_DIR/files/managed-settings.json" /etc/claude-code/managed-settings.json
else
    jq 'del(.permissions.defaultMode, .skipDangerousModePermissionPrompt)' \
        "$FEATURE_DIR/files/managed-settings.json" > /etc/claude-code/managed-settings.json
fi

if [[ "$ANTIGRAVITY" == true ]]; then
    log "installing the Antigravity CLI"
    as_user 'curl -fsSL https://antigravity.google/cli/install.sh | bash'
    ln -sf "$USER_HOME/.local/bin/agy" /usr/local/bin/agy
fi

# --- SSH entry point -------------------------------------------------------------
# sshd never listens on a port. A client reaches the container with a ProxyCommand
# that runs `docker exec -i -u root <container> /usr/sbin/sshd -i` on the Docker host,
# so only someone who can already run docker there gets in.
log "configuring the SSH entry point"
rm -f /etc/ssh/ssh_host_*
sed "s/@USERNAME@/$USERNAME/" "$FEATURE_DIR/files/sshd_config" > /etc/ssh/sshd_config.d/agent-container.conf
# Containers have no audit login UID, and a required pam_loginuid ends every SSH session.
sed -i 's/^session\s\+required\s\+pam_loginuid.so/session optional pam_loginuid.so/' /etc/pam.d/sshd
mkdir -p /run/sshd /etc/agent-container/ssh-host-keys

# --- Start-up script ---------------------------------------------------------------
install -d "$SHARE_DIR"
install -m 0755 "$FEATURE_DIR/files/poststart.sh" "$SHARE_DIR/poststart.sh"

log "done"
