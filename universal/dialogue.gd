extends "res://scripts/frankenstein_base.gd"
const Features = DialogueGlass
var fr := {"dialogue":OS.get_environment("FRANKENSTEIN_FLAGS")!="history",
           "history":OS.get_environment("FRANKENSTEIN_FLAGS")!="dialogue"}

func _prepare_frame(f: Dictionary,v: int) -> int:
    _counter_frame(f,v,true)
    _memory_frame(v)
    return super._prepare_frame(f,v)

func _process(delta: float) -> void:
    if fr.dialogue and _fr_page():
        return
    _memory_keys()
    super._process(delta)

func _lay_and_draw(f: Dictionary,v: int,vram: bool,synced := false) -> void:
    var before := pace_lays
    if f.has("_field_panels"):
        f = CounterArt.field_picture(f)
    super._lay_and_draw(f,v,vram,synced)
    if pace_lays!=before and not still_refresh.ahead_hold:
        _present_dialogue(vs_last_frame)

var fr_page: Control
var fr_held := false
var fr_read_opacity := false

func _fr_page() -> bool:
    if not fr_read_opacity:
        dialogue_percent = Features.stored_percent()
        fr_read_opacity = true
    if fr_page!=null and fr_page.is_open:
        return true
    if game==null or launching or pad==null:
        return false
    var held: bool = Input.is_physical_key_pressed(KEY_F) and pad.bindings.key_button(KEY_F)==""
    for id in pad.bindings.playing():
        if Input.is_joy_button_pressed(id,JOY_BUTTON_LEFT_STICK) and Input.is_joy_button_pressed(id,JOY_BUTTON_RIGHT_STICK):
            held = true
    var pressed: bool = held and not fr_held
    fr_held = held
    if not pressed or not get_window().has_focus() or (screen_watch!=null and screen_watch.keys_blocked()):
        return false
    if film!=null or _page_covers_game() or _page_holds_input():
        return false
    if not ((game.program()==1 and game.film_words().get("windows",[]).is_empty() and game.control_words().get("control",false)) or (game.program()==5 and game.menu_state().get("id")==0)):
        return false
    if fr_page==null:
        var top := CanvasLayer.new()
        top.layer = 100
        add_child(top)
        fr_page = Features.new()
        top.add_child(fr_page)
        fr_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        launch_pages.append(fr_page)
        fr_page.done.connect(_fr_leave)
    fr_page.begin(true)
    return true

func _fr_leave(saved: bool):
    if saved:
        dialogue_percent = fr_page.percent
    controls_closed_held = true
class PartyPage extends Control:
    # A portrait can stay on screen across several pages. The next page
    # often starts with the middle of a sentence rather than a speaker.
    static func speaker_line(panel: Dictionary, row: int) -> bool:
        if row!=panel.box.position.y+8 or not panel.portrait.has_area() or row==panel.choice:
            return false
        var text := String(panel.lines.get(row,"")).strip_edges()
        if text.is_empty() or text.length()>26:
            return false
        if text in ["???","????"]:
            return panel.lines.size()>1
        var parts := text.split(" ",false)
        if parts.size()>3:
            return false
        for part in parts:
            if part[0].to_upper()==part[0].to_lower() or part[0]!=part[0].to_upper():
                return false
            if not part.replace("-","").replace("'","").replace("’","").trim_suffix(".").is_valid_identifier():
                return false
            if part.ends_with(".") and (part==parts[-1] or part.length()>4):
                return false
        # An unfinished sentence may start with a capitalized word. Wait for
        # the opening of the next line before placing a speaker tab.
        var first := ""
        var next_row := 2147483647
        for k in panel.lines:
            if k>row and k<next_row and panel.lines[k]!="":
                first = String(panel.lines[k]).strip_edges()
                next_row = k
        return not first.is_empty() and first[0] in ["\"","“","(","'","‘","「"]

    const Paper := Color("f6f4e9")
    const Brass := Color("ffce79")
    const Hint := Color("a2c0cf")
    const Ink := Color("101b27")
    const Jade := Color("56e5ba")
    const Azure := Color("64b7ff")
    # All panels use identical typefaces. Keep one glyph cache per face.
    static var shared_fonts := []
    var strong: SystemFont
    var title_face: SystemFont
    var sans: SystemFont
    var medium: SystemFont
    var gradients := {}
    var page_name := ""
    var underline := 1.0
    var entrance: Tween
    const Flare := Color("ff5334")
    const Haze := Color("173849")
    const Wash := Color("092139")
    const Blue := Color("81dded")
    const Muted := Color("708997")

    func _ready():
        if not shared_fonts.is_empty():
            strong = shared_fonts[0]
            title_face = shared_fonts[1]
            sans = shared_fonts[2]
            medium = shared_fonts[3]
            return
        strong = SystemFont.new()
        title_face = SystemFont.new()
        sans = SystemFont.new()
        medium = SystemFont.new()
        strong.font_names = PackedStringArray(["Helvetica Neue","Arial"])
        title_face.font_names = PackedStringArray(["Helvetica Neue","Arial"])
        strong.font_weight = 900
        title_face.font_weight = 700
        sans.font_names = PackedStringArray(["Helvetica Neue","Arial"])
        medium.font_names = PackedStringArray(["Helvetica Neue","Arial"])
        shared_fonts = [strong,title_face,sans,medium]
    func comma(n: int) -> String:
        var s := str(n)
        for i in range(s.length()-3,0,-3):
            s = s.insert(i,",")
        return s

    func label(x, y, s, px, col, font, align=0):
        var width := 0.0
        if align != 0:
            width = font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x * align
        draw_string(font,Vector2(roundf(x-width),roundf(y)),s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,col)

    func line(x1,y1,x2,y2,col,w=1.0):
        draw_line(Vector2(x1,y1),Vector2(x2,y2),col,w,true)

    func ring(p,r,c,w=1.0):
        draw_arc(p,r,0,TAU,clampi(int(r*2),36,320),c,w,true)

    func gem(x,y,r,c):
        draw_colored_polygon(PackedVector2Array([Vector2(x-r,y),Vector2(x,y-r),Vector2(x+r,y),Vector2(x,y+r)]),c)

    func wash(key,rect,colors,vertical=false):
        if not gradients.has(key):
            var ramp := GradientTexture2D.new()
            ramp.width = 2 if vertical else 512
            ramp.height = 512 if vertical else 2
            ramp.gradient = Gradient.new()
            ramp.gradient.colors = PackedColorArray(colors)
            var steps := PackedFloat32Array()
            for j in colors.size():
                steps.push_back(float(j)/(colors.size()-1))
            ramp.gradient.offsets = steps
            ramp.fill_to = Vector2.DOWN if vertical else Vector2.RIGHT
            gradients[key] = ramp
        draw_texture_rect(gradients[key],rect,false)


    func blade(x,y,w,h,offset,col):
        draw_colored_polygon(PackedVector2Array([Vector2(x+offset,y),Vector2(x+w+offset,y),Vector2(x+w,y+h),Vector2(x,y+h)]),col)

    func fitted(x,y,s,px,col,font,w,align=0):
        var measured: float = font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
        if measured>w and px>14:
            var lo := maxi(14,floori(px*w/measured)-2)
            var hi := int(px)-1
            if font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,lo).x>w:
                lo = 14
            while lo<hi:
                var mid := (lo+hi+1)>>1
                if font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,mid).x<=w:
                    lo = mid
                else:
                    hi = mid-1
            px = lo
        label(x,y,s,px,col,font,align)

    func backdrop():
        wash("sky",Rect2(0,0,1280,720),[Color("041120"),Color("0b293f"),Color("16465a")],true)
        blade(-230,0,465,720,230,Color("020e1b88"))
        blade(844,0,2,720,230,Color("89daf026"))
        blade(1240,0,80,720,230,Color("143244"))
        var p := Vector2(1196,442)
        for r in [360,375,390,498,520]:
            ring(p,r,Color("67bdd426"),1.5 if r!=375 else 4.0)
        for i in 180:
            var a := Vector2.from_angle(TAU*i/180)
            draw_line(p+a*398,p+a*(453 if i%5==0 else 414),Color("74b6cd30"),3,true)
            if i%15 == 0:
                draw_line(p+a*390,p+a*740,Color("78c7e428"),1,true)
        for i in range(20):
            var a := Vector2.from_angle(TAU*i/20)
            draw_line(p+a*356,p+a*307,Color("78c7df10"),46,true)
        for i in 22:
            for j in 18-i:
                draw_circle(Vector2(1273-j*10,7+i*10),1.65,Color("95e5ff35"))
        line(43,651,1237,651,Color("8dc9d966"))

    func footer(note,side=""):
        blade(43,674,12,12,4,Brass)
        var reserved := minf(395,title_face.get_string_size(side,HORIZONTAL_ALIGNMENT_LEFT,-1,19).x+4) if side!="" else 0.0
        fitted(71,689,note,21,Paper,medium,1165-reserved-(25 if reserved>0 else 0))
        if reserved>0:
            fitted(1236,689,side,19,Blue,title_face,reserved,1)

