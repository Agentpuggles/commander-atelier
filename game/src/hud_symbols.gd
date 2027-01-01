extends RefCounted
## Small round mana signs and plain icons, drawn here in code. Nothing is taken from Magic's own artwork.

const MANA := {
	"W": ["#f7f0d2", "#8a6d1f"], "U": ["#a9d6f2", "#123f63"], "B": ["#b9aebd", "#1f1724"],
	"R": ["#f3a98e", "#6d1a0a"], "G": ["#a3d6ac", "#0f4425"], "C": ["#d3cdc6", "#37322e"],
}
const PLAIN := ["#d3cdc6", "#26221f"]
const DIGITS := {
	"0": "M10 0C18 0 20 8 20 15C20 22 18 30 10 30C2 30 0 22 0 15C0 8 2 0 10 0Z", "1": "M4 6L12 0V30",
	"2": "M1 8C1 -2 19 -3 19 8C19 15 5 21 1 30H20", "3": "M2 4C7 -2 18 -1 18 7C18 13 12 14 8 14C13 14 19 16 19 22C19 31 5 32 1 25",
	"4": "M15 30V0L0 21H21", "5": "M18 0H4L2 13C8 9 19 10 19 20C19 31 5 32 1 26",
	"6": "M16 1C6 3 0 12 1 21C2 33 19 33 19 21C19 10 5 10 1 20", "7": "M1 0H19L8 30",
	"8": "M10 14C1 13 1 0 10 0C19 0 19 13 10 14C-1 15 -1 30 10 30C21 30 21 15 10 14Z",
	"9": "M4 29C14 27 20 18 19 9C18 -3 1 -3 1 9C1 20 15 20 19 10",
	"X": "M1 0L19 30M19 0L1 30", "Y": "M1 0L10 14L19 0M10 14V30", "Z": "M1 0H19L1 30H19",
}
## Lines on a 24 by 24 field. A path that starts with ! is filled.
const ICONS := {
	hand = ["M6 21L4 8L8 7L10 20M10 20L10 5H14V20M14 20L16 7L20 8L18 21"],
	library = ["M5 6L14 3L19 5V15L10 19L5 16Z", "M5 9L10 12L19 8M5 12L10 15L19 11", "M5 6L10 8L19 5"],
	graveyard = ["M6 21V10C6 2 18 2 18 10V21Z", "M12 8V15M9 11H15", "M3 21H21"],
	exile = ["M12 3A9 9 0 1 0 12 21A9 9 0 1 0 12 3Z", "M6 18L18 6"],
	crown = ["M4 18L3 7L8 11L12 4L16 11L21 7L20 18Z", "M4 21H20"],
	sword = ["M20 3L9 14M20 3L19 7L11 16", "M6 11L13 18M9 15L4 20"],
	shield = ["M12 3L20 6V11C20 16 16 20 12 21C8 20 4 16 4 11V6Z"],
	burst = ["M12 2L14 9L21 6L17 12L22 16L15 16L13 22L10 16L3 18L7 12L3 7L10 9Z"],
	star = ["M12 3L14.6 9.4L21 10L16 14.4L17.6 21L12 17.4L6.4 21L8 14.4L3 10L9.4 9.4Z"],
	moon = ["M15 3A9.5 9.5 0 1 0 21 15A7.5 7.5 0 0 1 15 3Z"],
	sun = ["M12 7A5 5 0 1 0 12 17A5 5 0 1 0 12 7Z", "M12 1V4M12 20V23M1 12H4M20 12H23M4 4L6 6M18 18L20 20M4 20L6 18M18 6L20 4"],
	turn = ["M19 12A7 7 0 1 1 16 6", "!M13 2L19 6L13 10Z"],
	card = ["M6 3H18V21H6Z", "M12 8V16M8 12H16"],
	drop = ["M12 3C16 9 19 12 19 15.5A7 7 0 0 1 5 15.5C5 12 8 9 12 3Z"],
	bolt = ["M14 2L5 14H11L9 22L19 9H12.5Z"],
	person = ["M12 4A4 4 0 1 0 12 12A4 4 0 1 0 12 4Z", "M4 21C4 13 20 13 20 21"],
	plug = ["M8 3V8M16 3V8M6 8H18V12C18 18 6 18 6 12Z", "M12 17V22"],
	eye = ["M2 12C6 5 18 5 22 12C18 19 6 19 2 12Z", "M12 9A3 3 0 1 0 12 15A3 3 0 1 0 12 9Z"],
	book = ["M12 6C9 4 6 4 3 5V19C6 18 9 18 12 20C15 18 18 18 21 19V5C18 4 15 4 12 6Z", "M12 6V20"],
	land = ["M2 20L9 7L13 14L16 10L22 20Z"],
	pause = ["!M6 4H10V20H6Z", "!M14 4H18V20H14Z"],
	play = ["!M7 4L20 12L7 20Z"],
	speed = ["M4 17A9 9 0 1 1 20 17", "M12 14L16 8"],
	list = ["M9 6H20M9 12H20M9 18H20", "M4 6H5M4 12H5M4 18H5"],
	chat = ["M4 4H20V16H12L7 21V16H4Z"],
	help = ["M12 2A10 10 0 1 0 12 22A10 10 0 1 0 12 2Z", "M9 9C9 5 15 5 15 9C15 12 12 12 12 14.5M12 17.5V18"],
	menu = ["M4 6H20M4 12H20M4 18H20"],
}

