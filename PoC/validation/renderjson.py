"""Reads DocC render JSON. Usage: renderjson.py <archive> <page path below data/documentation>"""
import json, os, sys


def load(archive, page):
    with open(os.path.join(archive, "data", "documentation", page.lower() + ".json")) as f:
        return json.load(f)


def walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value)


def code_listings(archive, page):
    """Every rendered code block of a page, as a list of line lists."""
    content = load(archive, page).get("primaryContentSections", [])
    return [n["code"] for n in walk(content) if n.get("type") == "codeListing"]


def links(archive, page):
    """External URLs referenced from a page."""
    refs = load(archive, page).get("references", {})
    return sorted(r["url"] for r in refs.values() if r.get("type") == "link")


if __name__ == "__main__":
    for i, code in enumerate(code_listings(sys.argv[1], sys.argv[2]), 1):
        print(f"--- code block {i} ({len(code)} lines)")
        print("\n".join(code))
    for url in links(sys.argv[1], sys.argv[2]):
        print("link:", url)
