#!/usr/bin/env python3
"""Score open GitHub issues against a work description and print a verdict.

Usage, from the repo root:
  gh issue list --state open --limit 200 --json number,title,body \
    | python3 -I .claude/skills/_tools/issue-score.py "<work description>"

Prints one line per qualifying issue, best first, then exactly one verdict
line: RELATED_ISSUE=<n>, CANDIDATES=<n1,n2,...>, or NO_RELATED_ISSUE.

Scoring: 3 points per keyword in the title, 1 per keyword in the body,
whole-word matches only. An issue qualifies with at least one title keyword
and a score of 5. It's a strong match with two title keywords or a score of
8. The verdict is RELATED_ISSUE only when exactly one issue qualifies and it
is strong; any other qualifying set is CANDIDATES, for a person to pick.
"""
import json
import re
import sys

STOPWORDS = {
    "about", "after", "also", "been", "before", "being", "from", "have",
    "into", "just", "more", "only", "over", "than", "that", "their", "them",
    "then", "there", "these", "they", "this", "those", "were", "what",
    "when", "where", "which", "while", "will", "with", "without", "would",
    "your",
}
# Words in most titles in this repo; they add no signal.
REPO_NOISE = {
    "issue", "issues", "support", "error", "update", "change", "changes",
    "terraform", "repository", "repo", "repos", "module", "github", "infra",
    "add", "adds", "make", "use", "fix", "feat", "chore", "docs",
}


def keywords(text):
    words = re.findall(r"[a-z0-9]+", text.lower())
    seen = []
    for w in words:
        if len(w) >= 4 and w not in STOPWORDS and w not in REPO_NOISE and w not in seen:
            seen.append(w)
    return seen


def hits(words, text):
    text = (text or "").lower().replace("_", " ")
    return [w for w in words if re.search(r"\b" + re.escape(w) + r"\b", text)]


def main():
    if len(sys.argv) != 2 or not sys.argv[1].strip():
        sys.exit("usage: issue-score.py '<work description>' < issues.json")
    words = keywords(sys.argv[1])
    if not words:
        sys.exit("no usable keywords in the work description; describe the work")
    issues = json.load(sys.stdin)
    scored = []
    for issue in issues:
        t = hits(words, issue.get("title"))
        b = hits(words, issue.get("body"))
        score = 3 * len(t) + len(b)
        if t and score >= 5:
            strong = len(t) >= 2 or score >= 8
            scored.append((score, strong, issue["number"], issue["title"], t))
    scored.sort(key=lambda s: (-s[0], s[2]))
    print("keywords: " + " ".join(words))
    for score, strong, number, title, t in scored:
        tag = "strong" if strong else "weak"
        print(f"#{number}\tscore={score}\t{tag}\ttitle-hits={','.join(t)}\t{title}")
    if len(scored) == 1 and scored[0][1]:
        print(f"RELATED_ISSUE={scored[0][2]}")
    elif scored:
        print("CANDIDATES=" + ",".join(str(s[2]) for s in scored))
    else:
        print("NO_RELATED_ISSUE")


if __name__ == "__main__":
    main()
