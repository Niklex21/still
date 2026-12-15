"""Check the public site and README offline before a release."""

import json
import re
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
README = ROOT / "README.md"
RELEASE = "https://github.com/Niklex21/still/releases/download/"


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.ids = set()
        self.refs = []
        self.path = path
        self.downloads = set()
        self.canonical = None
        self.preview = {}
        self.schema = False
        self.feed(path.read_text(encoding="utf-8"))
        self.close()

    def handle_starttag(self, tag, attributes):
        attributes = dict(attributes)
        if tag == "img" and "alt" not in attributes:
            raise ValueError(f"{self.path} image missing alt at {self.getpos()}")
        if "id" in attributes:
            name = attributes["id"]
            if name in self.ids:
                raise ValueError(f"{self.path} duplicate id {name}")
            self.ids.add(name)
        if tag == "link" and attributes.get("rel") == "canonical":
            self.canonical = attributes["href"]
        if tag == "link" and attributes.get("rel") in {"apple-touch-icon", "image_src"}:
            self.preview[attributes["rel"]] = attributes["href"]
        if tag == "meta":
            key = attributes.get("property", attributes.get("name", ""))
            if key.startswith(("og:", "twitter:")):
                if key in self.preview:
                    raise ValueError(f"{self.path} has duplicate {key} metadata")
                self.preview[key] = attributes["content"]
        if tag == "script":
            self.schema = attributes.get("type") == "application/ld+json"
        for key in ["href", "src", "poster"]:
            if key in attributes:
                self.refs.append(attributes[key])
        if "srcset" in attributes:
            self.refs.extend(entry.split()[0] for entry in attributes["srcset"].split(","))
        if "data-open" in attributes:
            # The markup dialog loads the full sample by ID, even on a small screen.
            self.refs.append("assets/" + attributes["data-open"] + ".webp")
        for key in ["aria-labelledby", "aria-describedby", "aria-controls"]:
            self.refs.extend("#" + name for name in attributes.get(key, "").split())

    def handle_data(self, data):
        if self.schema:
            app = json.loads(data)
            self.preview["schema:image"] = app.get("image")
            if "downloadUrl" in app:
                self.downloads.add(app["downloadUrl"])
            self.refs.extend(app[k] for k in ("screenshot", "image", "url") if k in app)

    def handle_endtag(self, tag):
        if tag == "script":
            self.schema = False


