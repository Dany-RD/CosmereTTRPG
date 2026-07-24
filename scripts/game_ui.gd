extends CanvasLayer

@onready var host_button: Button = $Root/Lobby/VBox/HostButton
@onready var join_button: Button = $Root/Lobby/VBox/JoinRow/JoinButton
@onready var ip_edit: LineEdit = $Root/Lobby/VBox/JoinRow/IpEdit
@onready var status_label: Label = $Root/Lobby/VBox/StatusLabel
@onready var players_label: Label = $Root/Lobby/VBox/PlayersLabel
@onready var choose_image_button: Button = $Root/ChooseImageButton
@onready var dismiss_image_button: Button = $Root/DismissImageButton
@onready var hand: Control = $Root/Hand
@onready var presenter: Panel = $Root/Presenter
@onready var presenter_image: ColorRect = $Root/Presenter/Image

const PRESENTER_MARGIN := 24.0
const PRESENTER_MAX_W := 460.0  # max width of the revealed image
const PRESENTER_RADIUS := 22.0
const CURL_IN_TIME := 0.5       # page-turn reveal duration
const CURL_OUT_TIME := 0.5      # page-turn roll-back duration
var _presenter_mat: ShaderMaterial
const IMAGE_EXTS := ["png", "jpg", "jpeg", "webp"]
const CARD_SIZE := Vector2(120, 165)
const CARD_RADIUS := 16.0       # rounded corner radius
const HAND_MARGIN := 40.0       # side padding for the fan
const HAND_BOTTOM := 20.0       # gap from the bottom edge
const OVERLAP_STEP := 0.62      # step between cards as a fraction of card width
const FAN_PER_CARD_DEG := 5.0   # tilt added per card
const FAN_MAX_DEG := 26.0       # cap on total fan spread
const ARC_DROP := 26.0          # how much the edge cards sink
const HOVER_SCALE := 1.4        # how much the hovered card grows
const HOVER_RAISE := 46.0       # how far the hovered card lifts
const HOVER_HIT_EXTEND := 110.0 # how much taller the hit area gets upward on hover

var _round_shader: Shader
var _empty_style: StyleBoxEmpty
var _closing := false           # hand's exit animation
var _image_shown := false

func _ready() -> void:
	_round_shader = load("res://shaders/rounded_card.gdshader")
	_empty_style = StyleBoxEmpty.new()

	presenter.add_theme_stylebox_override("panel", _empty_style)
	_presenter_mat = ShaderMaterial.new()
	_presenter_mat.shader = load("res://shaders/page_curl.gdshader")
	_presenter_mat.set_shader_parameter("radius", PRESENTER_RADIUS)
	_presenter_mat.set_shader_parameter("progress", 0.0)
	presenter_image.material = _presenter_mat

	choose_image_button.hide()
	dismiss_image_button.hide()
	hand.hide()
	presenter.hide()
	get_viewport().size_changed.connect(_on_viewport_resized)

	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	choose_image_button.pressed.connect(_on_choose_pressed)
	dismiss_image_button.pressed.connect(func() -> void: Net.dismiss_image())

	Net.server_started.connect(_on_server_started)
	Net.join_succeeded.connect(_on_join_succeeded)
	Net.join_failed.connect(_on_join_failed)
	Net.peers_changed.connect(_on_peers_changed)
	Net.image_received.connect(_on_image_received)
	Net.image_dismissed.connect(_on_image_dismissed)

# --- lobby -----------------------------------------------------------------

func _on_host_pressed() -> void:
	var err := Net.host()
	if err != OK:
		status_label.text = "Host failed (err %d)" % err

func _on_server_started() -> void:
	status_label.text = "Hosting on port %d" % Net.PORT
	host_button.disabled = true
	join_button.disabled = true
	ip_edit.editable = false
	choose_image_button.show() # host-only
	dismiss_image_button.show()

func _on_join_pressed() -> void:
	var err := Net.join(ip_edit.text)
	if err != OK:
		status_label.text = "Join error (err %d)" % err
		return
	status_label.text = "Connecting to %s..." % ip_edit.text
	host_button.disabled = true
	join_button.disabled = true

func _on_join_succeeded() -> void:
	status_label.text = "Connected"
	ip_edit.editable = false

