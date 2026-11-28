"""Persist Mero Moji's most recently used emoji and their visibility."""

import fcntl
import json
import sys


RECENT_LIMIT = 16


def load_recents(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return [], True
    if not isinstance(data, dict):
        return [], True
    glyphs = data.get("recent", [])
    if not isinstance(glyphs, list):
        glyphs = []
    unique = dict.fromkeys(glyph for glyph in glyphs if isinstance(glyph, str) and glyph)
    return list(unique)[:RECENT_LIMIT], data.get("show_recents") is not False


def update_recents(path, *, used=None, visible=None):
    try:
        path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        # Merge usage and preference changes from other desktop sessions.
        with path.with_suffix(".lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            recent, show_recents = load_recents(path)
            if used is not None:
                recent = list(dict.fromkeys([used, *recent]))[:RECENT_LIMIT]
            if visible is not None:
                show_recents = visible
            data = {"recent": recent, "show_recents": show_recents}
            temporary = path.with_suffix(".tmp")
            temporary.write_text(json.dumps(data, ensure_ascii=False) + "\n", encoding="utf-8")
            temporary.replace(path)
    except OSError as error:
        # The caller may already have delivered the emoji.
        print(f"Mero Moji could not save recents: {error}", file=sys.stderr)
