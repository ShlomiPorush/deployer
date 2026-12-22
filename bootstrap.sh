#!/bin/bash
{
  set -euo pipefail

  readonly KEY=/etc/deploy-release/source/deploy-key
  readonly RECORD=/etc/deploy-release/source/repository
  readonly RUNNER_RECORD=/home/deploy-runner/actions-runner/.runner
  readonly APP_CLIENT_ID=Iv23li0yEfGxpv8kSkri
  readonly COMMAND="sudo bash -c \"\$(curl -fsSL <URL of bootstrap.sh>)\" bootstrap"
  readonly USAGE="usage: $COMMAND OWNER/NAME [--host NAME | MODE], or $COMMAND MODE"
  readonly OWNER_NAME='^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$'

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

  json_field() { printf '%s' "$1" | jq -r "($2) // empty" 2>/dev/null || true; }

  show_device_code() {
    local link=$1
    [[ $1 == https://github.com/login/device && $2 =~ ^[A-Za-z0-9]{4}-[A-Za-z0-9]{4}$ ]] ||
      die "GitHub did not start a sign-in: its answer names another page or an unexpected code"
    if [[ -t 1 ]]; then
      printf '\e]52;c;%s\a' "$(printf '%s' "$2" | base64)"
      link=$(printf '\e]8;;%s\a%s\e]8;;\a' "$1" "$1")
    fi
    printf '\nOpen %s and enter the code %s\nYour terminal may have copied the code already.\n' "$link" "$2"
  }

  github_form() { curl -q -sS --max-time 30 -H 'Accept: application/json' --data-binary @- "$1"; }

  sign_in() {
    local answer device_code user_code uri interval error
    answer=$(printf 'client_id=%s&scope=offline_access' "$APP_CLIENT_ID" | github_form https://github.com/login/device/code) ||
      die "could not reach github.com to sign in"
    device_code=$(json_field "$answer" .device_code)
    user_code=$(json_field "$answer" .user_code)
    uri=$(json_field "$answer" .verification_uri)
    interval=$(json_field "$answer" .interval)
    [[ -n $device_code && -n $user_code && -n $uri && $interval =~ ^[0-9]{1,3}$ ]] ||
      die "GitHub did not start a sign-in: $(json_field "$answer" '.error_description // .error // "no answer"')"
    show_device_code "$uri" "$user_code"
    printf 'This lets the setup add the host'"'"'s deploy key to %s and register its runner. It waits until you do.\n' \
      "$repository"
    while :; do
      sleep "$interval"
      answer=$(printf 'client_id=%s&device_code=%s&grant_type=urn%%3Aietf%%3Aparams%%3Aoauth%%3Agrant-type%%3Adevice_code' \
        "$APP_CLIENT_ID" "$device_code" | github_form https://github.com/login/oauth/access_token) ||
        die "could not reach github.com to sign in"
      token=$(json_field "$answer" .access_token)
      [[ -z $token ]] || break
      error=$(json_field "$answer" .error)
      case $error in
      authorization_pending) ;;
      slow_down) interval=$((interval + 5)) ;;
      expired_token) die "the code expired before it was entered: paste the command again" ;;
      access_denied) die "the sign-in was denied: paste the command again to sign in" ;;
      *) die "GitHub refused the sign-in: $(json_field "$answer" '.error_description // .error // "no answer"')" ;;
      esac
    done
  }

  add_key() {
    local public body response status
    public=$(ssh-keygen -y -P '' -f "$KEY") || die "$KEY is not a private key. Copy server/install.sh from main of \
$repository to this host and run sudo bash install.sh --new-deploy-key"
    sign_in
    body=$(jq -nc --arg title "$(hostname)" --arg key "$public" '{title: $title, key: $key, read_only: true}')
    response=$(printf 'Authorization: Bearer %s\n' "$token" | curl -q -sS --max-time 30 -X POST -H @- \
      -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' -w '\n%{http_code}' \
      --data-binary "$body" "https://api.github.com/repos/$repository/keys") || die "could not reach api.github.com"
    status=${response##*$'\n'}
    if [[ $status == 201 ]]; then
      key_answer="added this host's deploy key, without write access"
    else
      key_answer="GitHub did not add the deploy key ($status): $(json_field "${response%$'\n'*}" \
        '[.message] + [.errors[]?.message // empty] | join(": ")')"
    fi
    printf '\n%s\n' "$key_answer"
  }

  [[ -t 0 ]] || die "paste the command as README.md shows it, so the setup can ask you questions: $COMMAND OWNER/NAME"
  [[ $EUID == 0 ]] || die "run it with sudo"
  (($# <= 3)) || die "$USAGE"
  for tool in git ssh ssh-keygen curl jq; do
    command -v "$tool" >/dev/null ||
      die "$tool is missing: apt install git openssh-client curl jq, or dnf install git openssh-clients curl jq"
  done
  repository=${1:-}
  mode=${2:-}
  host=""
  from_record=0
  case $repository in
  uninstall | --upgrade | --new-deploy-key | --runner-dependencies)
    (($# == 1)) || die "$USAGE"
    mode=$repository
    repository=""
    from_record=1
    ;;
  esac
  if [[ $mode == --host ]]; then
    (($# == 3)) || die "$USAGE"
    host=$3
    mode=""
    [[ $host =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]] ||
      die "a host name is up to 32 lowercase letters, digits and -, and starts with a letter or digit"
  else
    (($# <= 2)) || die "$USAGE"
  fi
  if ((! from_record)); then
    if [[ -z $repository ]]; then
      read -rp 'Deploy repository, as OWNER/NAME: ' repository </dev/tty || die "name the deploy repository as OWNER/NAME"
    fi
    [[ $repository =~ $OWNER_NAME ]] || die "$repository is not a GitHub repository as OWNER/NAME"
  fi
  for directory in /etc/deploy-release "${KEY%/*}"; do
    [[ ! -L $directory && (-d $directory || ! -e $directory) ]] ||
      die "$directory is not a directory: remove it and paste the command again"
  done
  recorded=""
  [[ ! -f $RECORD || -L $RECORD ]] || recorded=$(<"$RECORD")
  if ((from_record)); then
    [[ $recorded =~ $OWNER_NAME ]] ||
      die "this host records no deploy repository: paste the command as $COMMAND OWNER/NAME $mode"
    repository=$recorded
    printf 'the deploy repository this host records: %s\n' "$repository"
  fi
  if [[ -e $RUNNER_RECORD && -n $recorded && $recorded != "$repository" ]]; then
    die "this host's runner is registered with $recorded, not $repository: paste the command with $recorded. To move \
the host, paste it with $recorded and uninstall first."
  fi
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
  new_key=0
  if [[ ! -e $KEY && ! -L $KEY ]]; then
    ssh-keygen -q -t ed25519 -N '' -C "deploy-release@$HOSTNAME" -f "$work/deploy-key" </dev/null
    if ln -T "$work/deploy-key" "$KEY"; then
      rm -f "$KEY.pub"
      new_key=1
    fi
  fi
  token=""
  if ((new_key)) || ! fetch_main; then
    [[ -z $mode ]] || die "the deploy key cannot read main of $repository. If the key is lost or was removed, copy \
server/install.sh from main of $repository to this host and run sudo bash install.sh --new-deploy-key"
    add_key
    fetch_main || die "the deploy key cannot read main of $repository. GitHub's answer to adding it: $key_answer. \
This host must reach github.com over SSH on port 22."
  fi
  git_with_key -C "$work/main.git" cat-file blob refs/heads/main:server/install.sh >"$work/install.sh" ||
    die "main of $repository has no server/install.sh"
  if [[ -n $mode ]]; then
    bash "$work/install.sh" "$mode" </dev/tty
  elif [[ -n $host ]]; then
    DEPLOY_SIGN_IN_TOKEN=$token bash "$work/install.sh" --repository "$repository" --host "$host" </dev/tty
  else
    DEPLOY_SIGN_IN_TOKEN=$token bash "$work/install.sh" --repository "$repository" </dev/tty
  fi
}
