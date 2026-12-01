"""Generate the Daylight route map styles (MapLibre style spec v8).

Writes apps/mobile/assets/map/route_light.json and route_dark.json. The vector
source URL and glyphs URL are placeholders ({{TILEJSON_URL}}, {{GLYPHS_URL}})
that the app fills in at runtime, so no hosted address is committed.
Run from the repository root: python3 scripts/map_styles.py
"""
import json
from pathlib import Path

OUT_DIR = Path(__file__).resolve().parent.parent / "apps" / "mobile" / "assets" / "map"
SRC = {"openmaptiles": {"type": "vector", "url": "{{TILEJSON_URL}}"}}
GLYPHS = "{{GLYPHS_URL}}"


def W(a, b):  # road width by zoom
    return ["interpolate", ["exponential", 1.6], ["zoom"], 12, a*0.4, 14, a, 16, b*0.45, 18, b]
def road(cls_list, color, casing, wmin, wmax, cw=1.0, sid=None, dash=None):
    f = ["all", ["in", ["get", "class"], ["literal", cls_list]], ["!=", ["get", "brunnel"], "tunnel"]]
    ls = []
    if casing:
        ls.append({"id": f"{sid}-case", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "filter": f,
                   "layout": {"line-cap": "round", "line-join": "round"},
                   "paint": {"line-color": casing, "line-width": ["interpolate", ["exponential", 1.6], ["zoom"], 12, wmin*0.4+cw, 14, wmin+cw*2, 16, wmax*0.45+cw*2, 18, wmax+cw*3]}})
    p = {"line-color": color, "line-width": W(wmin, wmax)}
    if dash: p["line-dasharray"] = dash
    ls.append({"id": sid, "type": "line", "source": "openmaptiles", "source-layer": "transportation", "filter": f,
               "layout": {"line-cap": "round", "line-join": "round"}, "paint": p})
    return ls
