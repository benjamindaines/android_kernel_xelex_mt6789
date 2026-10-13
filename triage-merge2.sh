#!/usr/bin/env bash
# triage_merge_v2.sh
#
# Purpose
#   Collapse an in-progress ACK merge conflict set to the subset that both compiles
#   into the xelex/mt6789 target (arm64, MediaTek Helio G99) AND plausibly carries
#   MediaTek/vendor customization worth preserving. Everything else is resolved
#   toward the incoming (ACK) side.
#
# Method (inverted relative to v1)
#   v1 denylisted a narrow set (non-arm64 arch, foreign KMI lists) and under-resolved.
#   v2 defines an ALLOWLIST of review-worthy paths; any conflict outside it is taken
#   from ACK unconditionally. The allowlist covers: arm64 architecture code; all
#   MediaTek driver paths; the Android vendor-hook and binder surface; core kernel,
#   memory-management, block, and security subsystems; the filesystems and network
#   protocols actually enabled for this device plus their VFS/socket cores; the build
#   system; and headers.
#
# Rationale for take-theirs default
#   For files outside the allowlist, ACK's version is valid, self-consistent upstream
#   code; the only loss is any MediaTek edit to a generic file, which for absent
#   hardware has no effect and for present-but-generic paths is usually a backport
#   ACK already contains. The subsequent LTO=none build is the backstop: a wrongly
#   resolved file that actually mattered surfaces as a compile error.
#
# Safety
#   Recoverable via the checkpoint tag (reset --hard base/pre-ack-5.10.198).
#   Operates on the current MERGE_HEAD; does not initiate a merge.
#
# Usage
#   Run from the kernel repository root with a merge already in progress.
#
set -u

if ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then
    echo "no merge in progress" >&2
    exit 1
fi

# Review-worthy predicate. Returns 0 (review) or 1 (auto-resolve toward ACK).
needs_review() {
    case "$1" in
        # architecture actually built
        arch/arm64/*) return 0 ;;
        arch/*)       return 1 ;;

        # MediaTek platform surface
        *mediatek*|*mtk*|*/mt6[0-9][0-9][0-9]*|*mt65xx*|drivers/usb/mtu3/*) return 0 ;;

        # Android vendor-hook / binder surface (primary vendor customization site)
        drivers/android/*|include/trace/hooks/*|include/linux/android_kabi.h) return 0 ;;

        # core subsystems, always compiled
        kernel/*|mm/*|block/*|security/*|init/*|ipc/*|crypto/*) return 0 ;;

        # build system
        Makefile|scripts/*|build.config*|arch/arm64/configs/*) return 0 ;;

        # heavily-used driver subsystems (host both MTK variants and used cores)
        drivers/usb/*|drivers/mmc/*|drivers/scsi/ufs/*|drivers/tty/*|drivers/base/*|\
        drivers/of/*|drivers/clk/*|drivers/pinctrl/*|drivers/regulator/*|\
        drivers/iommu/*|drivers/dma/*|drivers/soc/*|drivers/char/*|drivers/misc/*|\
        drivers/power/*|drivers/thermal/*|drivers/rtc/*|drivers/pwm/*|drivers/phy/*|\
        drivers/nvmem/*|drivers/mailbox/*|drivers/remoteproc/*|drivers/rpmsg/*|\
        drivers/gpio/*|drivers/i2c/*|drivers/spi/*|drivers/input/*|drivers/watchdog/*) return 0 ;;

        # used filesystems + VFS core; other filesystems fall through to take-theirs
        fs/f2fs/*|fs/ext4/*|fs/jbd2/*|fs/exfat/*|fs/fat/*|fs/fuse/*|fs/overlayfs/*|\
        fs/incfs/*|fs/erofs/*|fs/crypto/*|fs/verity/*|fs/proc/*|fs/pstore/*|\
        fs/kernfs/*|fs/sysfs/*|fs/configfs/*|fs/notify/*|fs/quota/*|io_uring/*) return 0 ;;
        fs/*/*) return 1 ;;                 # any other filesystem subtree -> ACK
        fs/*)   return 0 ;;                 # top-level VFS core (namei.c, inode.c, ...)

        # used network cores + protocols; exotic protocols fall through to take-theirs
        net/core/*|net/ipv4/*|net/ipv6/*|net/netfilter/*|net/packet/*|net/unix/*|\
        net/xfrm/*|net/netlink/*|net/bluetooth/*|net/mac80211/*|net/wireless/*|\
        net/ethtool/*|net/sched/*|net/tls/*|net/xdp/*|net/bpf/*) return 0 ;;
        net/*/*) return 1 ;;               # exotic protocol subtree -> ACK
        net/*)   return 0 ;;               # top-level socket.c etc.

        # headers
        include/*) return 0 ;;

        *) return 1 ;;
    esac
}

resolved=0; review=0; modeldel=()

while IFS= read -r line; do
    xy="${line:0:2}"; f="${line:3}"
    case "$xy" in
        DD|DU|UD)
            # delete-involving: allowlist paths are decided by hand; others accept
            # removal (drivers removed upstream do not return; local deletions stand)
            if needs_review "$f"; then modeldel+=("$xy $f"); else git rm -q -- "$f" 2>/dev/null && resolved=$((resolved+1)); fi
            continue ;;
        UU|AA|AU|UA) : ;;
        *) continue ;;
    esac
    if needs_review "$f"; then
        review=$((review+1))
    else
        if git checkout --theirs -- "$f" 2>/dev/null; then git add -- "$f"; else git rm -q -- "$f" 2>/dev/null; fi
        resolved=$((resolved+1))
    fi
done < <(git status --porcelain=v1)

# Emit the review set, split MTK vs the rest, for ordered hand-resolution.
git diff --name-only --diff-filter=U > /tmp/review.all
grep -iE 'mediatek|mtk|mt6[0-9]{3}|mt65xx|mtu3|drivers/android|trace/hooks' /tmp/review.all > /tmp/review.mtk_vendor || true
grep -ivE 'mediatek|mtk|mt6[0-9]{3}|mt65xx|mtu3|drivers/android|trace/hooks' /tmp/review.all > /tmp/review.core || true

echo "auto-resolved toward ACK:      $resolved"
echo "modify/delete, manual:         ${#modeldel[@]}   -> printed below"
echo "MTK/vendor, hand three-way:    $(wc -l < /tmp/review.mtk_vendor)   -> /tmp/review.mtk_vendor"
echo "core/arm64, hand three-way:    $(wc -l < /tmp/review.core)   -> /tmp/review.core"
echo "total remaining unmerged:      $(git diff --name-only --diff-filter=U | wc -l)"
[ "${#modeldel[@]}" -gt 0 ] && printf '  %s\n' "${modeldel[@]}"
