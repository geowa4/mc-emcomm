#!/usr/bin/env bash
# Upload the current branch to the Sprite over SSH (no Git hosting needed).
#   deploy/sprite/git-push.sh SPRITE ORG [REF]
# Creates a bare repo /home/sprite/mc-emcomm.git on the Sprite with a post-receive
# hook that checks main out into /opt/mc-emcomm and runs deploy/sprite/deploy.sh.
# Docs: https://docs.fly.io/sprites/sprites-2/ssh
set -euo pipefail

sprite=${1:?usage: git-push.sh SPRITE ORG [REF]}
org=${2:?usage: git-push.sh SPRITE ORG [REF]}
ref=${3:-HEAD}
host="${sprite}--default--${org}@sprites.dev"
remote="sprite-${sprite}"

ssh "$host" 'git init --bare -q /home/sprite/mc-emcomm.git && mkdir -p /opt/mc-emcomm'

# post-receive: on push to main, check out into /opt/mc-emcomm and deploy as root.
ssh "$host" 'cat > /home/sprite/mc-emcomm.git/hooks/post-receive && chmod +x /home/sprite/mc-emcomm.git/hooks/post-receive' <<'HOOK'
#!/bin/sh
while read old new name; do
  [ "$name" = "refs/heads/main" ] || continue
  sudo git --git-dir=/home/sprite/mc-emcomm.git --work-tree=/opt/mc-emcomm -c safe.directory='*' checkout -f "$new"
  sudo /opt/mc-emcomm/deploy/sprite/deploy.sh
done
HOOK

git remote remove "$remote" 2>/dev/null || true
git remote add "$remote" "${host}:/home/sprite/mc-emcomm.git"
git push "$remote" "$ref":refs/heads/main
