extends RefCounted
## Shared surface library for the yard.
##
## Five materials (wood, metal, concrete, rubber, paint) and eight procedurally
## generated textures, built once per process and reused by every wall, platform
## and prop. Nothing here runs per prop or per frame.
##
## Two tricks keep the budget and the look in check:
##  * Tints live in per-box vertex colours (see box_mesh), so one material serves
##    a 0.55 m crate and a 27 m wall while each keeps its own albedo.
##  * Triplanar mapping is object-space, so texel density is identical on a long
##    board and a small crate: the grain never stretches with the box size.

const MATERIAL_COUNT := 5
const TEXTURE_COUNT := 8
const TEX_SIZE := 128

## One library per process: a second room (or a respawned scene) reuses the same
## texture and material resources instead of regenerating them.
static var _shared = null

var materials: Dictionary = {}
var textures: Array[ImageTexture] = []
## Measured cost of the whole build; printed once by the stage and by tests.
var generation_ms := 0.0
## Stays 1: proves textures are made at scene start, never per prop.
var build_count := 0
var texture_count := 0

static func shared():
	if _shared == null:
		_shared = (load("res://materials.gd") as GDScript).new()
		_shared.build()
	return _shared

func build() -> void:
	if build_count > 0:
		return
	build_count = 1
	var started := Time.get_ticks_usec()

	var wood_albedo := _register(_wood_albedo())
	var wood_rough := _register(_shade(_streak(_noise(31, 0.09, 3), 64, 64, 18), 0.60, 1.0))

	var metal_albedo := _register(_shade(_streak(_noise(41, 0.05, 3), 128, 128, 5), 0.80, 1.0))
	var metal_rough := _register(_shade(_streak(_noise(42, 0.16, 3), 128, 128, 26), 0.62, 1.0))

	# Concrete gets the one bump map in the yard: the height pass is derived from
	# the same noise as the albedo, and walls are where a bump is cheapest and
	# reads best.
	var concrete_height := _concrete_height()
	var concrete_albedo := _register(_concrete_ramp(concrete_height))
	var concrete_normal := _register(_normal_map(concrete_height, 2.8))

	# Rubber and paint reuse one map for albedo and roughness: scuffs read as
	# both colour and gloss, and the two families cost one texture each.
	var rubber := _register(_shade(_noise(61, 0.14, 3).get_image(64, 64, false, false, true), 0.70, 1.0))
	var paint := _register(_shade(_paint_map(), 0.76, 1.0))

	materials["wood"] = _make(wood_albedo, wood_rough, 0.75, 0.72, 0.0)
	materials["metal"] = _make(metal_albedo, metal_rough, 1.10, 0.36, 0.65)
	# Roughness reuses the albedo map: no extra texture for the concrete gloss.
	materials["concrete"] = _make(concrete_albedo, concrete_albedo, 0.34, 0.88, 0.0, concrete_normal)
	materials["rubber"] = _make(rubber, rubber, 1.70, 0.94, 0.0)
	materials["paint"] = _make(paint, paint, 0.95, 0.52, 0.30)

	texture_count = textures.size()
	generation_ms = (Time.get_ticks_usec() - started) / 1000.0

func material_for(family: String) -> StandardMaterial3D:
	return materials.get(family, materials["concrete"])

## A box with the tint baked into vertex colours. Geometry comes straight from
## BoxMesh (same 24 verts, 36 indices, normals and winding), so a tinted box
## costs exactly what an untinted one did and still shares one material.
func box_mesh(size: Vector3, tint: Color) -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = size
	var arrays: Array = box.get_mesh_arrays()
	var colors := PackedColorArray()
	colors.resize(arrays[Mesh.ARRAY_VERTEX].size())
	colors.fill(tint)
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# ------------------------------------------------------------------ helpers --

func _make(albedo: ImageTexture, rough: ImageTexture, uv_scale: float,
		roughness: float, metallic: float, normal: ImageTexture = null) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = albedo
	material.albedo_color = Color.WHITE
	# Each box carries its yard tint here; the shared texture only adds grain.
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = roughness
	material.roughness_texture = rough
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE
	material.metallic = metallic
	material.uv1_triplanar = true
	material.uv1_world_triplanar = false
	material.uv1_scale = Vector3.ONE * uv_scale
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if normal:
		material.normal_enabled = true
		material.normal_texture = normal
		material.normal_scale = 0.8
	return material

func _noise(seed_value: int, frequency: float, octaves: int) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.fractal_gain = 0.55
	return noise

