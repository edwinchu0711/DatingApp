#!/usr/bin/env python3
"""Exclude dev-only plugins from Flutter's generated release registrant.

Flutter writes the legacy Android registrant into ``android/app/src/main``.
With the current SDK it includes dev plugins after ``flutter pub get``, while
Gradle correctly omits those plugin projects from the release classpath.  This
script reconciles the generated Java file with Flutter's own
``dev_dependency`` metadata before a release build.  It never edits pubspec or
application source files.
"""

from __future__ import annotations

import json
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1]
PLUGIN_METADATA = ROOT / ".flutter-plugins-dependencies"
REGISTRANT = (
    ROOT
    / "android"
    / "app"
    / "src"
    / "main"
    / "java"
    / "io"
    / "flutter"
    / "plugins"
    / "GeneratedPluginRegistrant.java"
)


def prepare() -> list[str]:
    metadata = json.loads(PLUGIN_METADATA.read_text(encoding="utf-8"))
    android_plugins = metadata.get("plugins", {}).get("android", [])
    dev_plugins = sorted({
        str(plugin.get("name") or "")
        for plugin in android_plugins
        if plugin.get("dev_dependency") is True and plugin.get("name")
    })
    source = REGISTRANT.read_text(encoding="utf-8")
    removed: list[str] = []
    for name in dev_plugins:
        marker = f'Error registering plugin {name},'
        if marker not in source:
            continue
        block = re.compile(
            r"\n    try \{\n"
            r"(?:(?!\n    try \{).)*?"
            + re.escape(marker)
            + r"(?:(?!\n    try \{).)*?\n    \}\n",
            re.DOTALL,
        )
        source, count = block.subn("\n", source)
        if count != 1:
            raise RuntimeError(f"unexpected generated block count for {name}: {count}")
        removed.append(name)
    remaining = [name for name in dev_plugins if f'plugin {name},' in source]
    if remaining:
        raise RuntimeError(f"dev plugins remain in release registrant: {remaining}")
    REGISTRANT.write_text(source, encoding="utf-8")
    return removed


if __name__ == "__main__":
    names = prepare()
    print(
        "Prepared Android release plugins"
        + (f": excluded {', '.join(names)}" if names else ".")
    )
