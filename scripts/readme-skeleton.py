#!/usr/bin/env python3
"""Create a README.md.gotmpl for a chart that does not have one yet.

    python3 scripts/readme-skeleton.py charts/<chart>

Writes the standard skeleton (shared header, install, requirements, a
"Required values" table built from the chart's `required` guards, the
generated parameters table and footer) with a placeholder for the
chart-specific text. Fill that in, then run `make docs`.
Existing README.md.gotmpl files are never overwritten.
"""
import pathlib
import re
import sys


def values_description(chart: pathlib.Path, key: str) -> str:
    """The helm-docs description of `key` in values.yaml, without a leading "Required."."""
    text = (chart / "values.yaml").read_text(encoding="utf-8")
    m = re.search(r"^\s*# " + re.escape(key) + r" -- (.*)$", text, flags=re.M)
    desc = re.sub(r"^Required\.?\s*", "", m.group(1).strip()) if m else ""
    return desc


def required_values(chart: pathlib.Path) -> dict:
    found = {}
    for f in sorted((chart / "templates").rglob("*")):
        if not f.is_file():
            continue
        for m in re.finditer(r'required "([^"]+)"', f.read_text(encoding="utf-8")):
            msg = m.group(1)
            key = msg.split(" ")[0]
            why = re.sub(r"^(is )?required\b\s*[:-]?\s*", "", msg[len(key):].strip(), flags=re.I)
            if why.startswith("(") and ")" in why:
                inner, _, rest = why[1:].partition(")")
                rest = rest.strip(" -:")
                why = inner + (". " + rest[:1].upper() + rest[1:] if rest else "")
            why = why.strip() or values_description(chart, key)
            why = (why[:1].upper() + why[1:]).replace("|", "\\|") if why else "Required."
            if key not in found or len(why) > len(found[key]):
                found[key] = why
    return found


def required_table(chart: pathlib.Path) -> str:
    req = required_values(chart)
    if not req:
        return ""
    rows = ["## Required values", "", "The chart refuses to render until these are set:", "",
            "| Value | Why |", "|-------|-----|"]
    rows += [f"| `{k}` | {why} |" for k, why in req.items()]
    return "\n".join(rows)


def skeleton(chart: pathlib.Path, body: str = "TODO: what this chart deploys and how it fits into m8flow.") -> str:
    parts = ['{{ template "m8flow.header" . }}', body.strip(), '{{ template "m8flow.deprecated" . }}',
             '{{ template "m8flow.install" . }}', '{{ template "m8flow.requirements" . }}']
    table = required_table(chart)
    if table:
        parts.append(table)
    parts += ['{{ template "m8flow.values" . }}', '{{ template "m8flow.footer" . }}']
    return "\n\n".join(parts) + "\n"


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    chart = pathlib.Path(sys.argv[1])
    target = chart / "README.md.gotmpl"
    if target.exists():
        sys.exit(f"{target} already exists; edit it instead.")
    target.write_text(skeleton(chart), encoding="utf-8", newline="\n")
    print(f"wrote {target}")
