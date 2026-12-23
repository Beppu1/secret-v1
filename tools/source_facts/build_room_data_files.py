#!/usr/bin/env python3
"""Build one Definition-of-Done data file per public-room cast from extracted script facts.

Usage: python3 -I build_room_data_files.py <facts_dir> <out_dir>

Every field is either a list of pointers into the cast's script_facts file, or an
explicit MISSING/UNKNOWN entry naming the source that would close it. No values are
invented here; this script only sorts facts that the extractor matched.
"""
import json, os, sys

FIELD_KINDS = {
    "animations": ["member_ref", "member_ref_member", "member_name_prop", "int_list", "threshold", "prop_assign_int", "repeat_range"],
    "interactions": ["register_event", "move_target", "move_expr", "packet_send"],
    "sprite_ids": ["sprite_id", "repeat_ids"],
    "script_objects": ["create_object", "handler"],
}

MISSING = {
    "tile_map": ("MISSING", "Public-room heightmap is not defined in release7 client scripts (Room Interface loads '<room>.room' layout members from the binary cast; occupancy/heightmap came from the server). Needs the room's server model data for the target build."),
    "objects_position_offset_layer_footprint": ("MISSING", "Element positions, registration points and layers are in the '<room>.room' field member of the binary cast hh_room_<name>.cct; footprints/blocking are server-side. Needs the cast file and server model data."),
    "layer_order": ("MISSING", "Defined by locZ values in the '<room>.room' layout member of the binary cast."),
    "art": ("MISSING", "Bitmap members referenced above live in the binary cast hh_room_<name>.cct (and shared casts); not present in any acquired source this session."),
    "audio": ("UNKNOWN", "No sound reference occurs in this cast's release7 scripts (grep -i sound returned nothing for hh_room_*). Any sound members would be in the binary cast."),
    "entry_tile_and_facing": ("MISSING", "Door tile and facing are server model data; not in client scripts."),
    "exits": ("MISSING", "Exit/teleport destinations other than script-sent MOVE targets are server data."),
    "capacity": ("MISSING", "Room capacity is server/navigator data; not in client scripts."),
    "frame_delays_ms": ("UNKNOWN", "Scripts advance frames by update-tick counters (see 'threshold' facts); the update tick rate is set by the engine at runtime and is not stated in these files."),
}

def main():
    facts_dir, out_dir = sys.argv[1], sys.argv[2]
    os.makedirs(out_dir, exist_ok=True)
    for name in sorted(os.listdir(facts_dir)):
        if not name.endswith(".script_facts.json"):
            continue
        doc = json.load(open(os.path.join(facts_dir, name)))
        cast = doc["cast"]
        room = {"cast": cast, "source": doc["source"], "facts_file": f"script_facts/{name}",
                "source_files": doc["files"], "fields": {}}
        nonempty = [f for f in doc["files"] if not f["empty"]]
        for field, kinds in FIELD_KINDS.items():
            idx = [i for i, f in enumerate(doc["facts"]) if f["kind"] in kinds]
            if idx:
                room["fields"][field] = {"status": "SOURCE_FACTS", "fact_indices": idx, "count": len(idx)}
            else:
                reason = "All source scripts for this cast are zero bytes." if not nonempty else "No matching statement in this cast's scripts."
                room["fields"][field] = {"status": "UNKNOWN", "reason": reason}
        for field, (status, need) in MISSING.items():
            room["fields"][field] = {"status": status, "needed": need.replace("<name>", cast[len("hh_room_"):])}
        statuses = [v["status"] for v in room["fields"].values()]
        room["room_status"] = "MISSING" if not nonempty else "PARTIAL SOURCE (scripts only)"
        room["field_status_counts"] = {s: statuses.count(s) for s in sorted(set(statuses))}
        with open(os.path.join(out_dir, f"{cast}.room.json"), "w") as f:
            json.dump(room, f, indent=1)
            f.write("\n")
        print(f"{cast}\t{room['room_status']}\t{room['field_status_counts']}")

if __name__ == "__main__":
    main()