def check_link(source, value, pages, host):
    ref = urlsplit(value)
    path = unquote(ref.path)
    fragment = unquote(ref.fragment)
    if ref.netloc == host:
        # Test absolute links to our own site against the local candidate.
        target = DOCS / path.lstrip("/")
    elif ref.netloc or ref.scheme:
        return
    elif path.startswith("/"):
        target = DOCS / path.lstrip("/")
    else:
        target = source.parent / path if path else source
    target = target.resolve()
    root = ROOT if source == README else DOCS
    if target.is_dir() and (target == DOCS or DOCS in target.parents):
        target /= "index.html"
    if root not in target.parents or not target.exists():
        raise ValueError(f"{source} has a broken local link to {value}")
    if fragment and target in pages and fragment not in pages[target].ids:
        raise ValueError(f"{source} has a broken fragment in {value}")
    if fragment and target.suffix == ".md":
        headings = re.findall(r"^#{1,6} (.*)$", target.read_text(encoding="utf-8"), re.M)
        anchors = {re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-") for h in headings}
        if fragment not in anchors:
            raise ValueError(f"{source} has a broken Markdown heading in {value}")


def check_preview(page, host):
    fields = page.preview
    image = fields.get("og:image", "")
    if not re.fullmatch(rf"https://{re.escape(host)}/assets/[\w.-]+\.jpg", image):
        raise ValueError(f"Use a direct HTTPS preview JPEG in {page.path}")
    # Some clients only request the beginning of the page.
    if image.encode() not in page.path.read_bytes()[:1024]:
        raise ValueError(f"Keep the preview image URL early in {page.path}")
    expected = {
        "og:url": page.canonical, "og:site_name": "Still", "og:image:secure_url": image,
        "og:image:type": "image/jpeg", "og:image:width": "1200", "og:image:height": "630",
        "twitter:card": "summary_large_image", "image_src": image, "schema:image": image,
    }
    for key in ("title", "description", "image", "image:alt"):
        expected[f"twitter:{key}"] = fields.get(f"og:{key}")
    for key, value in expected.items():
        if not value or fields.get(key) != value:
            raise ValueError(f"Missing or inconsistent {key} in {page.path}")
    if not fields.get("apple-touch-icon") or not fields.get("og:type"):
        raise ValueError(f"Missing preview icon or type in {page.path}")
    art = (DOCS / urlsplit(image).path.lstrip("/")).read_bytes()
    if not art.startswith(b"\xff\xd8\xff") or not art.endswith(b"\xff\xd9") or len(art) > 300_000:
        raise ValueError(f"Use a compact JPEG for the preview in {page.path}")


def check_site():
    pages = {path: Page(path) for path in DOCS.rglob("*.html")}
    home, guide = DOCS / "index.html", DOCS / "guide/index.html"
    compare = DOCS / "compare/index.html"
    if not {home, guide, compare} <= pages.keys():
        raise ValueError("Keep the homepage, guide and comparison available.")
    config = json.loads((DOCS / "analytics.json").read_text())
    release = (ROOT / "Resources/release-usage.env").read_text()
    token = re.search(r"^STILL_USAGE_TOKEN=(phc_[a-zA-Z0-9_]+)$", release, re.M)
    if not token or config != {"token": token[1]}:
        raise ValueError("Use only the public Still ingestion token in the site configuration.")
    for path in DOCS.rglob("*"):
        if path.is_symlink() or path.suffix.lower() == ".zip" or path.name.lower() in {
            "launch-kit", "kit", "private", "social.md", "still-brand-guide.pdf",
        }:
            raise ValueError(f"Keep private launch materials and archives outside docs: {path}")
    host = urlsplit(pages[home].canonical or "").hostname
    if not host:
        raise ValueError("Set an absolute canonical URL for the website.")
    if (DOCS / "CNAME").read_text().strip() != host or not (DOCS / ".nojekyll").is_file():
        raise ValueError("Match the GitHub Pages domain to the canonical host and keep .nojekyll.")
    for path, page in pages.items():
        relative = path.relative_to(DOCS).as_posix().removesuffix("index.html")
        if page.canonical != f"https://{host}/{relative}":
            raise ValueError(f"Use the public HTTPS address for {path}.")
        check_preview(page, host)
        if sum(urlsplit(ref).path.split("/")[-1] == "analytics.js" for ref in page.refs) != 1:
            raise ValueError(f"Include the website counter exactly once in {path}.")
    if f"Sitemap: https://{host}/sitemap.xml" not in (DOCS / "robots.txt").read_text():
        raise ValueError("Point robots.txt at the public sitemap.")
    sitemap = ET.parse(DOCS / "sitemap.xml")
    locations = {n.text for n in sitemap.findall(".//{*}loc")}
    if locations != {page.canonical for page in pages.values()}:
        raise ValueError("Match the sitemap to the public pages.")
    downloads = pages[home].downloads
    if len(downloads) != 1 or not next(iter(downloads)).startswith(RELEASE):
        raise ValueError(f"Set the GitHub DMG in the homepage metadata. Found {downloads}")

    refs = {path: page.refs for path, page in pages.items()}
    for css in DOCS.rglob("*.css"):
        refs[css] = re.findall(r'url\(["\']?([^)"\']+)', css.read_text(encoding="utf-8"))
    for path in [README, DOCS / "llms.txt"]:
        refs[path] = re.findall(r"\]\(([^\s)]+)\)", path.read_text(encoding="utf-8"))
    for path, links in refs.items():
        if path in (home, guide, compare, README):
            assets = {link for link in links if urlsplit(link).path.endswith(".dmg")}
            if assets != downloads:
                raise ValueError(f"Use the same release in {path} and the metadata: {downloads}")
        for value in links:
            check_link(path, value, pages, host)
    print(f"Checked {len(pages)} public pages and {sum(map(len, refs.values()))} references, including README.")
    print("Download", next(iter(downloads)))


if __name__ == "__main__":
    check_site()
