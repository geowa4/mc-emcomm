#!/usr/bin/env bash
# Upload the current branch to the droplet over SSH (no Git hosting needed).
#   deploy/do/git-push.sh HOST [REF]
# HOST is the droplet's IP or DNS name (`doctl compute droplet get NAME --format PublicIPv4 --no-header`).
# Creates a bare repo /root/mc-emcomm.git on the droplet with a post-receive
# hook that checks DEPLOY_BRANCH out into /opt/mc-emcomm and runs deploy/do/deploy.sh.
# Only a push to DEPLOY_BRANCH (default: trunk) deploys; other branches are stored only.
set -euo pipefail

host=${1:?usage: git-push.sh HOST [REF]}
ref=${2:-HEAD}
user="${DEPLOY_USER:-root}"
remote="do-stage"
DEPLOY_BRANCH="${DEPLOY_BRANCH:-trunk}"

ssh "$user@$host" 'git init --bare -q /root/mc-emcomm.git && mkdir -p /opt/mc-emcomm'

# post-receive: on push to DEPLOY_BRANCH, check out into /opt/mc-emcomm and deploy.
# Unquoted heredoc so DEPLOY_BRANCH is baked in now; the hook's own variables are escaped.
# shellcheck disable=SC2087
ssh "$user@$host" 'cat > /root/mc-emcomm.git/hooks/post-receive && chmod +x /root/mc-emcomm.git/hooks/post-receive' <<HOOK
#!/bin/sh
while read old new name; do
  [ "\$name" = "refs/heads/$DEPLOY_BRANCH" ] || continue
  git --git-dir=/root/mc-emcomm.git --work-tree=/opt/mc-emcomm -c safe.directory='*' checkout -f "\$new"
  env -u GIT_DIR -u GIT_WORK_TREE GIT_SHA=\$new /opt/mc-emcomm/deploy/do/deploy.sh
done
HOOK

git remote remove "$remote" 2>/dev/null || true
git remote add "$remote" "$user@$host:/root/mc-emcomm.git"
git push "$remote" "$ref":"refs/heads/$DEPLOY_BRANCH"