def style(name, c, casing_roads=True):
    L = [{"id": "bg", "type": "background", "paint": {"background-color": c["land"]}},
      {"id": "landuse", "type": "fill", "source": "openmaptiles", "source-layer": "landuse",
       "filter": ["in", ["get", "class"], ["literal", ["residential", "commercial", "retail", "industrial", "school", "university", "hospital"]]],
       "paint": {"fill-color": c["urban"]}},
      {"id": "grass", "type": "fill", "source": "openmaptiles", "source-layer": "landcover",
       "filter": ["in", ["get", "class"], ["literal", ["grass", "wood", "farmland", "wetland"]]],
       "paint": {"fill-color": ["match", ["get", "class"], "wood", c["wood"], c["park"]], "fill-opacity": 0.9}},
      {"id": "park", "type": "fill", "source": "openmaptiles", "source-layer": "park", "paint": {"fill-color": c["park"]}},
      {"id": "pitch", "type": "fill", "source": "openmaptiles", "source-layer": "landuse",
       "filter": ["in", ["get", "class"], ["literal", ["pitch", "stadium", "playground"]]], "paint": {"fill-color": c["wood"]}},
      {"id": "water", "type": "fill", "source": "openmaptiles", "source-layer": "water", "paint": {"fill-color": c["water"]}},
      {"id": "waterway", "type": "line", "source": "openmaptiles", "source-layer": "waterway",
       "paint": {"line-color": c["water"], "line-width": ["interpolate", ["linear"], ["zoom"], 13, 1, 18, 4]}},
      {"id": "building", "type": "fill", "source": "openmaptiles", "source-layer": "building", "minzoom": 13,
       "paint": {"fill-color": c["building"], "fill-outline-color": c["building_edge"],
                 "fill-opacity": ["interpolate", ["linear"], ["zoom"], 13, 0, 14, 1]}},
      {"id": "rail", "type": "line", "source": "openmaptiles", "source-layer": "transportation",
       "filter": ["in", ["get", "class"], ["literal", ["rail", "transit"]]],
       "paint": {"line-color": c["rail"], "line-width": 1}},
    ]
    cas = c["casing"] if casing_roads else None
    L += road(["path", "track"], c["path"], None, 0.8, 3.5, sid="path")
    L += road(["service", "minor"], c["minor"], cas, 1.2, 10, 0.7, sid="minor")
    L += road(["tertiary", "secondary"], c["major"], cas, 2.2, 15, 0.8, sid="secondary")
    L += road(["primary", "trunk"], c["major"], c.get("major_casing", cas), 3, 19, 0.9, sid="primary")
    L += road(["motorway"], c["motorway"], c.get("motorway_casing", cas), 3.5, 22, 1.0, sid="motorway")
    halo = {"text-halo-color": c["halo"], "text-halo-width": 1.4, "text-halo-blur": 0.5}
    L += [
      {"id": "road-label", "type": "symbol", "source": "openmaptiles", "source-layer": "transportation_name", "minzoom": 13,
       "filter": ["in", ["get", "class"], ["literal", ["primary", "secondary", "tertiary", "trunk", "minor", "motorway"]]],
       "layout": {"symbol-placement": "line", "text-field": ["coalesce", ["get", "name:latin"], ["get", "name"]],
                  "text-font": ["Noto Sans Regular"], "text-size": 11, "text-letter-spacing": 0.02, "text-max-angle": 30},
       "paint": {"text-color": c["label"], **halo}},
      {"id": "water-label", "type": "symbol", "source": "openmaptiles", "source-layer": "water_name", "minzoom": 13,
       "layout": {"text-field": ["coalesce", ["get", "name:latin"], ["get", "name"]], "text-font": ["Noto Sans Regular"], "text-size": 11, "text-max-width": 6},
       "paint": {"text-color": c["water_label"], **halo}},
      {"id": "park-label", "type": "symbol", "source": "openmaptiles", "source-layer": "poi", "minzoom": 13,
       "filter": ["in", ["get", "class"], ["literal", ["park"]]],
       "layout": {"text-field": ["coalesce", ["get", "name:latin"], ["get", "name"]], "text-font": ["Noto Sans Bold"], "text-size": 11, "text-max-width": 7},
       "paint": {"text-color": c["park_label"], **halo}},
      {"id": "place-label", "type": "symbol", "source": "openmaptiles", "source-layer": "place",
       "filter": ["in", ["get", "class"], ["literal", ["suburb", "neighbourhood", "quarter"]]],
       "layout": {"text-field": ["upcase", ["coalesce", ["get", "name:latin"], ["get", "name"]]], "text-font": ["Noto Sans Bold"],
                  "text-size": 10, "text-letter-spacing": 0.18, "text-max-width": 8},
       "paint": {"text-color": c["place"], **halo}},
    ]
    return {"version": 8, "name": name, "sources": SRC, "glyphs": GLYPHS, "layers": L}


PALETTES = {
    "route_light": dict(
        land="#F5F4F0", urban="#F0EEE9", park="#D9ECCB", wood="#CBE5BA", water="#A8D4F2",
        building="#E8E5DE", building_edge="#DCD8CF", rail="#D9D6CF", path="#FFFFFF",
        minor="#FFFFFF", major="#FFFFFF", motorway="#FFE6A6", casing="#E2DED5",
        major_casing="#D8D1C1", motorway_casing="#EDC56A", label="#7C8188", halo="#F5F4F0",
        water_label="#4F86B0", park_label="#4E7E3E", place="#9A9EA3"),
    "route_dark": dict(
        land="#11151B", urban="#13181E", park="#132419", wood="#16301F", water="#0D2438",
        building="#1A2029", building_edge="#222A34", rail="#232B34", path="#2B3540",
        minor="#252D37", major="#313B47", motorway="#5A4A2B", casing="#11151B",
        label="#7D8893", halo="#11151B", water_label="#4F84AD", park_label="#5E9470",
        place="#5B6672"),
}
NAMES = {"route_light": "BeyondRep route light", "route_dark": "BeyondRep route dark"}


def build_styles():
    return {key: style(NAMES[key], palette) for key, palette in PALETTES.items()}


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for key, value in build_styles().items():
        (OUT_DIR / f"{key}.json").write_text(
            json.dumps(value, indent=1, sort_keys=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
