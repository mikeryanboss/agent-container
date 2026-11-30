#!/usr/bin/env bash
set -e
source dev-container-features-test-lib

check "runs as a non-root user" bash -c '[ "$(id -un)" = tester ]'
check "git is 2.48 or newer" bash -c '[ "$(printf "%s\n" 2.48 "$(git --version | cut -d" " -f3)" | sort -V | head -1)" = 2.48 ]'
check "gh" gh --version
check "GitHub SSH remotes go over HTTPS" bash -c 'git config --system --get-all url.https://github.com/.insteadOf | grep -qx git@github.com:'
check "tmux" tmux -V
check "vineyard" bash -c 'vineyard --help >/dev/null'
check "grapes" bash -c 'grapes --help >/dev/null'
check "claude" claude --version
check "agy" bash -c 'command -v agy'
check "bypass mode in managed settings" jq -e '.permissions.defaultMode == "bypassPermissions"' /etc/claude-code/managed-settings.json
check "passwordless sudo" sudo -n true
check "sshd config is valid" bash -c 'sudo ssh-keygen -q -t ed25519 -N "" -f /tmp/test_host_key <<<y >/dev/null; sudo mkdir -p /run/sshd; sudo /usr/sbin/sshd -t -o HostKey=/tmp/test_host_key'
check "en_US.UTF-8 locale" bash -c 'locale -a | grep -qx en_US.utf8'

reportResults
