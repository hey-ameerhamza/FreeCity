class_name Businesses
## Catalogue of enterable businesses: what they sell and how they present themselves.

const TYPES := {
	"supermarket": {"label": "Supermarket", "hours": [7, 23], "color": Color(.16, .42, .26), "icon": "S"},
	"restaurant": {"label": "Restaurant", "hours": [10, 24], "color": Color(.56, .20, .14), "icon": "R"},
	"cafe": {"label": "Café", "hours": [6, 21], "color": Color(.42, .29, .19), "icon": "C"},
	"clothing": {"label": "Clothing", "hours": [9, 21], "color": Color(.24, .27, .38), "icon": "T"},
	"office": {"label": "Offices", "hours": [0, 24], "color": Color(.22, .31, .38), "icon": "O"},
	"apartment": {"label": "Apartments", "hours": [0, 24], "color": Color(.36, .30, .26), "icon": "H"},
	"garage": {"label": "Garage", "hours": [0, 24], "color": Color(.62, .38, .10), "icon": "G"},
	"dealership": {"label": "Car dealer", "hours": [8, 21], "color": Color(.12, .30, .48), "icon": "D"},
}
const ITEMS := {
	"water": {"name": "Spring water", "price": 2, "stamina": 25, "health": 0},
	"sandwich": {"name": "Club sandwich", "price": 7, "stamina": 20, "health": 25},
	"apple": {"name": "Apple", "price": 1, "stamina": 5, "health": 8},
	"medkit": {"name": "First-aid kit", "price": 45, "stamina": 0, "health": 80},
	"torch": {"name": "Torch", "price": 28, "tool": true},
	"espresso": {"name": "Espresso", "price": 3, "stamina": 60, "health": 0},
	"croissant": {"name": "Butter croissant", "price": 4, "stamina": 15, "health": 12},
	"pasta": {"name": "Tagliatelle al ragù", "price": 16, "stamina": 60, "health": 45},
	"steak": {"name": "Rib-eye and chips", "price": 27, "stamina": 80, "health": 70},
	"soup": {"name": "Soup of the day", "price": 9, "stamina": 30, "health": 30},
	"repair_kit": {"name": "Roadside repair kit", "price": 120, "repair": 60},
	"ammo_pistol": {"name": "Pistol rounds, box of 30", "price": 40, "pack": 30, "tool": true},
	"ammo_rifle": {"name": "Rifle rounds, box of 10", "price": 55, "pack": 10, "tool": true},
}
const STOCK := {
	"supermarket": ["water", "apple", "sandwich", "medkit", "torch"],
	"cafe": ["espresso", "croissant", "water", "sandwich"],
	"restaurant": ["soup", "pasta", "steak", "water"],
	"garage": ["repair_kit", "ammo_pistol", "ammo_rifle", "torch"],
}
const VEHICLES := {
	"hatch": {"name": "Calder Finch", "price": 9500, "blurb": "Light, short and easy to park."},
	"sedan": {"name": "Calder Meridian", "price": 18500, "blurb": "Composed four-door with room for five."},
	"pickup": {"name": "Weld Drover", "price": 24000, "blurb": "Long-travel suspension, honest load bed."},
	"van": {"name": "Weld Carrier", "price": 21000, "blurb": "Slow to turn, impossible to fill."},
	"suv": {"name": "Calder Ridgeway", "price": 34500, "blurb": "Tall, heavy and calm over broken ground."},
	"coupe": {"name": "Sabre 330", "price": 62000, "blurb": "Rear-driven, wide and very quick."},
}
const PAINTS := {
	"Oxide red": Color(.32, .035, .03), "Harbour blue": Color(.03, .09, .20), "Racing green": Color(.02, .10, .06),
	"Bone": Color(.62, .59, .52), "Graphite": Color(.07, .075, .08), "Silver": Color(.48, .50, .52),
	"Ochre": Color(.52, .29, .04), "Black": Color(.008, .008, .01),
}

static func door_half(type: String) -> float:
	return 2.3 if type in ["garage", "dealership"] else 0.95

static func is_open(type: String, hour: float) -> bool:
	var h: Array = TYPES[type].hours
	return hour >= h[0] and hour < h[1]
