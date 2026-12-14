"""Turns commit subjects (stdin, one per line) into grouped Markdown release notes.

feat → ### Nouveautés, fix → ### Corrections, perf → ### Performances.
Other types (chore, docs, style, refactor, test, ci) are internal and left out.
"""
import re
import sys

SECTIONS = [("feat", "Nouveautés"), ("fix", "Corrections"), ("perf", "Performances")]
PATTERN = re.compile(r"^(\w+)(\([^)]*\))?!?:\s*(.+)$")

groups = {kind: [] for kind, _ in SECTIONS}
for line in sys.stdin:
    match = PATTERN.match(line.strip())
    if match and match.group(1) in groups:
        text = match.group(3)
        groups[match.group(1)].append(text[0].upper() + text[1:])

out = []
for kind, title in SECTIONS:
    if groups[kind]:
        out.append(f"### {title}")
        out.extend(f"- {item}" for item in groups[kind])
        out.append("")
print("\n".join(out).strip())
