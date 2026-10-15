#!/bin/bash
# sublevel where your tree actually forked from ACK
echo "== merge-base sublevel =="
git show de7ca5e7523933301242749c204b23b260697eaa:Makefile | awk '/^VERSION|^PATCHLEVEL|^SUBLEVEL/{print}'

# name it against ACK's tags
echo "== nearest ACK tag to merge-base =="
git describe --tags --contains de7ca5e7523933301242749c204b23b260697eaa 2>/dev/null | head -1
git describe --tags de7ca5e7523933301242749c204b23b260697eaa 2>/dev/null

# how many commits are unique to your side since the fork...
echo "== commits unique to HEAD since merge-base =="
git rev-list --count de7ca5e7523933301242749c204b23b260697eaa..HEAD

# ...and how many of those are hand-applied upstream backports (the collision set)
echo "== of those, likely-backport commits =="
git log --oneline de7ca5e7523933301242749c204b23b260697eaa..HEAD \
  | grep -cE '(UPSTREAM|BACKPORT|FROMGIT|FROMLIST|ANDROID):'
