"""Fetch CC0 assets from Poly Haven, in parallel and resumably.

usage: fetch_polyhaven.py textures|models|hdris ID[:RES] ...
Files whose published MD5 already matches are skipped, so re-runs are cheap.
"""
import concurrent.futures as cf, hashlib, json, pathlib, sys, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[2] / "game" / "assets"
UA = {"User-Agent": "asset-fetch/1.0"}
MAPS = {"Diffuse": "albedo", "nor_gl": "normal", "arm": "arm"}


def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
        return r.read()


def save(job):
    url, md5, dest = job
    if dest.exists() and hashlib.md5(dest.read_bytes()).hexdigest() == md5:
        return 0
    data = get(url)
    if hashlib.md5(data).hexdigest() != md5:
        raise RuntimeError(f"checksum mismatch: {url}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(data)
    return len(data)


def plan(kind, spec):
    aid, _, res = spec.partition(":")
    res = res or "1k"
    files = json.loads(get(f"https://api.polyhaven.com/files/{aid}"))
    if kind == "textures":
        out = []
        for src, name in MAPS.items():
            if src in files:
                f = files[src][res]["jpg"]
                out.append((f["url"], f["md5"], ROOT / "textures" / aid / f"{name}.jpg"))
            else:
                print(f"note: {aid} has no {src}")
        return out
    if kind == "hdris":
        f = files["hdri"][res]["hdr"]
        return [(f["url"], f["md5"], ROOT / "hdri" / f"{aid}.hdr")]
    g = files["gltf"][res]["gltf"]
    base = (ROOT / "models" / aid).resolve()
    out = [(g["url"], g["md5"], base / f"{aid}.gltf")]
    for rel, f in g["include"].items():
        dest = (base / rel).resolve()
        if base not in dest.parents:
            raise RuntimeError(f"unsafe path {rel}")
        out.append((f["url"], f["md5"], dest))
    return out


def main():
    kind, specs = sys.argv[1], sys.argv[2:]
    with cf.ThreadPoolExecutor(8) as ex:
        jobs = [j for js in ex.map(lambda s: plan(kind, s), specs) for j in js]
        total = sum(ex.map(save, jobs))
    print(f"{kind}: {len(specs)} assets, {len(jobs)} files, {total / 1e6:.1f} MB downloaded")


if __name__ == "__main__":
    main()
