#!/usr/bin/env bash
# triage_merge.sh
#
# Purpose
#   Reduce an in-progress ACK stable/ASB merge conflict set to the subset that can
#   compile into the xelex/mt6789 target (arm64, MediaTek Helio G99).
#
# Method
#   Conflicts located in non-arm64 architecture trees and in foreign-vendor KMI
#   symbol lists cannot enter this device's build graph. Such conflicts are
#   resolved toward the incoming (ACK) side unconditionally. All remaining
#   conflicts are classified by relevance and written to per-bucket files for
#   manual three-way resolution.
#
# KMI rationale
#   Every loadable module in this tree is rebuilt from source; no foreign prebuilt
#   module consumes the local KMI representation. The exact contents of
#   android/abi_gki_aarch64* are therefore non-functional for this target and are
#   resolved toward ACK to remain consistent with the canonical android12-5.10
#   generation-9 definition.
#
# Safety
#   Operates only on the current merge state on the working branch. The pre-merge
#   state is recoverable via the checkpoint tag (reset --hard base/pre-ack-5.10.198).
#
# Usage
#   Run from the kernel repository root.
#     ./triage_merge.sh                 # triage a merge already in progress
#     ./triage_merge.sh <ack-tag>       # start the merge, then triage
#
set -u

TARGET="${1:-}"

if [ -n "$TARGET" ]; then
    git config rerere.enabled true
    git merge --no-commit --no-ff "$TARGET" || true
fi

if ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then
    echo "no merge in progress; pass an ACK tag to start one" >&2
    exit 1
fi

# Non-building predicate: non-arm64 architectures and foreign-vendor KMI lists.
is_noise() {
    case "$1" in
        arch/arm64/*)             return 1 ;;
        arch/*)                   return 0 ;;
        android/abi_gki_aarch64*) return 0 ;;
        *)                        return 1 ;;
    esac
}

# MediaTek-specific predicate: platform driver paths for this SoC family.
is_mtk() {
    case "$1" in
        *mediatek*|*mtk*|drivers/usb/mtu3/*|*mt65xx*|*mt6577*|*mt6358*|*mt6660*|*/mt6[0-9][0-9][0-9]*)
            return 0 ;;
        *) return 1 ;;
    esac
}

noise=(); mtk=(); core=(); other=(); modeldel=()

# Classification pass over the unmerged index. Status codes:
#   UU both modified, AA both added, AU/UA add-on-one-side, DU/UD/DD delete cases.
while IFS= read -r line; do
    xy="${line:0:2}"; f="${line:3}"
    case "$xy" in
        DD|DU|UD) modeldel+=("$xy $f"); continue ;;
        UU|AA|AU|UA) : ;;
        *) continue ;;
    esac
    if is_noise "$f"; then
        noise+=("$f")
    elif is_mtk "$f"; then
        mtk+=("$f")
    else
        case "$f" in
            arch/arm64/*|kernel/*|mm/*|fs/*|net/*|security/*|include/*|scripts/*|init/*|Makefile|drivers/soc/mediatek/*)
                core+=("$f") ;;
            *) other+=("$f") ;;
        esac
    fi
done < <(git status --porcelain=v1)

# Auto-resolution of non-building conflicts toward the incoming (ACK) side. Where
# ACK deletes a file the resolution reduces to removal from the index.
for f in "${noise[@]-}"; do
    [ -z "$f" ] && continue
    if git checkout --theirs -- "$f" 2>/dev/null; then
        git add -- "$f"
    else
        git rm -q -- "$f" 2>/dev/null || true
    fi
done

# Bucket emission for manual resolution.
: > /tmp/merge.mtk; : > /tmp/merge.core; : > /tmp/merge.other; : > /tmp/merge.modeldel
[ "${#mtk[@]}"      -gt 0 ] && printf '%s\n' "${mtk[@]}"      > /tmp/merge.mtk
[ "${#core[@]}"     -gt 0 ] && printf '%s\n' "${core[@]}"     > /tmp/merge.core
[ "${#other[@]}"    -gt 0 ] && printf '%s\n' "${other[@]}"    > /tmp/merge.other
[ "${#modeldel[@]}" -gt 0 ] && printf '%s\n' "${modeldel[@]}" > /tmp/merge.modeldel

echo "auto-resolved toward ACK (non-building): ${#noise[@]}"
echo "MTK-specific, manual three-way:          ${#mtk[@]}      -> /tmp/merge.mtk"
echo "arm64/core, manual three-way:            ${#core[@]}     -> /tmp/merge.core"
echo "other drivers, review then resolve:      ${#other[@]}    -> /tmp/merge.other"
echo "modify/delete, manual decision:          ${#modeldel[@]} -> /tmp/merge.modeldel"
echo
echo -n "remaining unmerged after auto-resolution: "
git diff --name-only --diff-filter=U | wc -l

