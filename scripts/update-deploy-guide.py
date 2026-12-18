#!/usr/bin/env python3
"""Refresh the chart-version block in charts/README.md from each Chart.yaml.

    python3 scripts/update-deploy-guide.py

Run by `make docs`; CI fails if the committed guide differs. Standard library
only, so it runs anywhere Python 3 does.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
GUIDE = ROOT / "charts" / "README.md"
START, END = "<!-- chart-versions:start -->", "<!-- chart-versions:end -->"
# Charts the guide does not install: the library chart and the 1.x-only ones.
SKIP = {"common", "m8flow-connector-proxy", "m8flow-frontend"}


def top_level(text: str, key: str) -> str:
    m = re.search(rf"^{key}:\s*['\"]?([^'\"\n]+)['\"]?\s*$", text, re.M)
    if not m:
        sys.exit(f"no top-level {key} in a Chart.yaml")
    return m.group(1).strip()


def block() -> str:
    lines = []
    for chart in sorted((ROOT / "charts").iterdir()):
        chart_yaml = chart / "Chart.yaml"
        if chart.name in SKIP or not chart_yaml.is_file():
            continue
        text = chart_yaml.read_text(encoding="utf-8")
        name, version = top_level(text, "name"), top_level(text, "version")
        var = "V_" + re.sub(r"^m8flow-", "", name).upper().replace("-", "_")
        lines.append(f"export {var}={version}")
    return "\n".join([START, "", "```bash", *lines, "```", "", END])


def main() -> None:
    guide = GUIDE.read_text(encoding="utf-8")
    if START not in guide or END not in guide:
        sys.exit(f"{GUIDE} is missing the {START} / {END} markers")
    head, rest = guide.split(START, 1)
    _, tail = rest.split(END, 1)
    new = head + block() + tail
    if new != guide:
        GUIDE.write_text(new, encoding="utf-8", newline="\n")
        print(f"updated {GUIDE.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