class PrintedPage:
    var glyphs := {}

    func alphabet(font: PackedByteArray):
        var chars := " +,-./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ[]=abcdefghijklmnopqrstuvwxyz!\"#%&'():?"
        glyphs.clear()
        dialogue_wide.clear()
        if font.size() < 14 + 22*chars.length():
            return
        for j in chars.length():
            var rows := PackedByteArray()
            for k in 11:
                rows.append(font[14+j*22+k*2])
            glyphs[rows.hex_encode()] = chars[j]
        # The US and revised fonts share a narrow alphabet but disagree on
        # where the wide symbols start. Use each pack's own bitmap records.
        var narrow := font.decode_u16(8)
        if font.decode_u16(2)!=14 or font.decode_u16(12)!=16 or narrow not in [81,84]:
            return
        if narrow==84 and font.size()>=14+84*22:
            # In the US font these slots are wide numerals instead.
            glyphs["0000006060000060602040"] = ";"
        for code: int in WIDE_TEXT:
            var start := 14+(code-16)*22
            if code<16+narrow or start+22>font.size():
                continue
            var first := PackedByteArray()
            var tail := PackedByteArray()
            for y in 11:
                var row := font.decode_u16(start+y*2)
                first.append(row&254)
                # Column 8 is the low bit, then 9..11 continue in the high byte.
                tail.append(((row&1)<<3)|(row>>13))
            var key := first.hex_encode()
            if glyphs.has(key) or key=="0000000000000000000000":
                continue
            var rendered: String = "—" if code==0x64 and narrow==84 else WIDE_TEXT[code]
            dialogue_wide[key] = [rendered,tail]

    # Keep this table out of fixed-width menu decoding. Leave ambiguous
    # picture symbols to Atlas instead of guessing a character or a button.
    const WIDE_TEXT := {
        0x61:"0",0x62:"1",0x63:"2",0x64:"3",0x65:"4",0x66:"5",0x67:"6",0x68:"7",0x69:"8",0x6a:"9",
        0x6b:"%",0x6c:"&",0x6e:"○",0x6f:"□",0x70:"△",0x72:"→",0x73:"←",0x74:"↑",0x75:"↓",
        0x77:":",0x78:"-",0x79:"/",0x7b:"“",0x7d:"+",0x7e:"−",
        0x7f:"×",0x80:"<",0x81:">",0x86:"#",0x89:"·",
        0x8a:"?",0x8b:"!",0x8c:"_",0x8d:"~",0x8e:"…",0x8f:"”"
    }
    var dialogue_wide := {}

    # Field readers must distinguish a literal question mark from a failed read.
    const UNREADABLE := "\ufffd"
    func read_line(pixels: PackedByteArray, offset: int, shift: int, width: int, field_text: bool = false) -> String:
        var missing := UNREADABLE if field_text else "?"
        if offset < 0 or width<0 or offset + 12*2048 + width/2.0 >= pixels.size() or width%(4 if field_text else 8) != 0:
            return missing
        var result := ""
        var column := 0
        while column < width:
            if width-column<8:
                return missing
            var rows := PackedByteArray()
            for y in range(1,12):
                var loc := offset + (column>>1) + 2048*y
                var mask := 0
                for x in range(1,8):
                    var pair := int(pixels[loc+(x>>1)]) >> ((x&1)*4+shift)
                    if (pair & 3) == 3:
                        mask |= 1 << (8-x)
                rows.push_back(mask)
            var bits := rows.hex_encode()
            if glyphs.has(bits):
                result += glyphs[bits]
                column += 8
                continue
            # A wide glyph consumes twelve pixels. Match the rest of its
            # ink, including the leading blank, before advancing the cursor.
            if field_text and width-column>=12 and dialogue_wide.has(bits):
                var match_data: Array = dialogue_wide[bits]
                var tail: PackedByteArray = match_data[1]
                var base := offset + (column>>1)
                for y in range(1,12):
                    var row := base + 2048*y
                    if ((int(pixels[row])>>shift)&3)==3:
                        return missing
                    var rest := 0
                    for x in range(8,12):
                        var pair := int(pixels[row+(x>>1)]) >> ((x&1)*4+shift)
                        rest = (rest<<1)|int((pair&3)==3)
                    if rest!=tail[y-1]:
                        return missing
                result += str(match_data[0])
                column += 12
                continue
            return missing
        return result.strip_edges()