func _on_join_failed() -> void:
	status_label.text = "Connection failed"
	host_button.disabled = false
	join_button.disabled = false

func _on_peers_changed(total: int) -> void:
	players_label.text = "Players: %d / 6" % total

# --- image presenting ------------------------------------------------------

func _on_choose_pressed() -> void:
	if _closing:
		return
	if hand.visible:
		_hide_hand_animated()
		return
	_populate_hand()
	hand.show()

func _populate_hand() -> void:
	for child in hand.get_children():
		hand.remove_child(child)
		child.queue_free()

	var dir := DirAccess.open(Net.IMAGES_DIR)
	if dir == null:
		status_label.text = "No folder: %s" % Net.IMAGES_DIR
		return

	var found := 0
	for file_name in dir.get_files():
		if file_name.get_extension().to_lower() in IMAGE_EXTS:
			hand.add_child(_make_card(file_name))
			found += 1
	if found == 0:
		status_label.text = "No images in %s" % Net.IMAGES_DIR
	_layout_hand()
	_animate_hand_in()

func _make_card(file_name: String) -> Control:
	var card := Control.new()
	card.custom_minimum_size = CARD_SIZE
	card.size = CARD_SIZE
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.clip_contents = false

	var hit := Button.new()
	hit.name = "Hit"
	hit.flat = true
	hit.focus_mode = Control.FOCUS_NONE
	hit.size = CARD_SIZE
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		hit.add_theme_stylebox_override(state, _empty_style)
	hit.pressed.connect(_on_card_pressed.bind(file_name))
	hit.mouse_entered.connect(_on_card_hover.bind(card, true))
	hit.mouse_exited.connect(_on_card_hover.bind(card, false))
	card.add_child(hit)

	var visual := Control.new()
	visual.name = "Visual"
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.size = CARD_SIZE
	# Grow/rotate from bottom-center so the hover pop rises like a held card.
	visual.pivot_offset = Vector2(CARD_SIZE.x * 0.5, CARD_SIZE.y)
	card.add_child(visual)

	var tex := load("%s/%s" % [Net.IMAGES_DIR, file_name]) as Texture2D

	var image := ColorRect.new()
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = _round_shader
	mat.set_shader_parameter("img", tex)
	mat.set_shader_parameter("img_size", tex.get_size() if tex else Vector2.ONE)
	mat.set_shader_parameter("rect_size", CARD_SIZE)
	mat.set_shader_parameter("radius", CARD_RADIUS)
	image.material = mat

	var name_label := Label.new()
	name_label.text = file_name.get_basename()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	name_label.add_theme_constant_override("outline_size", 8)
	name_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.5))
	name_label.add_theme_constant_override("shadow_offset_x", 1)
	name_label.add_theme_constant_override("shadow_offset_y", 1)

	visual.add_child(image)
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visual.add_child(name_label)
	name_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	return card

func _layout_hand() -> void:
	var cards := hand.get_children()
	var n := cards.size()
	if n == 0:
		return
	var vp := _viewport_size()
	var avail := vp.x - HAND_MARGIN * 2.0

	# Step between card left-edges. Always overlapping; tighter when many cards.
	var step := CARD_SIZE.x * OVERLAP_STEP
	if n > 1:
		step = minf(step, (avail - CARD_SIZE.x) / float(n - 1))
	var total := CARD_SIZE.x + step * float(n - 1)
	var start_x := (vp.x - total) * 0.5
	var base_y := vp.y - CARD_SIZE.y - HAND_BOTTOM
	var spread_deg := minf(FAN_PER_CARD_DEG * float(n - 1), FAN_MAX_DEG)

	for i in n:
		var card: Control = cards[i]
		# t in [-1, 1] across the fan (0 at the center card).
		var t := 0.0 if n == 1 else float(i) / float(n - 1) * 2.0 - 1.0
		var pos := Vector2(start_x + step * float(i), base_y + ARC_DROP * t * t)
		var rot := deg_to_rad(t * spread_deg * 0.5)
		card.position = pos
		card.z_index = i # later cards draw on top; each leading edge stays clickable
		card.set_meta("base_pos", pos)
		var hit := card.get_node("Hit") as Control
		hit.position = Vector2.ZERO
		hit.size = CARD_SIZE
		var visual := card.get_node("Visual") as Control
		visual.position = Vector2.ZERO
		visual.rotation = rot
		visual.scale = Vector2.ONE
		visual.set_meta("base_rot", rot)

