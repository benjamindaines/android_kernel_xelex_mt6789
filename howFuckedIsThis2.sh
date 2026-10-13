#!/bin/bash

git switch merge/ack-a12-5.10
git config rerere.enabled true

# LITMUS 1 — old tag below your content; expect ~0 if your stable aligns with ACK
git merge --no-commit --no-ff android12-5.10.149_r00
echo "== conflicts vs .149 =="; git diff --name-only --diff-filter=U | tee /tmp/c149.txt | wc -l
git diff --name-only --diff-filter=U | sed 's#/[^/]*$##' | sort | uniq -c | sort -rn | head -15
git merge --abort

# LITMUS 2 — first new content above .198; the real per-hop density
git merge --no-commit --no-ff android12-5.10.205_r00
echo "== conflicts vs .205 =="; git diff --name-only --diff-filter=U | tee /tmp/c205.txt | wc -l
git diff --name-only --diff-filter=U | sed 's#/[^/]*$##' | sort | uniq -c | sort -rn | head -15
git merge --abort
