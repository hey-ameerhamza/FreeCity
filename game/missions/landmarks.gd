class_name Landmarks
## Discoverable places. Positions resolve against the generated city.
const LIST := {
	"fountain": ["Fennel Fountain", "Centre of the big park. Locals throw in coins before exams.", "park:0"],
	"exchange": ["Meridian Exchange", "Tallest address downtown.", "biz:Meridian Exchange"],
	"kingsbridge": ["Kingsbridge", "The old suspension bridge, west span.", "bridge:5"],
	"meridian": ["Meridian Bridge", "Best view of the skyline at dusk.", "bridge:7"],
	"pier": ["Saltmarsh Shore", "Where Ocean Drive meets the sand.", "node:6,13,0,16"],
	"lookout": ["Summit Lookout", "The whole basin from the northern slope.", "xy:-160,-790"],
	"docks": ["Ironside Gate", "Night shift starts at ten.", "node:12,6"],
	"garden": ["Pocket Garden", "A green square hidden behind Mercer Street.", "park:1"],
	"west_green": ["Alder Green", "Suburban park with the good shade.", "park:2"],
	"embankment": ["North Embankment Steps", "Quiet river wall, loud gulls.", "node:4,7,0,9"],
	"corner": ["Five Lamps Corner", "Old Quarter crossing the trams used to share.", "node:4,5"],
	"eastway": ["Eastway Overlook", "Trucks, hills and long shadows.", "node:14,3,20,0"],
	"lantern": ["Lantern Row", "Arts street. Every other door is a studio.", "node:7,9"],
	"northgate": ["Northgate", "Where the highway leaves town.", "node:7,0,0,-14"],
}

static func where(spec: String) -> Vector3:
	var l := CityLayout.shared()
	var k := spec.get_slice(":", 0)
	var v := spec.get_slice(":", 1)
	var n := v.split_floats(",")
	match k:
		"biz":
			for b in l.businesses: if b.title == v: return b.door_world()
		"park":
			var i := 0
			for b in l.blocks:
				if b.district == CityLayout.District.PARK:
					var first: Vector2i = b.cells[0]
					if l._park_cell[first] == int(v): return Vector3(b.center.x, CityLayout.CURB + .1, b.center.y + 6.5)
				i += 1
		"bridge":
			var a := l.nodes[CityLayout.nid(int(v), CityLayout.RIVER_ROW)]
			var c := l.nodes[CityLayout.nid(int(v), CityLayout.RIVER_ROW + 1)]
			var m := (a + c) * .5
			return Vector3(m.x + 9.2, .3, m.y)
		"node":
			var p := l.nodes[CityLayout.nid(int(n[0]), int(n[1]))]
			var o := Vector2(n[2], n[3]) if n.size() > 3 else Vector2(11, 11)
			return Vector3(p.x + o.x, .2, p.y + o.y)
		"xy": return Vector3(n[0], City.terrain_height(Vector2(n[0], n[1]), CityLayout.BEACH_START + 4.0) + .3, n[1])
	return Vector3.ZERO