func _on_card_hover(card: Control, entered: bool) -> void:
	var hit := card.get_node("Hit") as Control
	var visual := card.get_node("Visual") as Control
	var base_rot: float = visual.get_meta("base_rot", 0.0)
	card.z_index = 1000 if entered else card.get_index()

	if entered:
		hit.position = Vector2(0.0, -HOVER_HIT_EXTEND)
		hit.size = Vector2(CARD_SIZE.x, CARD_SIZE.y + HOVER_HIT_EXTEND)
	else:
		hit.position = Vector2.ZERO
		hit.size = CARD_SIZE

	var tween := visual.create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	if entered:
		# Pop bigger, straighten upright, and lift.
		tween.tween_property(visual, "scale", Vector2(HOVER_SCALE, HOVER_SCALE), 0.12)
		tween.tween_property(visual, "rotation", 0.0, 0.12)
		tween.tween_property(visual, "position", Vector2(0.0, -HOVER_RAISE), 0.12)
	else:
		tween.tween_property(visual, "scale", Vector2.ONE, 0.12)
		tween.tween_property(visual, "rotation", base_rot, 0.12)
		tween.tween_property(visual, "position", Vector2.ZERO, 0.12)

## Slides every card up from below the screen into its fan position.
func _animate_hand_in() -> void:
	var vp := _viewport_size()
	var cards := hand.get_children()
	for i in cards.size():
		var card: Control = cards[i]
		var target_y := card.position.y
		card.position.y = vp.y + CARD_SIZE.y # start just below the screen
		var tween := card.create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tween.tween_interval(float(i) * 0.03) # slight left-to-right stagger
		tween.tween_property(card, "position:y", target_y, 0.35)

## Slides every card back down below the screen.
func _hide_hand_animated() -> void:
	if _closing:
		return
	_closing = true
	var vp := _viewport_size()
	var cards := hand.get_children()
	var last: Tween = null
	for i in cards.size():
		var card: Control = cards[i]
		var tween := card.create_tween().set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
		tween.tween_interval(float(i) * 0.02)
		tween.tween_property(card, "position:y", vp.y + CARD_SIZE.y, 0.3)
		last = tween
	if last != null:
		await last.finished
	hand.hide()
	_closing = false

func _on_viewport_resized() -> void:
	if hand.visible:
		_layout_hand()

func _on_card_pressed(file_name: String) -> void:
	Net.present_image(file_name)
	status_label.text = "Presented: %s" % file_name.get_basename()
	_hide_hand_animated()

func _on_image_received(texture: Texture2D) -> void:

	if _image_shown:
		await _curl_out().finished


	var img_size := texture.get_size()
	var vp := _viewport_size()
	var max_w := minf(PRESENTER_MAX_W, vp.x * 0.4)
	var max_h := vp.y * 0.8
	var fit := minf(max_w / img_size.x, max_h / img_size.y)
	var disp := img_size * fit
	presenter.size = disp

	_presenter_mat.set_shader_parameter("img", texture)
	_presenter_mat.set_shader_parameter("img_size", img_size)
	_presenter_mat.set_shader_parameter("rect_size", disp)
	_curl_in()

func _on_image_dismissed() -> void:
	_curl_out()

func _viewport_size() -> Vector2:
	return get_viewport().get_visible_rect().size

func _curl_in() -> void:
	var vp := _viewport_size()
	presenter.position = Vector2(
		vp.x - presenter.size.x - PRESENTER_MARGIN,
		(vp.y - presenter.size.y) * 0.5
	)
	presenter.show()
	_set_curl_progress(0.0)
	var tween := create_tween()
	tween.tween_method(_set_curl_progress, 0.0, 1.0, CURL_IN_TIME)
	_image_shown = true

func _set_curl_progress(p: float) -> void:
	_presenter_mat.set_shader_parameter("progress", p)

func _curl_out() -> Tween:
	_image_shown = false
	var tween := create_tween().set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tween.tween_method(_set_curl_progress, 1.0, 0.0, CURL_OUT_TIME)
	tween.tween_callback(presenter.hide)
	return tween