## One bulk noise pass, then a cheap resize stretch: a short image blown up to a
## tall one gives vertical streaks (or the reverse) without a per-pixel loop.
func _streak(noise: FastNoiseLite, width: int, height: int, rows: int) -> Image:
	var image: Image = noise.get_image(width, maxi(rows, 2), false, false, true)
	image.resize(width, height, Image.INTERPOLATE_BILINEAR)
	if image.get_format() != Image.FORMAT_L8:
		image.convert(Image.FORMAT_L8)
	return image

## Compress a grayscale noise map into [low, high] so it acts as a subtle
## albedo/roughness multiplier rather than a black-and-white mask.
func _shade(image: Image, low: float, high: float) -> Image:
	if image.get_format() != Image.FORMAT_L8:
		image.convert(Image.FORMAT_L8)
	var width := image.get_width()
	var height := image.get_height()
	var data := image.get_data()
	var span := high - low
	for i in data.size():
		data[i] = clampi(int(roundf(low * 255.0 + float(data[i]) * span)), 0, 255)
	image.set_data(width, height, false, Image.FORMAT_L8, data)
	return image

## Wood: coarse grain stretched along one axis, a finer ring layer on top, then
## a warm ramp. The ramp stays bright because the crate tint is multiplied in.
func _wood_albedo() -> Image:
	var width := 96
	var coarse := _streak(_noise(11, 0.055, 4), width, width, 9)
	var fine := _streak(_noise(12, 0.24, 3), width, width, 5)
	var a := coarse.get_data()
	var b := fine.get_data()
	for i in a.size():
		a[i] = (int(a[i]) * 3 + int(b[i])) / 4
	coarse.set_data(width, width, false, Image.FORMAT_L8, a)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.56, 0.48, 0.40))
	ramp.set_color(1, Color(1.0, 0.98, 0.94))
	ramp.add_point(0.55, Color(0.80, 0.71, 0.60))
	return _ramp(coarse, ramp)

## Concrete: broad staining plus fine aggregate speckle, kept near-white so the
## 435766/15837d tints still decide the colour.
func _concrete_height() -> Image:
	var width := TEX_SIZE
	var broad := _shade(_noise(21, 0.030, 5).get_image(width, width, false, false, true), 0.55, 1.0)
	var grit := _shade(_noise(22, 0.30, 2).get_image(width, width, false, false, true), 0.80, 1.0)
	var a := broad.get_data()
	var b := grit.get_data()
	for i in a.size():
		a[i] = (int(a[i]) * 2 + int(b[i])) / 3
	broad.set_data(width, width, false, Image.FORMAT_L8, a)
	return broad

func _concrete_ramp(height: Image) -> Image:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.57, 0.60))
	ramp.set_color(1, Color(1.0, 1.0, 1.0))
	ramp.add_point(0.5, Color(0.84, 0.85, 0.86))
	return _ramp(height, ramp)

## Painted metal: vertical drips and blotches of flaked paint.
func _paint_map() -> Image:
	var width := TEX_SIZE
	var base := _noise(71, 0.045, 3).get_image(width, width, false, false, true)
	var drips := _streak(_noise(72, 0.35, 2), width, width, 3)
	var a := base.get_data()
	var b := drips.get_data()
	for i in a.size():
		var value := (int(a[i]) * 3 + int(b[i])) / 4
		a[i] = 255 - int((255 - value) * 0.7)
	base.set_data(width, width, false, Image.FORMAT_L8, a)
	return base

## Map a grayscale image through a gradient with a 256-entry lookup table.
func _ramp(image: Image, gradient: Gradient) -> Image:
	var lut := PackedColorArray()
	lut.resize(256)
	for i in 256:
		lut[i] = gradient.sample(i / 255.0)
	var data := image.get_data()
	var out := PackedByteArray()
	out.resize(data.size() * 4)
	for i in data.size():
		var color := lut[data[i]]
		var at := i * 4
		out[at] = int(color.r * 255.0)
		out[at + 1] = int(color.g * 255.0)
		out[at + 2] = int(color.b * 255.0)
		out[at + 3] = 255
	return Image.create_from_data(image.get_width(), image.get_height(), false,
		Image.FORMAT_RGBA8, out)

func _normal_map(height: Image, strength: float) -> Image:
	var image := height.duplicate()
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	image.bump_map_to_normal_map(strength)
	return image

func _register(image: Image) -> ImageTexture:
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	textures.append(texture)
	texture_count = textures.size()
	return texture
