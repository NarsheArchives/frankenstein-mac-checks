extends Node

var count := 0
var failures := 0

func expect(ok, label):
    count += 1
    if not ok:
        print("FAILED ", label)
        failures += 1

func _ready():
    call_deferred("run")

func run():
    var script = load("res://scripts/game_view.gd")
    var view = script.new()
    add_child(view)
    var flags = OS.get_environment("FRANKENSTEIN_FLAGS")
    expect(flags in ["history","dialogue","dialogue,history"], "known mode")
    expect(view.fr.dialogue==("dialogue" in flags), "boxes switch")
    expect(view.fr.history==("history" in flags), "history switch")
    view._prepare_frame({},1)
    view._lay_and_draw({},1,false)
    expect(view.pace_lays==1, "base view receives frames")
    var art = script.CounterArt.new()
    var book = script.DialogueBook.new()
    var glass = script.DialogueGlass.new()
    for node in [art, book, glass]:
        node.hide()
        add_child(node)
    var panel = {"box":Rect2i(12,90,292,72),"portrait":Rect2i(17,94,64,64),
        "choice":-1,"next":false,"native_rows":{},"lines":{98:"Sa"}}
    book.observe([panel])
    panel.lines[98]="Sam"
    book.observe([panel])
    panel.lines[112]="\"Welcome!\""
    panel.next=true
    book.observe([panel])
    expect(book.entries.size()==1 and book.entries[0].who=="Sam","one entry with a delayed label")
    for x in [17,235]:
        panel.portrait = Rect2i(x,94,64,64)
        expect(art.speaker_line(panel,98) and not art.speaker_line(panel,112),"portrait side")
    panel.lines={98:"Another day begins",112:"on the hill."}
    book.observe([panel])
    expect(not art.speaker_line(panel,98) and book.entries[-1].who=="","continuation")
    expect(book.entries[-1].words=="Another day begins on the hill.","history text")
    panel.lines={98:"Sam",112:"\"Hello!\""}
    panel.choice=98
    expect(not art.speaker_line(panel,98),"choice")
    panel.choice=-1
    panel.portrait=Rect2i()
    expect(not art.speaker_line(panel,98),"no portrait")
    for i in 90:
        panel.lines={98:"Sample "+str(i)}
        book.observe([panel])
    expect(book.entries.size()==80 and book.entries[-1].words=="Sample 89","history cap")
    for opacity in range(65,101,5):
        art.background_percent=opacity
        expect(is_equal_approx(art.panel_fill(panel).a,opacity/100.0),"opacity "+str(opacity))
    panel.native_rows={98:true}
    art.background_percent=65
    expect(art.panel_fill(panel).a==1.0,"native strip stays solid")
    expect(art.title_face.get_string_size("Sam",HORIZONTAL_ALIGNMENT_LEFT,-1,24).x>0,"system font metrics")
    var path = glass.file_path()
    if OS.get_environment("FRANKENSTEIN_HOME")=="" or not path.replace("\\","/").contains("/ci-home/"):
        print("Unsafe test directory")
        get_tree().quit(2)
        return
    expect(not glass.store(64) and not glass.store(83) and not glass.store(101),"bad values")
    expect(glass.stored_percent()==100,"initial solid setting")
    glass.begin(true)
    for key in [KEY_LEFT,KEY_LEFT,KEY_LEFT,KEY_ENTER]:
        var ev=InputEventKey.new()
        ev.keycode=key
        ev.pressed=true
        glass._input(ev)
    expect(not glass.is_open and glass.stored_percent()==85,"keyboard saves 85")
    glass.begin(true)
    for button in [JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_B]:
        var ev=InputEventJoypadButton.new()
        ev.button_index=button
        ev.pressed=true
        glass._input(ev)
    expect(not glass.is_open and glass.percent==80 and glass.stored_percent()==85,"controller cancel")
    var file=FileAccess.open(path,FileAccess.WRITE)
    file.store_string("broken")
    file.close()
    expect(glass.stored_percent()==100 and glass.store(100),"damaged settings and recovery")
    print("PREVIEW TESTS ",count," failures ",failures," mode ",flags," OS ",OS.get_name()," arch ",Engine.get_architecture_name())
    get_tree().quit(0 if failures==0 else 1)
