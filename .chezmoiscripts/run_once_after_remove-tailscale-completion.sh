#!/bin/sh
# Work machines got the tailscale completion before .chezmoiignore kept it off them. A tailscale.fish this repo didn't
# ship stays.
f="$HOME/.config/fish/completions/tailscale.fish"
shipped=92918de97e199b380bcf6da184991ce4f5a9999b80cc86c235e1d96bf70da1de
[ -f "$f" ] || exit 0
sum=$(sha256sum "$f" 2>/dev/null || shasum -a 256 "$f")
if [ "${sum%% *}" = "$shipped" ]; then
    rm "$f"
    echo "Removed $f: work machines don't get the tailscale completion."
fi
