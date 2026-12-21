#!/bin/bash
{
  set -euo pipefail

  readonly KEY=/etc/deploy-release/source/deploy-key

  die() {
    printf '\nbootstrap.sh: %s\n' "$1" >&2
    exit 1
  }

  git_with_key() {
    timeout 120 env HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -F /dev/null \
-i $KEY -o IdentitiesOnly=yes -o UserKnownHostsFile=$work/known_hosts -o GlobalKnownHostsFile=/dev/null \
-o StrictHostKeyChecking=yes -o BatchMode=yes -o ConnectTimeout=20" git "$@" </dev/null
  }

  fetch_main() {
    git_with_key -C "$work/main.git" fetch --quiet --depth 1 --no-tags "git@github.com:$repository.git" \
      +refs/heads/main:refs/heads/main
  }

  show_key() {
    local public
    public=$(ssh-keygen -y -f "$KEY") || die "$KEY is not a private key. Copy server/install.sh from main of \
$repository to this host and run sudo bash install.sh --new-deploy-key"
    printf '\nAdd this deploy key, without write access, at https://github.com/%s/settings/keys/new\n%s\n' \
      "$repository" "$public"
    read -rp 'Press Enter once the key is added: ' _ </dev/tty || die "add the key, then paste the command again"
  }

  [[ $EUID == 0 ]] || die "run it with sudo"
  (($# <= 2)) || die "usage: ... | sudo bash -s -- OWNER/NAME [MODE]"
  for tool in git ssh ssh-keygen; do
    command -v "$tool" >/dev/null || die "$tool is missing: apt install git openssh-client, or dnf install git openssh-clients"
  done
  repository=${1:-}
  mode=${2:-}
  if [[ -z $repository ]]; then
    read -rp 'Deploy repository, as OWNER/NAME: ' repository </dev/tty || die "name the deploy repository as OWNER/NAME"
  fi
  [[ $repository =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] || die "$repository is not a GitHub repository as OWNER/NAME"
  for directory in /etc/deploy-release "${KEY%/*}"; do
    [[ ! -L $directory && (-d $directory || ! -e $directory) ]] ||
      die "$directory is not a directory: remove it and paste the command again"
  done
  [[ -z $mode || -e $KEY || -L $KEY ]] || die "this host has no deploy key: paste the command without $mode first"
  umask 077
  mkdir -p "${KEY%/*}"
  work=$(mktemp -d "${KEY%/*}/.bootstrap.XXXXXXXXXX")
  trap 'rm -rf "$work"' EXIT
  printf 'github.com %s\n' \
    'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' \
    'ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=' \
    'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=' \
    >"$work/known_hosts"
  git_with_key init --quiet --bare "$work/main.git"
  if [[ ! -e $KEY && ! -L $KEY ]]; then
    ssh-keygen -q -t ed25519 -N '' -C "deploy-release@$HOSTNAME" -f "$work/deploy-key" </dev/null
    if ln -T "$work/deploy-key" "$KEY"; then
      rm -f "$KEY.pub"
    fi
    show_key
  fi
  until fetch_main; do
    [[ -z $mode ]] || die "the deploy key cannot read main of $repository. If the key is lost or was removed, copy \
server/install.sh from main of $repository to this host and run sudo bash install.sh --new-deploy-key"
    printf '\nThe key cannot read main of %s yet. If it is added, check the repository name and that this host reaches github.com over SSH.\n' "$repository"
    show_key
  done
  git_with_key -C "$work/main.git" cat-file blob refs/heads/main:server/install.sh >"$work/install.sh" ||
    die "main of $repository has no server/install.sh"
  if [[ -n $mode ]]; then
    bash "$work/install.sh" "$mode" </dev/tty
  else
    bash "$work/install.sh" --repository "$repository" </dev/tty
  fi
}
