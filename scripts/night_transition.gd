extends CanvasLayer

signal transition_continued()

@onready var _title_label: Label = $Backdrop/Card/Margin/VBox/TitleLabel
@onready var _summary_label: Label = $Backdrop/Card/Margin/VBox/SummaryLabel
@onready var _continue_btn: Button = $Backdrop/Card/Margin/VBox/ContinueBtn

var _open: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	visible = false
	_continue_btn.pressed.connect(_on_continue_pressed)


func is_open() -> bool:
	return _open


func show_transition() -> void:
	_open = true
	visible = true
	var has_sold_tag: bool = WorldMemory.has_world_event("sword_sold_to_barton")
	var quality: int = maxi(0, GameState.sword_quality)
	_title_label.text = "黄昏降临 · 暖炉武器铺已打烊"
	_summary_label.text = (
		"Day 1 经营已结束（当前已推进至 Day %d）\n"
		+ "交付「无名铁剑」品质：%d / 3 · 当前店铺金币：%d\n"
		+ "世界事件已登记：%s\n\n"
		+ "街角暮色渐沉，巴顿带着刚买下的剑走上灰雾镇街道……\n"
		+ "（Milestone 3 将在此接入诺亚借剑、森林探索与首次战死）"
	) % [
		GameState.day_index,
		quality,
		GameState.shop_gold,
		"sword_sold_to_barton" if has_sold_tag else "未记录",
	]


func _unhandled_input(event: InputEvent) -> void:
	if not _open or get_tree().paused:
		return
	if event.is_action_pressed("confirm") or event.is_action_pressed("interact"):
		_on_continue_pressed()
		get_viewport().set_input_as_handled()


func _on_continue_pressed() -> void:
	if not _open:
		return
	_open = false
	visible = false
	transition_continued.emit()