static var _made := {}


## A mana sign or tap sign by its code as Forge writes it, without the brackets: W, 2, X, T, W/U, 2/W, G/P. Null when unknown.
static func sign(code: String) -> Texture2D:
	code = code.to_upper()
	var key := "{" + code
	if not _made.has(key):
		var svg := _sign(code)
		_made[key] = null if svg == "" else _draw('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">%s</svg>' % svg, 1.5)
	return _made[key]


## White, so that it can be tinted.
static func icon(name: String) -> Texture2D:
	if not _made.has(name):
		var svg := ""
		for path: String in ICONS.get(name, []):
			svg += '<path d="%s" fill="#ffffff"/>' % path.substr(1) if path.begins_with("!") else '<path d="%s" fill="none" stroke="#ffffff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>' % path
		_made[name] = _draw('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">%s</svg>' % svg, 4.0)
	return _made[name]


static func _draw(svg: String, scale: float) -> Texture2D:
	var image := Image.new()
	if image.load_svg_from_string(svg, scale) != OK:
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _sign(code: String) -> String:
	var disc := '<circle cx="32" cy="33.5" r="30" fill="#000000" fill-opacity="0.45"/><circle cx="32" cy="32" r="29" fill="%s"/>'
	if MANA.has(code):
		return disc % MANA[code][0] + _mark(code, MANA[code][1], MANA[code][0])
	if code in ["T", "Q", "E", "S", "CHAOS", "PW"] or DIGITS.has(code) or code.is_valid_int() and code.length() < 4:
		return disc % PLAIN[0] + _mark(code, PLAIN[1], PLAIN[0])
	if code.contains("/"):
		var parts := code.split("/")
		if parts[-1] == "P" and MANA.has(parts[0]):
			var c: Array = MANA[parts[0]]
			return disc % c[0] + '<path d="M32 17A12 15 0 1 0 32 47A12 15 0 1 0 32 17ZM32 9V55" fill="none" stroke="%s" stroke-width="5" stroke-linecap="round"/>' % c[1]
		var a: Array = MANA.get(parts[0], PLAIN)
		var b: Array = MANA.get(parts[1], PLAIN)
		var half := '<g transform="translate(%d %d) scale(0.47)">%s</g>'
		return disc % a[0] + '<path d="M52.5 11.5A29 29 0 0 1 11.5 52.5Z" fill="%s"/>' % b[0] \
			+ half % [6, 7, _mark(parts[0], a[1], a[0])] + half % [28, 27, _mark(parts[1], b[1], b[0])]
	return ""


