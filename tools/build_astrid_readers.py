#!/usr/bin/env python3
"""Builds Astrid's "what readers think" data for the books on her shelf (AstridLibrary.swift).

Persona v0.4: reader_view = rating, number of ratings, top reader moods, and short liked / disliked
phrases built at catalogue time from aggregated reader tags (never quoted reviews, never reviewer names).
Source: Hardcover (reader ratings, mood tags and character tags). The token is read from Secrets.env on this
computer only and never goes into the app; the app ships the finished JSON.

Run: python3 tools/build_astrid_readers.py   (writes ios/QuietReading/Features/Companion/astrid-readers.json)
"""
import json, re, time, urllib.request, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
LIB = ROOT / "ios/QuietReading/Features/Companion/AstridLibrary.swift"
OUT = ROOT / "ios/QuietReading/Features/Companion/astrid-readers.json"

token = next(l.split("=", 1)[1].strip().strip('"') for l in open(ROOT / "Secrets.env") if l.startswith("HARDCOVER_TOKEN"))
if not token.lower().startswith("bearer"):
    token = "Bearer " + token

def gql(query, variables):
    req = urllib.request.Request("https://api.hardcover.app/v1/graphql",
                                 data=json.dumps({"query": query, "variables": variables}).encode(),
                                 headers={"content-type": "application/json", "authorization": token, "user-agent": "QuietReading-catalogue"})
    return json.load(urllib.request.urlopen(req, timeout=60))

QUERY = """query($t: String!) { books(where: {title: {_eq: $t}}, order_by: {users_read_count: desc}, limit: 5) {
  title rating ratings_count cached_tags contributions { author { name } } } }"""

def key(s):
    return "".join(c for c in s.lower() if c.isalnum())

def counts(tags, cat):
    return {t["tag"].lower(): t["count"] for t in tags.get(cat, []) if t.get("tag")}

def view(book):
    tags = book.get("cached_tags") or {}
    moods_raw = counts(tags, "Mood")
    total = sum(moods_raw.values()) or 1
    moods = [m for m, n in sorted(moods_raw.items(), key=lambda x: -x[1]) if n >= 5 and n / total >= 0.08][:3]
    t = counts(tags, "Tag")
    liked, disliked = [], []
    def pair(good, bad, like_phrase, dislike_phrase):
        g, b = t.get(good, 0), t.get(bad, 0)
        if g >= 10 and g >= 1.5 * b:
            liked.append(like_phrase)
        if b >= 10 and b >= 0.3 * (g + b):
            disliked.append(dislike_phrase)
    pair("loveable characters", "unloveable characters", "the characters", "the characters hard to like")
    pair("strong character development", "weak character development", "how the characters grow", "the characters a little thin")
    drive = {k: t.get(k, 0) for k in ("character driven", "plot driven")}
    if drive["character driven"] >= 15 and drive["character driven"] >= 2 * drive["plot driven"]:
        liked.append("its focus on character")
    elif drive["plot driven"] >= 15 and drive["plot driven"] >= 2 * drive["character driven"]:
        liked.append("its plot")
    return {
        "rating": round(book["rating"], 1) if book.get("rating") else None,
        "ratings_count": book.get("ratings_count") or 0,
        "top_moods": moods,
        "liked": liked[:2],
        "disliked": disliked[:1],
        "enough_data": (book.get("ratings_count") or 0) >= 25 and len(moods) >= 2,
    }

entries = re.findall(r'\.init\(title: "((?:[^"\\]|\\.)*)", author: "((?:[^"\\]|\\.)*)"', LIB.read_text())
out = {}
for title, author in entries:
    surname = author.split(",")[0].split()[-1].lower()
    try:
        books = gql(QUERY, {"t": title})["data"]["books"]
    except Exception as e:
        print("skip", title, "(", type(e).__name__, ")")
        continue
    match = next((b for b in books if any(surname in (c["author"]["name"] or "").lower() for c in b["contributions"] if c.get("author"))), None)
    if not match:
        print("not found:", title)
        continue
    out[key(title)] = {"title": title, **view(match)}
    v = out[key(title)]
    print(f'{title}: {v["rating"]} ({v["ratings_count"]}) moods={v["top_moods"]} liked={v["liked"]} disliked={v["disliked"]}')
    time.sleep(1.1)   # Hardcover asks for about one request a second

OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False, sort_keys=True) + "\n")
print(f"{len(out)} of {len(entries)} books → {OUT.relative_to(ROOT)}")
