# grapes (issue tracker) is built in its own stage so the image carries the binary but
# not the Go toolchain. Its module still declares github.com/Mibokess/grapes, so
# go install cannot fetch the mikeryanboss path; the stage builds the tagged checkout.
FROM golang:1.27-trixie AS grapes
ARG GRAPES_VERSION=v0.1.14
RUN git clone --depth 1 --branch ${GRAPES_VERSION} https://github.com/mikeryanboss/grapes /src/grapes \
    && cd /src/grapes \
    && CGO_ENABLED=0 go build -ldflags "-s -w -X main.version=${GRAPES_VERSION#v}" -o /go/bin/grapes .

FROM ubuntu:26.04

ARG TZ=UTC
ARG USERNAME=dev
ARG USER_HOME=/home/dev
ARG NODE_MAJOR=26
ARG CODEX_VERSION=latest
ARG VINEYARD_VERSION=latest

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=${TZ} \
    DEVCONTAINER=true \
    NPM_CONFIG_PREFIX=${USER_HOME}/.npm-global \
    PATH=${USER_HOME}/.local/bin:${USER_HOME}/.npm-global/bin:${PATH}

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        bash-completion \
        ca-certificates \
        curl \
        fd-find \
        fzf \
        git \
        gnupg2 \
        jq \
        less \
        locales \
        man-db \
        nano \
        openssh-client \
        openssh-server \
        procps \
        ripgrep \
        rsync \
        shellcheck \
        sudo \
        tmux \
        unzip \
        vim \
        zsh \
    && ln -sf /usr/bin/fdfind /usr/local/bin/fd \
    && rm -rf /var/lib/apt/lists/*

# Terminals send LANG=en_US.UTF-8, and minimal Ubuntu images ship only C and POSIX.
RUN sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen \
    && locale-gen \
    && update-locale LANG=en_US.UTF-8
ENV LANG=en_US.UTF-8

# GitHub CLI, and GitHub SSH remotes rewritten to HTTPS through its token (no SSH keys
# enter the container).
RUN ARCH="$(dpkg --print-architecture)" \
    && install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        -o /etc/apt/keyrings/githubcli-archive-keyring.gpg \
    && chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/* \
    && git config --system --replace-all url."https://github.com/".insteadOf "git@github.com:" \
    && git config --system --add url."https://github.com/".insteadOf "ssh://git@github.com/" \
    && git config --system --replace-all credential."https://github.com".helper "" \
    && git config --system --add credential."https://github.com".helper "!/usr/bin/gh auth git-credential" \
    && git config --system --replace-all credential."https://gist.github.com".helper "" \
    && git config --system --add credential."https://gist.github.com".helper "!/usr/bin/gh auth git-credential"

# Node.js runs @devcontainers/cli (for testing Features/templates) and @openai/codex.
RUN curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash - \
    && apt-get update \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/* \
    && npm_config_prefix=/usr/local npm install --global @devcontainers/cli \
    && rm -rf /root/.npm

# grapes and vineyard (runs coding agents in parallel in git worktrees).
COPY --from=grapes /go/bin/grapes /usr/local/bin/grapes
RUN set -eu \
    && ARCH="$(dpkg --print-architecture)" \
    && tag="${VINEYARD_VERSION}" \
    && if [ "$tag" = latest ]; then \
        tag="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/mikeryanboss/vineyard/releases/latest)"; \
        tag="${tag##*/}"; \
    fi \
    && case "$tag" in v*) ;; *) tag="v$tag" ;; esac \
    && tmp="$(mktemp -d)" \
    && archive="vineyard_${tag#v}_linux_${ARCH}.tar.gz" \
    && curl -fsSL -o "$tmp/$archive" "https://github.com/mikeryanboss/vineyard/releases/download/$tag/$archive" \
    && curl -fsSL -o "$tmp/checksums.txt" "https://github.com/mikeryanboss/vineyard/releases/download/$tag/checksums.txt" \
    && (cd "$tmp" && grep " $archive\$" checksums.txt > sum.txt && sha256sum -c sum.txt) \
    && tar -xzf "$tmp/$archive" -C "$tmp" vineyard \
    && install -m 0755 "$tmp/vineyard" /usr/local/bin/vineyard \
    && rm -rf "$tmp"

# Match the host user's name and home directory so paths in ~/.claude, ~/.gemini and
# the workspace agree inside and outside the container. updateRemoteUserUID aligns UID/GID.
RUN (userdel -r ubuntu 2>/dev/null || true) \
    && mkdir -p "$(dirname "${USER_HOME}")" \
    && useradd --create-home --home-dir "${USER_HOME}" --shell /bin/bash "${USERNAME}" \
    && echo "${USERNAME} ALL=(root) NOPASSWD:ALL" > "/etc/sudoers.d/agent-container-${USERNAME}" \
    && chmod 0440 "/etc/sudoers.d/agent-container-${USERNAME}" \
    && usermod -p '*' "${USERNAME}" \
    && mkdir -p \
        "${USER_HOME}/.cache" \
        "${USER_HOME}/.claude" \
        "${USER_HOME}/.codex" \
        "${USER_HOME}/.config" \
        "${USER_HOME}/.gemini" \
        "${USER_HOME}/.local/bin" \
        "${USER_HOME}/.local/share" \
        "${USER_HOME}/.local/state" \
        "${USER_HOME}/.npm-global" \
        "${USER_HOME}/.omp" \
        "${USER_HOME}/.ssh" \
    && chmod 700 "${USER_HOME}/.ssh" \
    && printf '\nexport PATH="$HOME/.local/bin:$HOME/.npm-global/bin:$PATH"\n' >> "${USER_HOME}/.profile" \
    && printf '\nexport PATH="$HOME/.local/bin:$HOME/.npm-global/bin:$PATH"\n' >> "${USER_HOME}/.bashrc" \
    && chown -R "${USERNAME}:${USERNAME}" "${USER_HOME}"

# Claude Code bypassPermissions in the container only, plus force-push deny.
COPY managed-settings.json /etc/claude-code/managed-settings.json

# SSH entry point for `ac ssh-config` (`docker exec -i -u root <container> /usr/sbin/sshd -i`).
COPY sshd_config /tmp/agent-container-sshd_config
RUN rm -f /etc/ssh/ssh_host_* \
    && sed "s/@USERNAME@/${USERNAME}/" /tmp/agent-container-sshd_config > /etc/ssh/sshd_config.d/agent-container.conf \
    && rm -f /tmp/agent-container-sshd_config \
    && sed -i 's/^session\s\+required\s\+pam_loginuid.so/session optional pam_loginuid.so/' /etc/pam.d/sshd \
    && mkdir -p /run/sshd /etc/agent-container/ssh-host-keys

USER ${USERNAME}

# Install coding agents into the user's home so they can self-update, then symlink them
# into /usr/local/bin so non-login SSH commands find them without reading a shell profile.
RUN npm install --global @openai/codex@${CODEX_VERSION}

RUN curl -fsSL https://claude.ai/install.sh -o /tmp/install-claude.sh \
    && bash /tmp/install-claude.sh latest \
    && rm -f /tmp/install-claude.sh

RUN curl -fsSL https://omp.sh/install -o /tmp/install-omp.sh \
    && sh /tmp/install-omp.sh --binary \
    && rm -f /tmp/install-omp.sh

RUN curl -fsSL https://antigravity.google/cli/install.sh -o /tmp/install-agy.sh \
    && bash /tmp/install-agy.sh \
    && rm -f /tmp/install-agy.sh

RUN set -eu \
    && for bin in claude agy omp codex; do \
        target="$(command -v "$bin")"; \
        sudo ln -sf "$target" "/usr/local/bin/$bin"; \
    done

# Fail the build if the locale, git version, or any required executable is missing.
RUN locale -a | grep -qx en_US.utf8 \
    && [ "$(printf '%s\n' 2.48 "$(git --version | awk '{print $3}')" | sort -V | head -1)" = 2.48 ] \
    && node --version \
    && devcontainer --version \
    && shellcheck --version >/dev/null \
    && rg --version >/dev/null \
    && fd --version >/dev/null \
    && fzf --version >/dev/null \
    && gh --version \
    && grapes --help >/dev/null \
    && vineyard --help >/dev/null \
    && codex --version \
    && claude --version \
    && omp --version \
    && agy --version
