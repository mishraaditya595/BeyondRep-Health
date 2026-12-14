"""Build and upload the exercise drawings (Free Exercise DB, Unlicense).

Never run by the app. Steps, all from the repository root:

  python3 scripts/exercise_images_build.py mapping --fedb-sha <sha>
      rewrites catalog/images/mapping.json (our exercise id -> dataset id)
  python3 scripts/exercise_images_build.py build --fedb-sha <sha> --out DIR
      downloads the mapped drawings, writes 360 px WebP frames and index.json
  python3 scripts/exercise_images_build.py upload --dir DIR
      uploads DIR to the public `exercise-images` bucket under `v1/`
      (env SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY; deploy job only)
"""
import argparse
import io
import json
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COVERAGE = ROOT / "catalog/coverage/free-exercise-db.json"
MAPPING = ROOT / "catalog/images/mapping.json"
RAW = "https://raw.githubusercontent.com/yuhonas/free-exercise-db/{sha}/"
BUCKET = "exercise-images"
PREFIX = "v1"
MAX_SIDE = 360
QUALITY = 72
MAX_FRAME_BYTES = 40 * 1024
FRAMES = 2
CACHE_CONTROL = "public, max-age=31536000, immutable"
# The index changes whenever drawings are added: phones revalidate it daily.
INDEX_CACHE_CONTROL = "public, max-age=300"
PREFERRED = ("covered", "new")
USED = PREFERRED + ("alias",)
# Drawings the owner picked by hand; they beat the coverage match.
OVERRIDES = {
    "builtin.v1.lat-pulldown": "Wide-Grip_Lat_Pulldown",
    # The coverage match is the bar trainer; the stone drawing shows the lift.
    "builtin.v1.atlas-stone-load": "Atlas_Stones",
    # Release 9: no source row of its own; the sandbag load drawing shows the
    # same bear hug. Frames are stored per exercise, so a drawing may serve two.
    "builtin.v1.sandbag-bear-hug-carry": "Sandbag_Load",
}
# Exercises whose matched drawing shows a different movement (owner review of
# release 7); they keep the fallback tile.
NO_DRAWING = {
    "builtin.v1.band-hip-adduction",
    "builtin.v1.spiderman-lunge",
    "builtin.v1.couch-stretch",
    "builtin.v1.foam-roller-biceps",
    "builtin.v1.reverse-lunge",
    # Release 8: the drawing holds clubs, the exercise uses dumbbells.
    "builtin.v1.dumbbell-crucifix-hold",
    # Release 9: the Conan's wheel drawing shows a pivot arm, not a barbell.
    "builtin.v1.barbell-zercher-carry",
}


def build_mapping(coverage, fedb, exercise_ids):
    """Our exercise id -> dataset id; covered or new rows beat alias rows.

    Dataset entries without both drawings, and exercises in NO_DRAWING, are
    ignored.
    """
    by_name = {
        entry["name"]: entry["id"]
        for entry in fedb
        if len(entry.get("images", [])) >= FRAMES
    }
    chosen = {}
    for outcomes in (PREFERRED, ("alias",)):
        for item in coverage:
            target = item.get("target")
            if item["outcome"] not in outcomes or target not in exercise_ids:
                continue
            if target in NO_DRAWING:
                continue
            source_id = by_name.get(item["source"])
            if source_id and target not in chosen:
                chosen[target] = source_id
    for target, source_id in OVERRIDES.items():
        if target in exercise_ids and source_id in {e["id"] for e in fedb}:
            chosen[target] = source_id
    return dict(sorted(chosen.items()))


def encode_frame(jpeg):
    from PIL import Image

    image = Image.open(io.BytesIO(jpeg)).convert("RGB")
    image.thumbnail((MAX_SIDE, MAX_SIDE))
    out = io.BytesIO()
    image.save(out, "WEBP", quality=QUALITY, method=6)
    data = out.getvalue()
    if len(data) > MAX_FRAME_BYTES:
        raise ValueError(f"frame is {len(data)} bytes, limit {MAX_FRAME_BYTES}")
    return data


def build_index(mapping):
    return {"version": 1, "frames": {key: FRAMES for key in sorted(mapping)}}


def _get(url):
    with urllib.request.urlopen(url, timeout=60) as response:
        return response.read()


def _load_fedb(sha):
    return json.loads(_get(RAW.format(sha=sha) + "dist/exercises.json"))


def _exercise_ids():
    ids = set()
    for path in (ROOT / "catalog/exercises").glob("*.json"):
        ids.update(item["id"] for item in json.loads(path.read_text("utf-8")))
    return ids


def cmd_mapping(args):
    coverage = json.loads(COVERAGE.read_text("utf-8"))
    mapping = build_mapping(coverage, _load_fedb(args.fedb_sha), _exercise_ids())
    MAPPING.parent.mkdir(parents=True, exist_ok=True)
    MAPPING.write_text(json.dumps(mapping, indent=1, ensure_ascii=False) + "\n", "utf-8")
    print(f"mapping: {len(mapping)} exercises")


def cmd_build(args):
    mapping = json.loads(MAPPING.read_text("utf-8"))
    out = Path(args.out)
    total = 0
    for exercise_id, source_id in mapping.items():
        folder = out / PREFIX / exercise_id
        folder.mkdir(parents=True, exist_ok=True)
        for frame in range(FRAMES):
            jpeg = _get(RAW.format(sha=args.fedb_sha) + f"exercises/{source_id}/{frame}.jpg")
            data = encode_frame(jpeg)
            (folder / f"{frame}.webp").write_bytes(data)
            total += len(data)
    (out / PREFIX / "index.json").write_text(
        json.dumps(build_index(mapping), sort_keys=True, separators=(",", ":")), "utf-8"
    )
    print(f"built {len(mapping)} exercises, {total / 1e6:.1f} MB")


def upload_headers(token, kind):
    """Headers for one object; only the index may change after upload."""
    return {
        "Authorization": f"Bearer {token}",
        "Content-Type": kind,
        "Cache-Control": INDEX_CACHE_CONTROL
        if kind == "application/json"
        else CACHE_CONTROL,
        "x-upsert": "true",
    }


def _upload(base, key, path, kind):
    url = f"{base}/storage/v1/object/{BUCKET}/{urllib.parse.quote(path)}"
    request = urllib.request.Request(
        url,
        data=key["body"],
        method="POST",
        headers=upload_headers(key["token"], kind),
    )
    urllib.request.urlopen(request, timeout=60).read()


def cmd_upload(args):
    base = os.environ["SUPABASE_URL"].rstrip("/")
    token = os.environ["SUPABASE_SERVICE_ROLE_KEY"]
    root = Path(args.dir)
    count = 0
    for path in sorted(p for p in (root / PREFIX).rglob("*") if p.is_file()):
        kind = "application/json" if path.suffix == ".json" else "image/webp"
        _upload(base, {"token": token, "body": path.read_bytes()},
                path.relative_to(root).as_posix(), kind)
        count += 1
    print(f"uploaded {count} files")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    for name, fn in (("mapping", cmd_mapping), ("build", cmd_build)):
        p = sub.add_parser(name)
        p.add_argument("--fedb-sha", required=True)
        if name == "build":
            p.add_argument("--out", required=True)
        p.set_defaults(fn=fn)
    p = sub.add_parser("upload")
    p.add_argument("--dir", required=True)
    p.set_defaults(fn=cmd_upload)
    args = parser.parse_args(argv)
    args.fn(args)


if __name__ == "__main__":
    sys.exit(main())
