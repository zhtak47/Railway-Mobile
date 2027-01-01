extends RefCounted

# The same original WebP is shipped to the editor and both display drivers.
# The worker only decodes pixels. Texture uploads and disposal stay on the main thread.
var _thread := Thread.new()
var _next := Vector2i(-1, -1)
var _ready := {}


static func _decode(key: Vector2i) -> Image:
	var path := "res://assets/salt/ground_%d_%d.webp" % [key.x,key.y]
	var data := FileAccess.get_file_as_bytes(path)
	var image := Image.new()
	if data.is_empty() or image.load_webp_from_buffer(data) != OK:
		push_error("无法读取盐港地表 " + path)
		return null
	return image


static func texture(key: Vector2i) -> Texture2D:
	var image := _decode(key)
	return ImageTexture.create_from_image(image) if image != null else null


func take(key: Vector2i) -> Texture2D:
	if key == _next and _thread.is_started():
		_finish()
	if not _ready.has(key):
		return texture(key)
	var tile: Texture2D = _ready[key]
	_ready.erase(key)
	return tile


func anticipate(keys: Array[Vector2i]) -> void:
	if _thread.is_started():
		if _thread.is_alive():
			return
		_finish()
	for key in _ready.keys():
		if key not in keys:
			_ready.erase(key)
	for key in keys:
		if not _ready.has(key):
			_next = key
			_thread.start(_decode.bind(key))
			return


func _finish() -> void:
	var image: Image = _thread.wait_to_finish()
	if image != null:
		_ready[_next] = ImageTexture.create_from_image(image)


func close() -> void:
	if _thread.is_started():
		_thread.wait_to_finish()
	_ready.clear()

