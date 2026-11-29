"""地図の見た目（MapLibre スタイル）を作る。

OpenFreeMap の Positron（色数の少ない地図）をもとに、Google マップを簡素化したような
配色に変え、地名を日本語表記にする。出力: native_app/assets/map/hikone_style.json

  python3 -I scripts/build_map_style.py

地図データ: © OpenFreeMap © OpenMapTiles © OpenStreetMap contributors
"""

import json
import pathlib
import urllib.request

SRC = "https://tiles.openfreemap.org/styles/positron"
OUT = pathlib.Path(__file__).resolve().parent.parent / "native_app/assets/map/hikone_style.json"

LAND = "#F5F3EF"
GREEN = "#CDE8C5"
WATER = "#A8D5F2"
BUILDING = "#E9E6E1"
MOTORWAY = "#FCE39A"

FILL = {
    "background": LAND,
    "landuse_residential": "#F0EEE9",
    "park": GREEN,
    "landcover_wood": GREEN,
    "water": WATER,
    "building": BUILDING,
}
LINE = {
    "waterway": WATER,
    "highway_minor": "#FFFFFF",
    "highway_path": "#FFFFFF",
    "highway_major_inner": "#FFFFFF",
    "highway_major_casing": "#DADADA",
    "highway_motorway_inner": MOTORWAY,
    "highway_motorway_bridge_inner": MOTORWAY,
    "highway_motorway_casing": "#E8C56A",
    "highway_motorway_bridge_casing": "#E8C56A",
    "railway": "#C4C4C4",
    "railway_transit": "#C4C4C4",
    "railway_service": "#C4C4C4",
}
# 道路番号の標識や空港名は使わないので消す
DROP = {"highway-shield-non-us", "highway-shield-us-interstate", "road_shield_us", "airport"}

JA_NAME = ["coalesce", ["get", "name:ja"], ["get", "name"]]


def main():
    req = urllib.request.Request(SRC, headers={"User-Agent": "hikone-kurashi-app/0.1"})
    with urllib.request.urlopen(req, timeout=30) as r:
        style = json.load(r)

    layers = []
    for layer in style["layers"]:
        lid = layer["id"]
        if lid in DROP:
            continue
        paint = layer.setdefault("paint", {})
        if lid == "background":
            paint["background-color"] = FILL[lid]
        elif lid in FILL:
            paint["fill-color"] = FILL[lid]
        elif lid in LINE:
            paint["line-color"] = LINE[lid]

        if layer["type"] == "symbol" and "text-field" in layer.get("layout", {}):
            layer["layout"]["text-field"] = JA_NAME
            if lid.startswith("water"):
                paint["text-color"] = "#3E7CB1"
        layers.append(layer)

    style["layers"] = layers
    style["name"] = "Hikone simple (based on OpenFreeMap Positron)"
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(style, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"wrote {OUT} ({len(layers)} layers)")


if __name__ == "__main__":
    main()