class BattleCommands:
    var scanner := PrintedPage.new()
    var lines := {}
    func list_text(pixels: PackedByteArray, offset: int, shift: int, width: int, field_text: bool = false) -> String:
        var span := width >> 1
        if offset<0 or width<0 or width%(4 if field_text else 8)!=0 or offset+12*2048+span>=pixels.size():
            return PrintedPage.UNREADABLE if field_text else "?"
        # Single-line effects can have a second text quad of zero width.
        if width==0:
            return ""
        # Keep field punctuation and the fixed-width menu cache separate.
        var key := Vector3i(offset,shift,-width if field_text else width)
        var ink := PackedByteArray()
        for y in range(1,12):
            var start := offset+2048*y
            ink.append_array(pixels.slice(start,start+span))
        if lines.has(key) and lines[key][0]==ink:
            return lines[key][1]
        var text := scanner.read_line(pixels,offset,shift,width,field_text)
        if lines.size()>=128:
            lines.clear()
        lines[key] = [ink,text]
        return text

# Presentation only. Read completed frames on the same side of the worker
# boundary as the party menu. No input interception or game calls in _draw.
var counter_art: CounterArt
var counter_field := false
var fight_windows := {}
var dialogue_percent := 100

func _counter_frame(f: Dictionary, tick: int, defer_field: bool = false) -> void:
    counter_field = false
    var closing := fight_windows
    fight_windows = {}
    if game==null or _page_holds_input() or _page_covers_game() or (quest!=null and quest._tag()!="us"):
        if counter_art!=null:
            counter_art.hide()
        return
    var windows := []
    var kind := 0
    var combat: bool = game.program()==2
    if game.program()==1 and (fr.dialogue or fr.history):
        counter_field = true
        windows = game.film_words().get("windows",[])
    elif combat and fr.dialogue:
        counter_field = true
    if not f.has("uvs") or not f.has("prim_first"):
        windows = []
        kind = 0
    if kind==0 and not counter_field:
        if counter_art!=null:
            counter_art.hide()
        return
    if counter_field:
        f.erase("_field_panels")
        f.erase("_field_groups")
        # The simulation can already have closed its window when the last
        # picture containing that window reaches the renderer.
        if combat:
            # Rewards and command lists reuse the fight window IDs. Only a
            # scripted speech event may open a panel. Follow its closing
            # animation on that same ID until the backing disappears.
            var classes: PackedInt32Array = f.get("prim_class",PackedInt32Array())
            if classes.has(15):
                var speaking: bool = game.fight_talk().get("open",false)
                if speaking or not closing.is_empty():
                    for win in CounterArt.picture_windows(f,[],true):
                        if speaking or closing.has(win[7]):
                            windows.append(win)
                            fight_windows[win[7]] = true
        else:
            windows = CounterArt.picture_windows(f,windows)
    if counter_art==null and kind==0 and windows.is_empty():
        return
    if counter_art==null:
        var layer := CanvasLayer.new()
        layer.layer = 17
        add_child(layer)
        counter_art = CounterArt.new()
        counter_art.hide()
        layer.add_child(counter_art)
        counter_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
        counter_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        counter_art.reader.scanner.alphabet(game.dialog_font())
        # The printed US question mark sometimes omits the isolated dot.
        counter_art.reader.scanner.glyphs["0000708888302020000000"] = "?"
        # The asterisk is used in dialogue but omitted from the menu alphabet.
        counter_art.reader.scanner.glyphs["0020702050000000000000"] = "*"
    var art := counter_art
    # A queued picture must keep its own complete collection of boxes. This
    # includes two speakers when only one of them is about to disappear.
    if not art.panels.is_empty():
        art.panels = []
    if counter_field:
        if not art.order.is_empty():
            art.order = {}
            art.hide()
        if not windows.is_empty():
            if combat:
                art.battle_talk(game,f,windows)
            else:
                art.talk(game,f,windows)
        if fr.dialogue and not art.panels.is_empty():
            f["_field_panels"] = art.panels
        if not defer_field:
            _present_dialogue(f)
        return
func _present_dialogue(f: Dictionary) -> void:
    if not counter_field or counter_art==null:
        return
    var art := counter_art
    if not f.has("_field_panels") or _page_holds_input() or _page_covers_game():
        if not art.shown_panels.is_empty():
            art.shown_panels = []
        if art.visible:
            art.hide()
        return
    art.core = picture_rect_on_screen()
    var target := get_node_or_null("Screen") as SubViewport
    if target!=null and has_method("picture_rect_in_screen_texture"):
        art.destination(target,call("picture_rect_in_screen_texture"))
    art.background_percent = dialogue_percent
    art.shown_panels = f["_field_panels"]
    art.show()
    art.queue_redraw()

