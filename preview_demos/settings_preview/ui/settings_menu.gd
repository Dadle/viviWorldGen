extends CanvasLayer

class_name settingsMenu
##Foldable settings drawer, seed, layer, a slider per setting and world stats
#just shows values and passes picks on, the preview owns the settings


signal setting_committed(setting_name: StringName, value: float)
signal seed_committed(world_seed: int)
signal new_seed_requested
signal regenerate_requested
signal layer_selected(layer: vRenderLayer.KIND)
signal covered_width_changed(slide_seconds: float) ##folded, unfolded, locked, unlocked or resized, 0 when it doesn't slide


@onready var drawer: Control = $drawer
@onready var fold_button: Button = $drawer/fold_button
@onready var resize_handle: ColorRect = $drawer/resize_handle
@onready var lock_button: Button = $drawer/margin/layout/title_row/lock_button
@onready var seed_box: SpinBox = $drawer/margin/layout/seed_row/seed_box
@onready var new_seed_button: Button = $drawer/margin/layout/seed_row/new_seed_button
@onready var layer_picker: OptionButton = $drawer/margin/layout/layer_row/layer_picker
@onready var setting_list: VBoxContainer = $drawer/margin/layout/setting_scroll/setting_list
@onready var regenerate_button: Button = $drawer/margin/layout/regenerate_button
@onready var stats_label: Label = $drawer/margin/layout/stats_label


const SLIDE_SECONDS: float = 0.25
const FOLDED_ARROW: String = "›"
const UNFOLDED_ARROW: String = "‹"
const MAX_WIDTH_SHARE: float = 0.5 ##of the window, dragging the edge any wider stops here
const HANDLE_IDLE_ALPHA: float = 0.15
const HANDLE_LIT_ALPHA: float = 0.6


@export var locked_icon: Texture2D
@export var unlocked_icon: Texture2D

var _folded: bool = false
var _slide_tween: Tween = null
var _resizing: bool = false
var _handle_hovered: bool = false
#grows by how far the mouse moved, so the edge doesn't jump to the cursor
var _resize_start_width: float = 0.0
var _resize_start_mouse_x: float = 0.0


#region setup & init
func _ready() -> void:
	fold_button.pressed.connect(_on_fold_button_pressed)
	lock_button.toggled.connect(_on_lock_button_toggled)
	resize_handle.gui_input.connect(_on_resize_handle_gui_input)
	resize_handle.mouse_entered.connect(_on_resize_handle_hover_changed.bind(true))
	resize_handle.mouse_exited.connect(_on_resize_handle_hover_changed.bind(false))
	seed_box.value_changed.connect(_on_seed_box_value_changed)
	new_seed_button.pressed.connect(new_seed_requested.emit)
	regenerate_button.pressed.connect(regenerate_requested.emit)
	layer_picker.item_selected.connect(_on_layer_picker_item_selected)
	drawer.resized.connect(_on_drawer_resized)
	
	for slider: settingSlider in _setting_sliders():
		slider.value_committed.connect(setting_committed.emit)
	
	_show_lock_icon()
	_light_resize_handle()

##Sets every slider from the matching property on settings_source
func setup(settings_source: Object) -> void:
	for slider: settingSlider in _setting_sliders():
		slider.show_value(settings_source.get(slider.setting_name))

#endregion


#region public APIs
func show_seed(world_seed: int) -> void:
	seed_box.set_value_no_signal(world_seed)

func show_layer(layer_kind: vRenderLayer.KIND) -> void:
	layer_picker.select(layer_picker.get_item_index(layer_kind))

func show_stats(stats_text: String) -> void:
	stats_label.text = stats_text

func show_generating() -> void:
	stats_label.text = "generating..."

##Width taken from the map once done sliding, 0 when folded or floating
func covered_width() -> float:
	if _folded or not visible or not lock_button.button_pressed:
		return 0.0
	
	return drawer.size.x

#endregion


#region signal handling
func _on_fold_button_pressed() -> void:
	_folded = not _folded
	fold_button.text = FOLDED_ARROW if _folded else UNFOLDED_ARROW
	
	if _slide_tween != null:
		_slide_tween.kill()
	
	#slide the whole layer, moving the drawer would bake its width into the anchors
	_slide_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide_tween.tween_property(self, "offset:x", _slide_target_x(), SLIDE_SECONDS)
	covered_width_changed.emit(SLIDE_SECONDS)

func _on_lock_button_toggled(_locked: bool) -> void:
	_show_lock_icon()
	covered_width_changed.emit(SLIDE_SECONDS)

#the handle keeps the mouse till release, even off the edge
func _on_resize_handle_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button_event: InputEventMouseButton = event
		
		if button_event.button_index != MOUSE_BUTTON_LEFT:
			return
		
		_resizing = button_event.pressed
		_resize_start_width = drawer.size.x
		_resize_start_mouse_x = button_event.global_position.x
		_light_resize_handle()
	
	elif event is InputEventMouseMotion and _resizing:
		var motion_event: InputEventMouseMotion = event
		_resize_drawer(_resize_start_width + motion_event.global_position.x - _resize_start_mouse_x)

func _on_resize_handle_hover_changed(hovered: bool) -> void:
	_handle_hovered = hovered
	_light_resize_handle()

#width is a share of the window, so a folded drawer has to follow resizes
func _on_drawer_resized() -> void:
	if _slide_tween == null or not _slide_tween.is_running():
		offset.x = _slide_target_x()
	
	covered_width_changed.emit(0.0)

func _on_seed_box_value_changed(value: float) -> void:
	seed_committed.emit(int(value))

func _on_layer_picker_item_selected(index: int) -> void:
	layer_selected.emit(layer_picker.get_item_id(index))

#endregion


#region helpers
func _slide_target_x() -> float:
	return -drawer.size.x if _folded else 0.0

#stored as a window share so it keeps its proportion on resize
func _resize_drawer(width: float) -> void:
	var window_width: float = maxf(drawer.get_parent_area_size().x, 1.0)
	var clamped_width: float = clampf(width, drawer.custom_minimum_size.x, window_width * MAX_WIDTH_SHARE)
	drawer.anchor_right = clamped_width / window_width

func _show_lock_icon() -> void:
	lock_button.icon = locked_icon if lock_button.button_pressed else unlocked_icon

func _light_resize_handle() -> void:
	resize_handle.modulate.a = HANDLE_LIT_ALPHA if _handle_hovered or _resizing else HANDLE_IDLE_ALPHA

func _setting_sliders() -> Array[settingSlider]:
	var sliders: Array[settingSlider] = []
	
	for child: Node in setting_list.get_children():
		if child is settingSlider:
			sliders.append(child)
	
	return sliders

#endregion