static func _mark(code: String, ink: String, paper: String) -> String:
	match code:
		"W":
			var rays := ""
			for i in 8:
				var d := Vector2.from_angle(i * PI / 4)
				rays += "M%.1f %.1fL%.1f %.1f" % [32 + d.x * 15, 32 + d.y * 15, 32 + d.x * 22, 32 + d.y * 22]
			return '<circle cx="32" cy="32" r="10.5" fill="%s"/><path d="%s" stroke="%s" stroke-width="5" stroke-linecap="round" fill="none"/>' % [ink, rays, ink]
		"U": return '<path d="M32 10C41 23 47 30 47 38A15 15 0 0 1 17 38C17 30 23 23 32 10Z" fill="%s"/><path d="M25 38A8 8 0 0 0 32 46" stroke="%s" stroke-width="3.5" stroke-linecap="round" fill="none"/>' % [ink, paper]
		"B": return '<ellipse cx="32" cy="28" rx="17" ry="15.5" fill="%s"/><rect x="23" y="37" width="18" height="14" rx="3" fill="%s"/><circle cx="25" cy="30" r="4.6" fill="%s"/><circle cx="39" cy="30" r="4.6" fill="%s"/><path d="M29 44V51M35 44V51" stroke="%s" stroke-width="2.5" fill="none"/>' % [ink, ink, paper, paper, paper]
		"R": return '<path d="M35 8C36 19 48 25 47 39A15 15 0 0 1 17 40C17 31 23 28 24 20C28 23 30 27 30 31C35 26 37 17 35 8Z" fill="%s"/>' % ink
		"G": return '<circle cx="32" cy="21" r="11" fill="%s"/><circle cx="21" cy="32" r="10" fill="%s"/><circle cx="43" cy="32" r="10" fill="%s"/><circle cx="32" cy="32" r="9" fill="%s"/><rect x="28.5" y="36" width="7" height="17" rx="2" fill="%s"/>' % [ink, ink, ink, ink, ink]
		"C": return '<path d="M32 12L50 32L32 52L14 32Z" fill="%s"/><path d="M32 23L40 32L32 41L24 32Z" fill="%s"/>' % [ink, paper]
		"T": return '<path d="M46 41A16 16 0 1 1 40 18.5" fill="none" stroke="%s" stroke-width="6.5" stroke-linecap="round"/><path d="M36 8L51 20L34 29Z" fill="%s"/>' % [ink, ink]
		"Q": return '<path d="M18 41A16 16 0 1 0 24 18.5" fill="none" stroke="%s" stroke-width="6.5" stroke-linecap="round"/><path d="M28 8L13 20L30 29Z" fill="%s"/>' % [ink, ink]
		"E": return '<path d="M37 8L17 35H30L26 56L47 27H34Z" fill="%s"/>' % ink
		"S": return '<path d="M32 12V52M14.7 22L49.3 42M14.7 42L49.3 22M26 15L32 21L38 15M26 49L32 43L38 49" stroke="%s" stroke-width="4.5" stroke-linecap="round" fill="none"/>' % ink
		"CHAOS": return '<path d="M46 32A14 14 0 1 1 32 18A9 9 0 1 1 24 32" stroke="%s" stroke-width="5" stroke-linecap="round" fill="none"/>' % ink
		"PW": return '<path d="M32 10L38 40L32 54L26 40ZM16 18L24 40M48 18L40 40" stroke="%s" stroke-width="4" fill="%s"/>' % [ink, ink]
	var out := ""
	var n := code.length()
	var k: float = [1.0, 0.82, 0.6][mini(n, 3) - 1]
	var wide := 26.0 * k
	for i in n:
		if DIGITS.has(code[i]):
			out += '<g transform="translate(%.1f %.1f) scale(%.2f)"><path d="%s" fill="none" stroke="%s" stroke-width="5.5" stroke-linecap="round" stroke-linejoin="round"/></g>' % [32 - wide * n / 2.0 + wide * i + 3 * k, 32 - 15 * k, k, DIGITS[code[i]], ink]
	return out
