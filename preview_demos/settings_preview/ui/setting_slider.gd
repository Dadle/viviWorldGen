extends VBoxContainer

class_name settingSlider
##One generator setting on a slider, with its name and current value above it
#only sent on release, since every change regenerates the whole world


signal value_committed(setting_name: StringName, value: float)


@onready var name_label: Label = $header/name_label
@onready var value_label: Label = $header/value_label
@onready var slider: HSlider = $slider


@export var setting_name: StringName ##the preview property this slider drives
@export var display_name: String = "" ##shown instead of setting_name when it isn't empty
@export var min_value: float = 0.0
@export var max_value: float = 1.0
@export var step: float = 0.01
@export var value_format: String = "%.2f"

var _dragging: bool = false
var _commit_pending: bool = false


#region setup & init
func _ready() -> void:
	name_label.text = display_name if not display_name.is_empty() else String(setting_name)
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.value_changed.connect(_on_slider_value_changed)
	slider.drag_started.connect(_on_slider_drag_started)
	slider.drag_ended.connect(_on_slider_drag_ended)
	_refresh_value_label()

#endregion


#region public APIs
##Moves the slider to value without sending it back out
func show_value(value: float) -> void:
	slider.set_value_no_signal(value)
	_refresh_value_label()

#endregion


#region signal handling
#a track click can land before or after drag start, so we wait a frame
func _on_slider_value_changed(_value: float) -> void:
	_refresh_value_label()
	_commit_pending = true
	_commit_if_released.call_deferred()

func _on_slider_drag_started() -> void:
	_dragging = true

func _on_slider_drag_ended(_value_changed: bool) -> void:
	_dragging = false
	_commit_if_released()

func _commit_if_released() -> void:
	if _dragging or not _commit_pending:
		return
	
	_commit_pending = false
	value_committed.emit(setting_name, slider.value)

#endregion


#region helpers
func _refresh_value_label() -> void:
	value_label.text = value_format % slider.value

#endregion