class CounterArt extends PartyPage:
    const Shade := Color("061627")
    var background_percent := 100
    const Edge := Color("37647b")
    var reader := BattleCommands.new()
    var core := Rect2()
    var panels := []
    var shown_panels := []
    var order := {}
    func destination(target: Node,rect: Rect2):
        var layer := get_parent() as CanvasLayer
        if layer==null:
            return
        if layer.get_parent()!=target:
            layer.reparent(target,false)
        var xf := Transform2D.IDENTITY
        if rect.has_area() and core.has_area():
            var k := rect.size / core.size
            xf = Transform2D(Vector2(k.x,0),Vector2(0,k.y),rect.position-core.position*k)
        if not layer.transform.is_equal_approx(xf):
            layer.transform = xf

    # Atlas tags each field window, including all eight pieces of its
    # frame, with the same number. A matching rectangle alone is ambiguous
    # during a handoff between two people.
    static func picture_windows(f: Dictionary,reported: Array,combat: bool = false) -> Array:
        if not f.has("prim_key") or not f.has("prim_class") or not f.has("uvs"):
            return reported
        var classes: PackedInt32Array = f.prim_class
        var i := classes.find(15)
        if i<0:
            return []
        var groups := {}
        var found := []
        var keys: PackedInt64Array = f.prim_key
        while i>=0:
            if i>=keys.size() or i>=f.prim_first.size() or i>=f.prim_count.size():
                return reported
            var n := int(f.prim_first[i])
            var kind := int((keys[i]>>40)&65535)
            var id := int((keys[i]>>20)&1048575)
            # Atlas reserves 256..263 for the eight fight windows. The
            # menu uses the same primitive class with different keys.
            if (not combat or (id>=256 and id<264)) and f.prim_count[i]==6 and n>=0 and n+5<f.positions.size():
                if not groups.has(id):
                    groups[id] = []
                groups[id].append(i)
                if kind==1 and int(f.words0[4*n])==(960 if combat else 640) and int(f.words0[4*n+3])==0:
                    var p := Vector2i(f.positions[n])
                    var w := int(f.positions[n+1].x)-p.x
                    var h := int(f.positions[n+2].y)-p.y
                    if w>0 and h>0:
                        var pad_y := 0 if combat else 1
                        found.append([p.x,p.y-pad_y,w,h+pad_y*2,0,0,0,id])
            i = classes.find(15,i+1) if i+1<classes.size() else -1
        for box in found:
            for win in reported:
                if win.size()>=7 and box[0]==win[0] and box[1]==win[1] and box[2]==win[2] and box[3]==win[3]:
                    box[4]=win[4]
                    box[5]=win[5]
                    box[6]=win[6]
                    break
        if not found.is_empty():
            f["_field_groups"] = groups
        return found

    # Suppress the replaced primitives in both endpoints of Atlas's motion
    # interpolation. Keep native portraits, unrecognized lines and unrelated
    # draw calls untouched. The original snapshot remains usable for replay.
    static func field_picture(f: Dictionary) -> Dictionary:
        if not f.has("_field_groups") or not f.has("_field_panels") or not f.has("mesh0"):
            return f
        # Atlas can return the very same arrays for the next 60 Hz tick.
        # A shallow copy of the dictionary would also edit that held frame.
        var xy: PackedVector2Array = f.positions.duplicate()
        var mesh: PackedFloat32Array = f.mesh0.duplicate()
        if mesh.size()<4*xy.size():
            return f
        for panel in f._field_panels:
            var combat: bool = panel.get("combat",false)
            for i in f._field_groups.get(panel.id,[]):
                var n := int(f.prim_first[i])
                var k := int((f.prim_key[i]>>40)&65535)
                var pal := int(f.words0[4*n+3])
                var y := int(xy[n].y)
                if k==1 and pal==0:
                    if not panel.native_rows.is_empty():
                        continue
                elif k==3 and pal==(497 if combat else 244):
                    pass
                elif (k==4 and pal==(496 if combat else 240)) or (k==5 and pal==(497 if combat else 246)):
                    if panel.native_rows.has(y):
                        continue
                else:
                    continue
                for j in range(n+1,n+6):
                    xy[j] = xy[n]
                    mesh[4*j+2] = mesh[4*n+2]
                    mesh[4*j+3] = mesh[4*n+3]
        var rendered := f.duplicate(false)
        rendered.positions = xy
        rendered.mesh0 = mesh
        return rendered

    # A single line may be submitted as several texture spans. Reassemble
    # only matching screen positions from this frame, never prior dialogue.
    var fallback_seen := {}
    var mixed_cache := {}

    func note_row(panel: Dictionary, y: int, reason: String, width: int, plane: int):
        var kind := "battle" if panel.get("combat",false) else "field"
        var key := str([kind,reason,y,plane])
        if fallback_seen.size()>=48 or fallback_seen.has(key):
            return
        fallback_seen[key] = true
        print("FR_ROW ",kind," ",reason," y=",y," width=",width," plane=",plane)

    func keep_strip(panel: Dictionary, y: int, reason: String, width: int, plane: int):
        panel.native_rows[y] = true
        panel.lines[y] = ""
        note_row(panel,y,reason,width,plane)

    func finish_rows(panel: Dictionary, f: Dictionary, ink: PackedByteArray, spans: Dictionary):
        for y in spans:
            var parts: Array = spans[y]
            if parts.size()>1:
                parts.sort_custom(func(a,b):return f.positions[a].x<f.positions[b].x)
            var x := int(f.positions[parts[0]].x)
            var plane0 := 0 if panel.get("combat",false) else 256
            var width := 0
            var start := 0
            var shift := 0
            var plane := 0
            var pixels := ink
            if parts.size()>1:
                pixels = PackedByteArray()
                pixels.resize(13*2048)
            for n in parts:
                plane = int(f.words0[4*n+2])
                var w := int(f.positions[n+1].x-f.positions[n].x)
                var u := Vector2i(f.uvs[n])
                var offset := (int(f.words0[n*4+1])+u.y)*2048+2*int(f.words0[n*4])+(u.x>>1)
                var bit := (plane&16)>>3
                var left := int(f.positions[n].x)-x
                if plane!=plane0 and plane!=plane0+16:
                    keep_strip(panel,y,"plane",w,plane)
                    break
                if left<0 or left>width or w<=0 or left+w>512 or offset<0 or offset+12*2048+((w+(u.x&1)+1)>>1)>ink.size():
                    keep_strip(panel,y,"geometry",w,plane)
                    break
                if parts.size()==1 and (u.x&1)==0:
                    start=offset
                    shift=bit
                else:
                    if parts.size()==1:
                        pixels=PackedByteArray()
                        pixels.resize(13*2048)
                    # Adjacent pieces can cross a letter, byte or text plane.
                    # Accept an overlap only if all visible samples agree.
                    for r in range(1,12):
                        for col in w:
                            var src := col+(u.x&1)
                            var dst := left+col
                            var v := (int(ink[offset+2048*r+(src>>1)])>>(bit+4*(src&1)))&3
                            var at := 2048*r+(dst>>1)
                            var b := 4*(dst&1)
                            if dst<width and ((pixels[at]>>b)&3)!=v:
                                keep_strip(panel,y,"overlap",w,plane)
                                break
                            pixels[at] |= v<<b
                        if panel.native_rows.has(y):
                            break
                if panel.native_rows.has(y):
                    break
                width=maxi(width,left+w)
            if panel.native_rows.has(y):
                continue
            var words := reader.list_text(pixels,start,shift,width,true)
            if words!=PrintedPage.UNREADABLE:
                panel.lines[y]=words
                if parts.size()>1:
                    note_row(panel,y,"joined",width,plane)
                continue
            if panel.choice<0 and width%4==0:
                var runs := mixed_row(pixels,start,shift,width)
                if not runs.is_empty():
                    if not panel.has("mixed"):
                        panel.mixed={}
                    panel.mixed[y]=runs
                    # No guessed text in the history or speaker label.
                    panel.lines[y]=""
                    note_row(panel,y,"symbol",width,plane)
                    continue
            keep_strip(panel,y,"glyph",width,plane)

    # Keep the exact ink of an unsupported symbol between readable words.
    # Cache by the current row bytes so a page turn cannot reuse old text.
    func mixed_row(ink: PackedByteArray, start: int, shift: int, width: int) -> Array:
        var raw := PackedByteArray()
        for r in range(1,12):
            var at := start+r*2048
            raw.append_array(ink.slice(at,at+(width>>1)))
        var key := [width,shift,raw]
        if mixed_cache.has(key):
            return mixed_cache[key]
        var runs := []
        var text := ""
        var col := 0
        while col<width:
            var size_px := 8
            var symbol := reader.scanner.read_line(ink,start+(col>>1),shift,8,true) if width-col>=8 else PrintedPage.UNREADABLE
            if symbol==PrintedPage.UNREADABLE and width-col>=12:
                symbol=reader.scanner.read_line(ink,start+(col>>1),shift,12,true)
                size_px=12
            if symbol!=PrintedPage.UNREADABLE:
                text+=" " if symbol=="" else symbol
                col+=size_px
                continue
            if text!="":
                runs.append(text)
                text=""
            # Resume only on an unambiguous suffix. Never substitute a
            # different letter just because its outline looks similar.
            var end := col+8
            while end<width:
                if reader.scanner.read_line(ink,start+(end>>1),shift,width-end,true)!=PrintedPage.UNREADABLE:
                    break
                end+=4
            end=mini(end,width)
            var img := Image.create(end-col,11,false,Image.FORMAT_RGBA8)
            img.fill(Color(1,1,1,0))
            for r in 11:
                for j in range(col,end):
                    var level := (int(raw[r*(width>>1)+(j>>1)])>>(shift+4*(j&1)))&3
                    if level==3:
                        img.set_pixel(j-col,r,Color.WHITE)
            if not img.get_used_rect().has_area():
                return []
            var texture := ImageTexture.create_from_image(img)
            if texture==null:
                return []
            runs.append(texture)
            col=end
        if text!="":
            runs.append(text)
        if mixed_cache.size()>=16:
            mixed_cache.clear()
        mixed_cache[key]=runs
        return runs

    func draw_mixed(runs: Array, x: float, base: float, available: float, px: int):
        var length := 0.0
        for part in runs:
            if part is String:
                length+=medium.get_string_size(part,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
            else:
                length+=part.get_width()*px/15.0
        if length<=0 or available<=0:
            return
        var scale_x := minf(1.0,available/length)
        draw_set_transform(Vector2(x,base),0,Vector2(scale_x,1))
        var pen := 0.0
        for part in runs:
            if part is String:
                label(pen,0,part,px,Paper,medium)
                pen+=medium.get_string_size(part,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
            else:
                var extent := Vector2(part.get_size())*(px/15.0)
                draw_texture_rect(part,Rect2(Vector2(pen,-extent.y),extent),false,Paper)
                pen+=extent.x
        draw_set_transform(Vector2.ZERO,0,Vector2.ONE)


    # Atlas places successive speakers in different rows of the same portrait
    # texture. The two palette entries for each row allow either orientation.
    static func portrait_rect(box: Rect2i, palette: int, uv: Vector2i, p: Vector2i, w: int, h: int) -> Rect2i:
        if palette < 224 or palette > 231 or absi(w)!=64 or h!=64:
            return Rect2i()
        if uv.y!=((palette-224)>>1)*64 or uv.x!=(64 if w<0 else 0):
            return Rect2i()
        var face := Rect2i(p,Vector2i(w,h)).abs()
        if not box.encloses(face) or face.position.y!=box.position.y+4:
            return Rect2i()
        return face

    # Battle portraits use a separate palette and reverse the quad for a
    # speaker on the right. Match the picture itself, including the frames
    # before the first letter and after the final button press.
    func battle_talk(g,f,windows):
        var ink := PackedByteArray()
        for win in windows:
            var box := Rect2i(win[0],win[1],win[2],win[3])
            var panel := {"id":win[7],"combat":true,"box":box,"lines":{},"native_rows":{},"portrait":Rect2i(),"next":false,"choice":-1}
            var valid := true
            var spans := {}
            for i in f._field_groups[panel.id]:
                var k := int((f.prim_key[i]>>40)&65535)
                var n := int(f.prim_first[i])
                var p := Vector2i(f.positions[n])
                var w := int(f.positions[n+1].x)-p.x
                var h := int(f.positions[n+2].y)-p.y
                var c := int(f.words0[n*4+3])
                var tex := int(f.words0[n*4])
                if k==2:
                    var face := Rect2i(p,Vector2i(w,h)).abs()
                    if absi(w)!=64 or h!=64 or not box.encloses(face) or panel.portrait.has_area():
                        valid = false
                        break
                    panel.portrait = face
                elif k==4:
                    if c!=496 or tex not in [896,960] or h!=13 or w<0 or not box.has_point(p):
                        valid = false
                        break
                    if w==0:
                        continue
                    if ink.is_empty():
                        ink = g.vram_image().get_data()
                    if not spans.has(p.y):
                        spans[p.y]=[]
                    spans[p.y].append(n)
                # The advance arrow cycles through several UVs every few
                # ticks. Its window tag and palette stay fixed throughout.
                # Matching a single sprite frame drops the whole panel.
                elif k==5 and c==497:
                    panel.next = true
                elif not ((k==1 and c==0) or (k==3 and c==497)):
                    valid = false
                    break
            if valid:
                finish_rows(panel,f,ink,spans)
                panels.append(panel)

    func talk(g,f,windows):
        var ink := PackedByteArray()
        for win in windows:
            if win.size()<7 or win[2]<=0 or win[3]<=0:
                continue
            var box := Rect2i(win[0],win[1],win[2],win[3])
            var panel := {"box":box,"lines":{},"native_rows":{},"portrait":Rect2i(),"next":false,"choice":-1}
            var backed := false
            var valid := true
            var spans := {}
            var indices: Array = []
            if f.has("_field_groups"):
                panel.id = win[7]
                for i in f._field_groups[panel.id]:
                    indices.append(f.prim_first[i])
            else:
                indices = Array(f.prim_first)
            for n in indices:
                var c := int(f.words0[n*4+3])
                if c!=0 and c!=240 and c!=246 and (c<224 or c>231):
                    continue
                var tex := int(f.words0[n*4])
                if tex<640 or n+2>=f.positions.size():
                    continue
                var p := Vector2i(f.positions[n])
                if not box.has_point(p):
                    continue
                var w := int(f.positions[n+1].x)-p.x
                var h := int(f.positions[n+2].y)-p.y
                if c==0 and tex==640 and p==box.position+Vector2i(0,1) and w==box.size.x and h==box.size.y-2:
                    backed = true
                elif c==240 and tex>=768 and h==13 and w>0:
                    if ink.is_empty():
                        ink = g.vram_image().get_data()
                    if not spans.has(p.y):
                        spans[p.y]=[]
                    spans[p.y].append(n)
                elif tex==704 and c>=224 and c<=231 and absi(w)==64 and h==64:
                    var face := portrait_rect(box,c,Vector2i(f.uvs[n]),p,w,h)
                    if not face.has_area() or (panel.portrait.has_area() and panel.portrait!=face):
                        valid = false
                        break
                    panel.portrait = face
                elif c==246 and tex==640 and Vector2i(f.uvs[n])==Vector2i(128,192):
                    if w==8 and h==12:
                        panel.choice = p.y
                    if w==12 and h==8:
                        panel.next = true
            # Leave cinematic text without a backing box in its intended style.
            if not backed or not valid or (win[5]!=0 and win[4]==0 and not panel.portrait.has_area()):
                continue
            finish_rows(panel,f,ink,spans)
            if panel.choice>=0 and not panel.lines.has(panel.choice):
                continue
            panels.append(panel)

    # Unusual glyphs remain legible even in other translations. Cut out only
    # the affected scan lines, leaving the native portrait and cursor intact.
    func panel_fill(panel: Dictionary) -> Color:
        # Atlas retains a backing under native glyph strips. Keep that entire
        # window solid rather than exposing a second frame through the new one.
        if not panel.native_rows.is_empty():
            return Shade
        return Color(Shade,clampi(background_percent,65,100)*0.01)

    func shade_panel(area: Rect2, strips: Array, fill: Color):
        var y := area.position.y
        for strip: Vector2 in strips:
            if strip.y<=y or strip.x>=area.end.y:
                continue
            if strip.x>y:
                draw_rect(Rect2(area.position.x,y,area.size.x,strip.x-y),fill)
            y = maxf(y,strip.y)
        if y<area.end.y:
            draw_rect(Rect2(area.position.x,y,area.size.x,area.end.y-y),fill)

    # Only break completed prose. Keep animated text, player choices, native
    # glyph rows and the speaker label at their original Atlas coordinates.
    func _prose_rows(panel, width: float, px: int) -> Dictionary:
        var original: Dictionary = panel.lines
        if panel.has("mixed") or not panel.next or panel.choice>=0 or not panel.native_rows.is_empty() or original.is_empty():
            return original
        var lines := original.duplicate()
        var rows := lines.keys()
        rows.sort()
        for i in rows.size():
            var row: int = rows[i]
            var words: String = lines[row]
            if words.is_empty() or speaker_line(panel,row):
                continue
            if medium.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x<=width:
                continue
            var dest := row+14
            if i+1<rows.size():
                dest = int(rows[i+1])
                if dest-row<12 or dest-row>16 or String(lines[dest]).is_empty():
                    continue
            if dest+13>panel.box.end.y-2:
                continue
            var remainder := String(lines.get(dest,""))
            var best := -1
            var remaining := ""
            var at := words.rfind(" ")
            while at>0:
                var first := words.left(at)
                var second := (words.substr(at+1)+" "+remainder).strip_edges()
                if medium.get_string_size(second,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
                    break
                if medium.get_string_size(first,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x<=width:
                    best = at
                    remaining = second
                    break
                at = words.rfind(" ",at-1)
            if best>0:
                lines[row] = words.left(best)
                lines[dest] = remaining
        return lines

    func dialogue(panel):
        var scale_px := core.size / Vector2(320,224)
        var box: Rect2i = panel.box
        var area := Rect2(core.position+Vector2(box.position)*scale_px,Vector2(box.size)*scale_px).grow(4)
        var x := area.position.x
        var y := area.position.y
        var right := area.end.x
        var bottom := area.end.y
        var unit := scale_px.y/3.214286
        var inset := clampf(area.size.x*0.035,11*unit,26*unit)
        var left := x+inset
        var limit := right-inset-(6*unit if panel.next else 0.0)
        var face_box: Rect2i = panel.portrait
        var speaker := face_box.has_area()
        var fill := panel_fill(panel)
        var strips := []
        if not panel.native_rows.is_empty():
            var rows: Array = panel.native_rows.keys()
            rows.sort()
            for row in rows:
                strips.append(Vector2(floorf(core.position.y+row*scale_px.y),ceilf(core.position.y+(row+13)*scale_px.y)))
        if speaker:
            # Leave a window onto Atlas's own portrait, including HD packs,
            # horizontal flips and all of the character's expressions.
            var photo := Rect2(core.position+Vector2(face_box.position)*scale_px,Vector2(face_box.size)*scale_px).grow(-maxf(1,2*unit))
            shade_panel(Rect2(x,y,photo.position.x-x,area.size.y),strips,fill)
            shade_panel(Rect2(photo.end.x,y,right-photo.end.x,area.size.y),strips,fill)
            draw_rect(Rect2(photo.position.x,y,photo.size.x,photo.position.y-y),fill)
            draw_rect(Rect2(photo.position.x,photo.end.y,photo.size.x,bottom-photo.end.y),fill)
            draw_rect(photo.grow(1),Edge,false,2)
            if photo.get_center().x<area.get_center().x:
                left = photo.end.x+minf(21*unit,inset)
                line(photo.end.x,photo.position.y,photo.end.x,photo.end.y,Brass,2*unit)
            else:
                limit = photo.position.x-minf(21*unit,inset)
                line(photo.position.x,photo.position.y,photo.position.x,photo.end.y,Brass,2*unit)
        else:
            shade_panel(area,strips,fill)
        draw_rect(area,Edge,false,1.5)
        line(x,y,right,y,Blue,2)
        line(x,y,x+minf(72,area.size.x*0.4),y,Brass,3)
        if area.size.x<80:
            return
        var avail := limit-left
        if avail<=0:
            return
        var prose := _prose_rows(panel,avail,roundi(29*unit))
        for row in prose:
            if panel.native_rows.has(row):
                continue
            var words: String = prose[row]
            var name_row := speaker_line(panel,row)
            var active: bool = row==panel.choice
            var baseline: float = core.position.y+(row+6.5)*scale_px.y+10*unit
            if panel.has("mixed") and panel.mixed.has(row):
                draw_mixed(panel.mixed[row],left,baseline,avail,roundi(29*unit))
                continue
            var indent := 0.0
            if active:
                blade(left-7,baseline-29*unit,avail+6,38*unit,9,Paper)
                blade(left-13,baseline-29*unit,5,38*unit,9,Flare)
                gem(left+16,baseline-9*unit,5,Ink)
                indent = 33
            elif panel.choice>=0 and row>box.position.y+8:
                indent = 33
            if name_row and not active and avail>=68*unit:
                # Keep the plate inside the name's existing row on either side.
                var px := roundi(24*unit)
                var pad_x := 12*unit
                var label_w := minf(avail-8*unit,maxf(83*unit,title_face.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+2*pad_x))
                blade(left,baseline-26*unit,label_w,32*unit,7*unit,Color("68e4de"))
                fitted(left+0.5*label_w+3.5*unit,baseline-2*unit,words,px,Ink,title_face,label_w-2*pad_x,0.5)
                continue
            fitted(left+indent,baseline,words,roundi(29*unit),Ink if active else Paper,medium,avail-indent)
        if panel.next:
            var tip := Vector2(minf(right-11*unit,limit+9*unit),bottom-16*unit)
            draw_polyline(PackedVector2Array([tip+Vector2(-7,-6),tip,tip+Vector2(7,-6)]),Brass,3,true)

    func _draw():
        for panel in shown_panels:
            dialogue(panel)

# One in-memory book per play session. Use Atlas's page hold so scrolling
# doesn't answer a question, advance a timer, or send a pad word to the game.
var dialogue_book: DialogueBook
var book_held := 0
var book_field := false
var book_last := -1
var book_repeat := ListRepeat.new()

func _memory_frame(v: int):
    if not fr.history:
        return
    book_field = false
    if game==null:
        return
    var field: bool = game.program()==1
    var title: bool = field and game.field_map()==490
    if dialogue_book!=null and (v<book_last or title):
        dialogue_book.clear_book()
    book_last = v
    book_field = field and not title and film==null
    # The reader follows the simulation. Drawing can be one picture behind.
    if not book_field or not counter_field or counter_art==null or counter_art.panels.is_empty():
        if dialogue_book!=null:
            dialogue_book.pending.clear()
        return
    if dialogue_book==null:
        var holder := CanvasLayer.new()
        holder.layer = 36
        add_child(holder)
        dialogue_book = DialogueBook.new()
        dialogue_book.hide()
        holder.add_child(dialogue_book)
        dialogue_book.mouse_filter = Control.MOUSE_FILTER_IGNORE
        dialogue_book.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        launch_pages.append(dialogue_book)
    dialogue_book.observe(counter_art.panels)

func _memory_keys():
    if not fr.history:
        return
    if dialogue_book==null or pad==null or game==null:
        return
    var book := dialogue_book
    var keys_allowed: bool = screen_watch==null or not screen_watch.keys_blocked()
    var word := int(pad.joy_word(true)) | (int(pad.key_word()) if keys_allowed else 0)
    var toggle: bool = (word&12)==12 or (keys_allowed and Input.is_physical_key_pressed(KEY_L) and pad.bindings.key_button(KEY_L)=="")
    var flags := (word&0xf020) | (1 if toggle else 0)
    var edge := flags & ~book_held
    book_held = flags
    var scroll := book_repeat.poll(word,edge,book.is_open,Time.get_ticks_msec())
    if book.is_open:
        if edge&33:
            book.close_book()
            controls_closed_held = true
        elif scroll:
            book.scroll_by(1 if scroll&4096 else (-1 if scroll&16384 else (5 if scroll&32768 else -5)))
        return
    if (edge&1) and book_field and not book.entries.is_empty() and not _page_holds_input() and not _page_covers_game():
        book.open_book(settings,voice_over)
        controls_closed_held = true

class DialogueBook extends PartyPage:
    const LIMIT := 80
    const PAGE := 5
    var is_open := false
    var entries := []
    var pending := {}
    var offset := 0
    var autos := ""
    var pace := ""
    var voices := ""

    func clear_book():
        entries.clear()
        pending.clear()
        close_book()

    func observe(panels: Array):
        var live := {}
        for panel in panels:
            var rows: Array = panel.lines.keys()
            rows.sort()
            var lines := PackedStringArray()
            var speaker := ""
            for y in rows:
                var words: String = panel.lines[y]
                if words.is_empty():
                    continue
                if speaker_line(panel,y):
                    speaker = words
                else:
                    lines.append(words)
            if lines.is_empty():
                continue
            var key: Vector2i = panel.box.position
            # The cursor appears a tick after the last choice. Compare
            # the original text before adding choice separators.
            var line := " ".join(lines)
            var record: Dictionary = pending.get(key,{})
            # A label can arrive one tick ahead of its first quoted line.
            # Relabel that unfinished entry instead of logging a stray name.
            var confirmed: bool = not record.is_empty() and not record.done and record.who=="" and speaker!="" and speaker.begins_with(record.raw)
            if confirmed:
                record.who = speaker
            var grows: bool = confirmed or (not record.is_empty() and record.who==speaker and (line==record.raw or (not record.done and line.begins_with(record.raw))))
            if not grows:
                record = {"who":speaker,"words":line}
                entries.append(record)
                if entries.size()>LIMIT:
                    entries.pop_front()
            record.raw = line
            record.words = "   /   ".join(lines) if panel.choice>=0 else line
            record.done = panel.next or panel.choice>=0
            record.choice = panel.choice>=0
            live[key] = record
        pending = live

    func open_book(prefs: Dictionary,voice):
        var rate: String = str(prefs.get("autosave","off"))
        autos = "Off" if rate=="off" else rate+" min"
        pace = str(prefs.get("modifier_scene_speed","off")).replace("x","×").capitalize()
        voices = "No pack"
        if voice!=null and not voice.lines.is_empty():
            voices = "Off" if not voice.enabled() else comma(voice.lines.size())+" lines"
        offset = 0
        is_open = true
        show()
        queue_redraw()

    func close_book():
        is_open = false
        hide()

    func scroll_by(amount: int):
        offset = clampi(offset+amount,0,maxi(entries.size()-PAGE,0))
        queue_redraw()

    func _draw():
        draw_set_transform(Vector2.ZERO,0,size/Vector2(1280,720))
        backdrop()
        blade(40,28,11,49,16,Flare)
        blade(57,28,4,49,16,Brass)
        label(84,77,"DIALOGUE",53,Paper,strong)
        for i in 3:
            var x := 715+174*i
            label(x,44,["AUTOSAVE","SCENE SPEED","VOICE PACK"][i],15,Blue,title_face)
            fitted(x,76,[autos,pace,voices][i],24,Paper,title_face,158)
        line(42,99,1238,99,EdgeBook)
        var end := entries.size()-offset
        var start := maxi(0,end-PAGE)
        for j in range(start,end):
            var row: Dictionary = entries[j]
            var y := 120+(j-start)*106
            var last := j==end-1
            if last:
                wash("spoken",Rect2(46,y,1176,101),[Color("184359"),Color("0c273f")])
                blade(46,y,5,101,0,Brass)
            var who: String = row.who
            if who=="":
                who = "Choices" if row.choice else "Dialogue"
            fitted(71,y+54,who,23,Brass if row.who!="" else Hint,title_face,197)
            line(282,y+17,282,y+83,EdgeBook)
            var lines := PackedStringArray()
            var buf := ""
            for word in row.words.split(" ",false):
                var next: String = buf+" "+word if buf!="" else word
                if buf!="" and medium.get_string_size(next,HORIZONTAL_ALIGNMENT_LEFT,-1,23).x>883:
                    lines.append(buf)
                    buf = word
                else:
                    buf = next
            lines.append(buf)
            if lines.size()>3:
                lines = PackedStringArray([row.words])
            for k in lines.size():
                fitted(309,y+57+(k-(lines.size()-1)*.5)*28,lines[k],23,Paper,medium,889)
            line(48,y+102,1222,y+102,EdgeBook)
        if entries.size()>PAGE:
            var stride := 525.0/entries.size()
            line(1237,120,1237,645,EdgeBook,3)
            line(1237,120+stride*start,1237,120+stride*end,Brass,4)
        footer("Up / Down   Scroll       Left / Right   Page       L or both bumpers   Close","%d – %d   /   %d" % [start+1,end,entries.size()])

    const EdgeBook := Color("4b808f77")

class ListRepeat:
    var held := 0
    var due := 0

    func poll(word: int,edge: int,active: bool,now: int) -> int:
        var direction := word & 0xf000
        if not active or not direction in [4096,8192,16384,32768] or word&0xff:
            held = 0
            return 0
        if direction!=held:
            held = direction
            due = now+340
            return direction & edge
        if now<due:
            return 0
        due = now+(162 if direction & 0xa000 else 96)
        return direction

# Shared by the private preview and the modular options page. Do not change
# the schema of the sixteen feature flags or write to an Atlas memory card.
class DialogueGlass extends Control:
    const LOW := 65
    const STEP := 5
    const TEAL := Color("68e4de")
    const DARK := Color("061627")
    const TEXT := Color("f6f4e9")
    const MUTED := Color("abc5d5")

    static func file_path() -> String:
        var home := OS.get_environment("FRANKENSTEIN_HOME")
        if home.is_empty():
            var app_data := OS.get_environment("ATLAS_DATA_DIR")
            if app_data.is_empty():
                return ""
            home = app_data.path_join("_local/Frankenstein")
        return home.path_join("DialogueOpacity.txt")

    static func stored_percent() -> int:
        var path := file_path()
        if path=="" or not FileAccess.file_exists(path):
            return 100
        var text := FileAccess.get_file_as_string(path).strip_edges()
        var n := text.to_int()
        return n if text.is_valid_int() and n>=LOW and n<=100 and n%STEP==0 else 100

    static func store(n: int) -> bool:
        var file := file_path()
        if file=="" or n<LOW or n>100 or n%STEP!=0:
            return false
        if DirAccess.make_dir_recursive_absolute(file.get_base_dir())!=OK:
            return false
        var stage := file+".tmp"
        var f := FileAccess.open(stage,FileAccess.WRITE)
        if f==null:
            return false
        f.store_line(str(n))
        f.flush()
        f.close()
        return FileAccess.get_file_as_string(stage).strip_edges()==str(n) and DirAccess.rename_absolute(stage,file)==OK

    static func track(r: Rect2) -> Rect2:
        return Rect2(r.position.x+260,r.get_center().y-3,r.size.x-370,6)

    static func value_at(r: Rect2,x: float) -> int:
        var bar := track(r)
        var t := clampf((x-bar.position.x)/bar.size.x,0,1)
        return LOW+roundi(t*(100-LOW)/STEP)*STEP

    static func bar_ui(node: Control,r: Rect2,font: Font,n: int,hot: bool):
        node.draw_rect(r,Color("143147") if hot else Color("0d2436"))
        var origin := r.position
        var base := r.get_center().y+7
        node.draw_string(font,Vector2(origin.x+16,base),"Dialogue opacity",HORIZONTAL_ALIGNMENT_LEFT,-1,21,TEXT)
        var bar := track(r)
        node.draw_rect(bar,Color("456172"))
        var progress := bar.size.x*float(n-LOW)/(100-LOW)
        node.draw_rect(Rect2(bar.position,Vector2(progress,6)),TEAL)
        for step in range(LOW,101,STEP):
            var tick := Vector2(bar.position.x+bar.size.x*float(step-LOW)/(100-LOW),bar.get_center().y)
            node.draw_circle(tick,4,TEAL if step<=n else MUTED)
        var knob := Vector2(bar.position.x+progress,bar.get_center().y)
        node.draw_circle(knob,11,DARK)
        node.draw_circle(knob,8,TEXT)
        node.draw_string(font,Vector2(r.end.x-90,base),str(n)+"%",HORIZONTAL_ALIGNMENT_RIGHT,70,21,TEAL)

    # The private LG build keeps its gameplay profile fixed. Show only this
    # preference, with a sample drawn directly over the paused field.
    signal done(saved: bool)
    var is_open := false
    var percent := 100
    var dragging := false
    var failed := false
    var face := SystemFont.new()
    var bold := SystemFont.new()
    const SLIDER := Rect2(210,514,860,56)
    const BACK := Rect2(690,590,146,48)
    const SAVE := Rect2(848,590,202,48)

    func begin(_game: bool):
        face.font_names = PackedStringArray(["Helvetica Neue","Arial"])
        bold.font_names = face.font_names
        bold.font_weight = 700
        percent = stored_percent()
        failed = false
        dragging = false
        is_open = true
        show()
        queue_redraw()

    func finish(save: bool):
        if save and not store(percent):
            failed = true
            queue_redraw()
            return
        is_open = false
        hide()
        done.emit(save)

    func layout() -> Transform2D:
        var z := maxf(0.01,minf(size.x/1280.0,size.y/720.0))
        return Transform2D(Vector2(z,0),Vector2(0,z),.5*(size-z*Vector2(1280,720)))

    func _input(ev: InputEvent):
        if not is_open:
            return
        get_viewport().set_input_as_handled()
        var key := -1
        if ev is InputEventKey and ev.pressed:
            key = ev.keycode
            if ev.ctrl_pressed and key==KEY_S:
                key = KEY_ENTER
        elif ev is InputEventJoypadButton and ev.pressed:
            key = {JOY_BUTTON_DPAD_LEFT:KEY_LEFT,JOY_BUTTON_DPAD_RIGHT:KEY_RIGHT,JOY_BUTTON_A:KEY_ENTER,JOY_BUTTON_B:KEY_ESCAPE,JOY_BUTTON_START:KEY_ENTER}.get(ev.button_index,-1)
        elif ev is InputEventMouse:
            var pt: Vector2 = layout().affine_inverse()*ev.position
            if ev is InputEventMouseButton and ev.button_index==MOUSE_BUTTON_LEFT:
                dragging = ev.pressed and SLIDER.has_point(pt)
                if ev.pressed and (SAVE.has_point(pt) or BACK.has_point(pt)):
                    finish(SAVE.has_point(pt))
                    return
            if dragging:
                percent = value_at(SLIDER,pt.x)
                queue_redraw()
            return
        match key:
            KEY_ESCAPE: finish(false)
            KEY_ENTER,KEY_KP_ENTER,KEY_SPACE: finish(true)
            KEY_LEFT,KEY_RIGHT:
                percent = clampi(percent+(-STEP if key==KEY_LEFT else STEP),LOW,100)
                queue_redraw()

    func _draw():
        if not is_open:
            return
        draw_set_transform_matrix(layout())
        draw_rect(Rect2(210,244,860,144),Color(DARK,percent*.01))
        draw_rect(Rect2(210,244,860,144),Color("37647b"),false,2)
        draw_rect(Rect2(210,244,860,3),TEAL)
        draw_rect(Rect2(210,244,80,4),Color("ffce79"))
        draw_colored_polygon(PackedVector2Array([Vector2(244,267),Vector2(357,267),Vector2(350,299),Vector2(237,299)]),TEAL)
        draw_string(bold,Vector2(255,291),"Preview",HORIZONTAL_ALIGNMENT_LEFT,-1,23,DARK)
        draw_string(face,Vector2(238,349),"How does the text look against this scene?",HORIZONTAL_ALIGNMENT_LEFT,-1,29,TEXT)
        draw_rect(Rect2(210,514,860,142),DARK)
        bar_ui(self,SLIDER,bold,percent,true)
        draw_string(face,Vector2(230,601),"Cannot save settings." if failed else "Left / Right    Adjust background",HORIZONTAL_ALIGNMENT_LEFT,-1,20,TEXT)
        draw_string(face,Vector2(230,631),"Enter / Cross    Save      Esc / Circle    Cancel",HORIZONTAL_ALIGNMENT_LEFT,-1,18,MUTED)
        draw_rect(BACK,Color("143147"))
        draw_rect(SAVE,TEAL)
        draw_string(bold,BACK.position+Vector2(0,31),"Cancel",HORIZONTAL_ALIGNMENT_CENTER,BACK.size.x,20,TEXT)
        draw_string(bold,SAVE.position+Vector2(0,31),"Save changes",HORIZONTAL_ALIGNMENT_CENTER,SAVE.size.x,20,DARK)
