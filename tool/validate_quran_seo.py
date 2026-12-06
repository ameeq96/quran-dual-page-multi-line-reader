#!/usr/bin/env python3
"""Validate the static SEO pages under web/: markup, structured data, links and sitemap.

Run after tool/build_quran_seo.py. Exits non-zero and lists every problem found.
"""

from __future__ import annotations

from html.parser import HTMLParser
import json
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

SITE = "https://quranreading.online"
INFO_SLUGS = ("about", "reader-guide", "privacy-policy", "terms-of-service", "contact", "content-sources")
SUPPORT_EMAIL = "mailto:admin@opplexify.com"
VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}
# Build output that only exists after `flutter build web`, mapped to its source in the repository.
BUILD_PATHS = {"/assets/assets/": "assets/", "/main.dart.js": None}


class Page(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.stack: list[str] = []
        self.errors: list[str] = []
        self.ids: list[str] = []
        self.links: list[str] = []
        self.meta: dict[str, list[str]] = {}
        self.headings: list[tuple[int, str]] = []
        self.json_ld: list[str] = []
        self.title = ""
        self.html_lang = None
        self.canonical: list[str] = []
        self.arabic_without_dir = 0
        self.images_without_alt = 0
        self._capture: list[str] | None = None

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        values = dict(attrs)
        if len(values) != len(attrs):
            self.errors.append(f"duplicate attribute on <{tag}>")
        if "id" in values:
            self.ids.append(values["id"] or "")
        if tag == "html":
            self.html_lang = values.get("lang")
        if values.get("lang") == "ar" and values.get("dir") != "rtl":
            self.arabic_without_dir += 1
        if tag == "img" and "alt" not in values:
            self.images_without_alt += 1
        if tag == "a" and "href" in values:
            self.links.append(values["href"] or "")
        if tag == "link" and values.get("rel") == "canonical":
            self.canonical.append(values.get("href") or "")
        if tag == "link" and values.get("rel") in {"stylesheet", "icon", "apple-touch-icon", "prev", "next", "manifest"}:
            self.links.append(values.get("href") or "")
        if tag == "meta":
            key = values.get("name") or values.get("property")
            if key:
                self.meta.setdefault(key, []).append(values.get("content") or "")
        if tag in VOID:
            return
        self.stack.append(tag)
        if tag in {"title", "h1", "h2", "h3", "h4"} or (tag == "script" and values.get("type") == "application/ld+json"):
            self._capture = []

    def handle_endtag(self, tag: str) -> None:
        if tag in VOID:
            return
        if not self.stack or self.stack[-1] != tag:
            self.errors.append(f"</{tag}> closes <{self.stack[-1] if self.stack else 'nothing'}> at line {self.getpos()[0]}")
            if tag in self.stack:
                while self.stack and self.stack.pop() != tag:
                    pass
            return
        self.stack.pop()
        if self._capture is not None and tag in {"title", "h1", "h2", "h3", "h4", "script"}:
            text = "".join(self._capture)
            self._capture = None
            if tag == "title":
                self.title = text.strip()
            elif tag == "script":
                self.json_ld.append(text)
            else:
                self.headings.append((int(tag[1]), " ".join(text.split())))

    def handle_data(self, data: str) -> None:
        if self._capture is not None:
            self._capture.append(data)


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    web = root / "web"
    problems: list[str] = []
    pages = {SITE + "/": web / "index.html", SITE + "/surah/": web / "surah" / "index.html"}
    pages.update({f"{SITE}/surah/{path.parent.name}/": path for path in sorted(web.glob("surah/*/index.html"))})
    pages.update({f"{SITE}/{slug}/": web / slug / "index.html" for slug in INFO_SLUGS})
    if len(pages) != 122:
        problems.append("Expected the homepage, Surah hub, 114 Surahs and six approved information pages")
    titles: dict[str, str] = {}
    descriptions: dict[str, str] = {}
    link_count = json_ld_count = 0

    def resolves(href: str, page_url: str) -> bool:
        if href.startswith("mailto:"):
            return href == SUPPORT_EMAIL
        if href.startswith(("https://", "http://")) and not href.startswith(SITE):
            return True  # External links are not fetched here.
        path = href.removeprefix(SITE).split("#", 1)[0]
        if href.startswith("#"):
            return True  # Fragments are checked against the page's ids by the caller.
        path, _, query = path.partition("?")
        if query and not (path == "/" and re.fullmatch(r"surah=([1-9]|[1-9][0-9]|10[0-9]|11[0-4])", query)):
            return False
        if not path.startswith("/"):
            path = "/" + path  # The app shell uses <base href="/">.
        for prefix, source in BUILD_PATHS.items():
            if path.startswith(prefix):
                return source is None or (root / source / path[len(prefix):]).is_file()
        target = web / path.lstrip("/")
        return (target / "index.html").is_file() if path.endswith("/") else target.is_file()

    for url, path in pages.items():
        label = str(path.relative_to(root)).replace("\\", "/")
        if not path.is_file():
            problems.append(f"{label}: missing")
            continue
        page = Page()
        text = path.read_text(encoding="utf-8")
        page.feed(text)
        page.close()
        problems += [f"{label}: {error}" for error in page.errors]
        if page.stack:
            problems.append(f"{label}: unclosed tags {page.stack}")
        if not text.lstrip().lower().startswith("<!doctype html>"):
            problems.append(f"{label}: missing doctype")
        if page.html_lang != "en":
            problems.append(f"{label}: <html lang> is {page.html_lang!r}")
        if page.canonical != [url]:
            problems.append(f"{label}: canonical is {page.canonical}")
        if len(set(page.ids)) != len(page.ids):
            problems.append(f"{label}: duplicate id attributes")
        if page.arabic_without_dir or page.images_without_alt:
            problems.append(f"{label}: {page.arabic_without_dir} Arabic elements without dir, {page.images_without_alt} images without alt")
        if [level for level, _ in page.headings].count(1) != 1:
            problems.append(f"{label}: expected exactly one <h1>")
        previous = 0
        for level, heading in page.headings:
            if level > previous + 1 or not heading:
                problems.append(f"{label}: heading level jumps or is empty at {heading!r}")
            previous = level
        description = (page.meta.get("description") or [""])[0]
        for name in ("description", "robots", "og:title", "og:description", "og:url", "og:image", "og:type",
                     "og:site_name", "twitter:card", "twitter:title", "twitter:description", "twitter:image"):
            if len(page.meta.get(name, [])) != 1 or not page.meta[name][0]:
                problems.append(f"{label}: meta {name} must appear once with content")
        if page.meta.get("og:url") != [url]:
            problems.append(f"{label}: og:url does not match canonical")
        if not 20 <= len(page.title) <= 75:
            problems.append(f"{label}: title length {len(page.title)}")
        if not 70 <= len(description) <= 200:
            problems.append(f"{label}: description length {len(description)}")
        titles.setdefault(page.title, label) == label or problems.append(f"{label}: title duplicates {titles[page.title]}")
        descriptions.setdefault(description, label) == label or problems.append(f"{label}: description duplicates {descriptions[description]}")
        if not page.json_ld:
            problems.append(f"{label}: no JSON-LD")
        for block in page.json_ld:
            json_ld_count += 1
            try:
                graph = json.loads(block)["@graph"]
            except (ValueError, KeyError, TypeError) as error:
                problems.append(f"{label}: invalid JSON-LD ({error})")
                continue
            types = [node.get("@type") for node in graph]
            if url != SITE + "/" and "BreadcrumbList" not in types:
                problems.append(f"{label}: no BreadcrumbList")
            for node in graph:
                for position, item in enumerate(node.get("itemListElement", []), start=1):
                    target = item.get("item") or item.get("url")
                    if item.get("position") != position or target not in pages:
                        problems.append(f"{label}: bad list item {item}")
        if url != SITE + "/":
            required_navigation = {"/", "/surah/", *(f"/{slug}/" for slug in INFO_SLUGS)}
            if not required_navigation.issubset(page.links):
                problems.append(f"{label}: missing shared reader, help or policy navigation")
        for href in page.links:
            link_count += 1
            if href.startswith("#"):
                if href[1:] not in page.ids:
                    problems.append(f"{label}: broken fragment {href}")
            elif not resolves(href, url):
                problems.append(f"{label}: broken link {href}")

    sitemap = ET.parse(web / "sitemap.xml").getroot()
    namespace = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9"}
    locations = [node.findtext("s:loc", namespaces=namespace) for node in sitemap.findall("s:url", namespace)]
    if sorted(locations) != sorted(pages):
        problems.append("web/sitemap.xml: does not list every page exactly once")
    for node in sitemap.findall("s:url", namespace):
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", node.findtext("s:lastmod", default="", namespaces=namespace)):
            problems.append(f"web/sitemap.xml: missing lastmod for {node.findtext('s:loc', namespaces=namespace)}")
    robots = (web / "robots.txt").read_text(encoding="utf-8")
    if f"Sitemap: {SITE}/sitemap.xml" not in robots or "Disallow: /" in robots:
        problems.append("web/robots.txt: sitemap line missing or site disallowed")

    print(json.dumps({"pages": len(pages), "sitemapUrls": len(locations), "internalLinksChecked": link_count,
                      "jsonLdBlocks": json_ld_count, "uniqueTitles": len(titles),
                      "uniqueDescriptions": len(descriptions), "problems": len(problems)}))
    for problem in problems[:50]:
        print(problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
