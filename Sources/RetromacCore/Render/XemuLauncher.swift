// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// ES-DE's Xbox command on a network library. xemu (QEMU) locks its disc image, and macOS's SMB client
/// refuses the lock ("Failed to lock byte 100"), so the game is copied to this Mac and xemu opens the copy.
/// The cache holds one game: launching another replaces it.
public enum XemuLauncher {
    public static func script(xemu: URL, cache: URL) -> String {
        """
        #!/bin/sh
        # Managed by retromac — edits will be overwritten
        set -u
        src="$1"
        cache=\(quoted(cache.path))
        dest="$cache/$(basename "$src")"
        # Size, modified time and path: a changed or different game is copied again.
        # BSD stat (macOS) and GNU stat (Linux) take different flags.
        if stat -f %z "$src" >/dev/null 2>&1; then size_of() { stat -f %z "$1"; }; stamp_of() { stat -f '%z %m' "$1"; }
        else size_of() { stat -c %s "$1"; }; stamp_of() { stat -c '%s %Y' "$1"; }; fi
        want="$(stamp_of "$src") $src" || exit 1
        if [ ! -f "$dest" ] || [ "$(cat "$cache/.source" 2>/dev/null)" != "$want" ]; then
            rm -rf "$cache" && mkdir -p "$cache" || exit 1
            need=$(size_of "$src")
            free=$(( $(df -k "$cache" | awk 'NR==2 {print $4}') * 1024 ))
            if [ "$free" -lt "$need" ]; then
                gb=$(( need / 1000000000 + 1 ))
                osascript -e "display alert \\"Not enough free space\\" message \\"This Xbox game is copied to your Mac before it starts. Free up about $gb GB and try again.\\"" >/dev/null 2>&1
                exit 1
            fi
            # Copied under a temporary name, so an interrupted copy is never played.
            cp "$src" "$cache/.partial" && mv "$cache/.partial" "$dest" || { rm -rf "$cache"; exit 1; }
            printf '%s' "$want" > "$cache/.source"
        fi
        exec \(quoted(xemu.path)) -dvd_path "$dest"

        """
    }

    /// A single-quoted shell word.
    static func quoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
