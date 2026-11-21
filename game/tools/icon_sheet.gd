extends SceneTree
## Contact sheet for the pictogram set: every icon rasterised at 128x128 on a
## dark tile with its id under it, composed into one PNG by hand so it needs no
## GPU, window or font: headless Godot is enough.
##
##   godot --headless --path . --script res://tools/icon_sheet.gd
##
## Output: /opt/data/cache/scratch/icon-sheet/icons.png

const Icons := preload("res://icons.gd")
const OUT_PATH := "/opt/data/cache/scratch/icon-sheet/icons.png"
const COLS := 5
const TILE := Vector2i(216, 176)
const ICON := 128
const BG := Color("0a1015")
const TILE_BG := Color("141d24")
const TILE_EDGE := Color("2b3b46")
const LABEL := Color("dfe9f0")

## 5x7 bitmap font, lowercase letters, digits and '-', so ids are legible
## without depending on a system font.
const GLYPHS := {
	"a": "00000 00000 01110 00001 01111 10001 01111",
	"b": "10000 10000 10110 11001 10001 10001 11110",
	"c": "00000 00000 01110 10000 10000 10001 01110",
	"d": "00001 00001 01101 10011 10001 10001 01111",
	"e": "00000 00000 01110 10001 11111 10000 01110",
	"f": "00110 01001 01000 11100 01000 01000 01000",
	"g": "00000 01111 10001 10001 01111 00001 01110",
	"h": "10000 10000 10110 11001 10001 10001 10001",
	"i": "00100 00000 01100 00100 00100 00100 01110",
	"j": "00010 00000 00110 00010 00010 10010 01100",
	"k": "10000 10000 10010 10100 11000 10100 10010",
	"l": "01100 00100 00100 00100 00100 00100 01110",
	"m": "00000 00000 11010 10101 10101 10001 10001",
	"n": "00000 00000 10110 11001 10001 10001 10001",
	"o": "00000 00000 01110 10001 10001 10001 01110",
	"p": "00000 11110 10001 10001 11110 10000 10000",
	"q": "00000 01101 10011 10001 01111 00001 00001",
	"r": "00000 00000 10110 11001 10000 10000 10000",
	"s": "00000 00000 01111 10000 01110 00001 11110",
	"t": "01000 01000 11100 01000 01000 01001 00110",
	"u": "00000 00000 10001 10001 10001 10011 01101",
	"v": "00000 00000 10001 10001 10001 01010 00100",
	"w": "00000 00000 10001 10001 10101 10101 01010",
	"x": "00000 00000 10001 01010 00100 01010 10001",
	"y": "00000 10001 10001 10001 01111 00001 01110",
	"z": "00000 00000 11111 00010 00100 01000 11111",
	"0": "01110 10001 10011 10101 11001 10001 01110",
	"1": "00100 01100 00100 00100 00100 00100 01110",
	"2": "01110 10001 00001 00010 00100 01000 11111",
	"3": "11110 00001 00001 01110 00001 00001 11110",
	"4": "00010 00110 01010 10010 11111 00010 00010",
	"5": "11111 10000 11110 00001 00001 10001 01110",
	"6": "00110 01000 10000 11110 10001 10001 01110",
	"7": "11111 00001 00010 00100 01000 01000 01000",
	"8": "01110 10001 10001 01110 10001 10001 01110",
	"9": "01110 10001 10001 01111 00001 00010 01100",
	"-": "00000 00000 00000 11111 00000 00000 00000",
}

const IDS := [
	"hand-grab", "hand-release", "throw", "jump", "physgun",
	"pistol", "weld", "rope", "delete-last", "reset-all",
	"close", "spawn-panel", "select-first", "select-second", "cancel-selection",
	"aim-target", "fire", "tool-to-gun", "gun-to-hand", "crate-small",
	"crate-big", "plank", "barrel", "tire", "ladder",
	"board", "support", "map-yard", "map-garage",
]

func _initialize() -> void:
	var rows := int(ceil(float(IDS.size()) / COLS))
	var sheet := Image.create(COLS * TILE.x, rows * TILE.y, false, Image.FORMAT_RGBA8)
	sheet.fill(BG)
	var missing: Array = []
	for i in IDS.size():
		var id: String = IDS[i]
		var origin := Vector2i((i % COLS) * TILE.x, (i / COLS) * TILE.y)
		_tile(sheet, origin)
		var texture := Icons.get_icon(id)
		if texture == null:
			missing.append(id)
			_text(sheet, "missing", origin + Vector2i(24, 60), 2, Color("ff6b6b"))
		else:
			var art := texture.get_image()
			if art == null or art.is_empty():
				missing.append(id)
				continue
			art = art.duplicate()
			art.convert(Image.FORMAT_RGBA8)
			art.resize(ICON, ICON, Image.INTERPOLATE_LANCZOS)
			sheet.blend_rect(art, Rect2i(0, 0, ICON, ICON),
					origin + Vector2i((TILE.x - ICON) / 2, 12))
		var width := _text_width(id, 2)
		_text(sheet, id, origin + Vector2i((TILE.x - width) / 2, 150), 2, LABEL)
	DirAccess.make_dir_recursive_absolute(OUT_PATH.get_base_dir())
	var err := sheet.save_png(OUT_PATH)
	if missing.is_empty() and err == OK:
		print("PASS icon-sheet %d icons -> %s (%dx%d)" % [IDS.size(), OUT_PATH, sheet.get_width(), sheet.get_height()])
		quit(0)
	else:
		printerr("icon-sheet missing=%s err=%d" % [str(missing), err])
		quit(1)

func _tile(sheet: Image, origin: Vector2i) -> void:
	sheet.fill_rect(Rect2i(origin, TILE), TILE_BG)
	var edge := Color(TILE_EDGE, 1.0)
	sheet.fill_rect(Rect2i(origin, Vector2i(TILE.x, 2)), edge)
	sheet.fill_rect(Rect2i(origin + Vector2i(0, TILE.y - 2), Vector2i(TILE.x, 2)), edge)
	sheet.fill_rect(Rect2i(origin, Vector2i(2, TILE.y)), edge)
	sheet.fill_rect(Rect2i(origin + Vector2i(TILE.x - 2, 0), Vector2i(2, TILE.y)), edge)

func _text_width(text: String, scale: int) -> int:
	return text.length() * 6 * scale

func _text(sheet: Image, text: String, origin: Vector2i, scale: int, color: Color) -> void:
	var pen := origin
	for ch in text:
		var rows: PackedStringArray = GLYPHS.get(ch, GLYPHS["-"]).split(" ")
		for y in rows.size():
			var row := rows[y]
			for x in row.length():
				if row[x] == "1":
					sheet.fill_rect(Rect2i(pen + Vector2i(x * scale, y * scale), Vector2i(scale, scale)), color)
		pen.x += 6 * scale
