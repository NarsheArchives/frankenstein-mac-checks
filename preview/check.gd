extends SceneTree

func _initialize():
    var roots = load("res://scripts/atlas_roots.gd")
    var target := OS.get_environment("ATLAS_DATA_DIR").replace("\\","/")
    if roots==null or target.is_empty() or roots.data_dir().replace("\\","/")!=target:
        push_error("Isolated data directory not active.")
        quit(7)
        return
    var script = load("res://scripts/game_view.gd")
    if script==null or not script.can_instantiate() or not script.get_script_constant_map().has("DialogueBook"):
        push_error("Dialogue hook did not load.")
        quit(8)
        return
    var art = script.CounterArt.new()
    var book = script.DialogueBook.new()
    var panel = {"box":Rect2i(12,90,292,72),"portrait":Rect2i(17,94,64,64),
        "choice":-1,"next":true,"native_rows":{},"lines":{98:"Fei",112:"\"Hello.\""}}
    art.background_percent = 85
    book.observe([panel])
    var ok: bool = book.entries.size()==1 and book.entries[0].who=="Fei" and is_equal_approx(art.panel_fill(panel).a,0.85)
    panel.lines[98]="Like it or not, I fight"
    ok = ok and not art.speaker_line(panel,98)
    art.free()
    book.free()
    if not ok:
        push_error("Dialogue test failed.")
        quit(9)
        return
    print("FRANKENSTEIN DIALOGUE CHECK PASSED")
    quit(0)
