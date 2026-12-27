extends Control

# Empty interface for the published dialogue layer. No simulation or files.
var game
var pad
var film
var quest
var voice_over
var screen_watch
var launching := false
var controls_closed_held := false
var launch_pages := []
var settings := {}
var pace_lays := 0
var still_refresh := {"ahead_hold":false}
var vs_last_frame := {}

func _page_covers_game() -> bool:
    return false

func _page_holds_input() -> bool:
    return false

func picture_rect_on_screen() -> Rect2:
    return Rect2(125,0,1030,720)

func _process(_delta: float) -> void:
    pass

func _prepare_frame(_frame: Dictionary, _tick: int) -> int:
    return 0

func _lay_and_draw(frame: Dictionary, _tick: int, _vram: bool, _synced := false) -> void:
    pace_lays += 1
    vs_last_frame = frame
