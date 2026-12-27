extends SceneTree

# Input is read-only. Write one previously absent file in a disposable folder.
const SOURCE := "1bf90f33d2046d379f72361901d772d07fea35118023aea0466d50436ffddc8a"
const RESULT := "d1cf9330284a6ef12ec9cb9c571e383954ce93c29509cc4389a52a98ad7c488a"
const EXTRA := {
    "ee973c13ef40115860542f0d595fa1dd7b8b6f8c4751d7545e01ad3ede0f61d1": "0e849831277d8f0e974c452315769c94030f2a507b1fae628e1b666fce13e3dc",
    "970bc04b09c8d859585a35c3cfd095701e1dd8b0d13bed965c598716c1f363cb": "21672e90344587a989b77b472737bdc2e97ba591eb3ae20641ef2e19013e50e2"
}
const ROUTE := "scripts/game_view.gd.remap"
const BASE := "scripts/frankenstein_base.gd.remap"
const HOOK := "scripts/menu_trial.gd"

func append_record(file: PackedByteArray, name: String) -> int:
    var n := name.to_utf8_buffer()
    n.resize((n.size()+3)&~3)
    var i := file.size()
    file.resize(i+4)
    file.encode_u32(i,n.size())
    file.append_array(n)
    i = file.size()
    file.resize(i+36)
    return i

func put(head: PackedByteArray, body: PackedByteArray, pos: int, data: PackedByteArray):
    var ctx := HashingContext.new()
    ctx.start(HashingContext.HASH_MD5)
    ctx.update(data)
    var digest := ctx.finish()
    head.encode_u64(pos,body.size())
    head.encode_u64(pos+8,data.size())
    for i in 16:
        head[pos+16+i]=digest[i]
    head.encode_u32(pos+32,0)
    body.append_array(data)
    body.resize((body.size()+15)&~15)

func _initialize():
    var argv := OS.get_cmdline_user_args()
    if argv.size()!=3 or FileAccess.file_exists(argv[2]) or argv[2].get_file()!="Preview.pck":
        push_error("Expected the stock pack, dialogue script and an unused Preview.pck path.")
        quit(2)
        return
    var digest := FileAccess.get_sha256(argv[0])
    var expected: String = RESULT if digest==SOURCE else EXTRA.get(digest,"")
    if expected.is_empty():
        push_error("Unrecognized Mac pack. Use --identify to report just the version and checksum. No changes made.")
        quit(3)
        return
    var p := FileAccess.get_file_as_bytes(argv[0])
    if p.size()<100 or p.decode_u32(20)!=0:
        push_error("Unsupported pack header.")
        quit(3)
        return
    var start := p.decode_u64(24)
    var count := p.decode_u32(96)
    var cursor := 100
    var route := -1
    for i in count:
        var n := p.decode_u32(cursor)
        var key := p.slice(cursor+4,cursor+4+n).get_string_from_utf8()
        cursor += 4+n
        if key==ROUTE:
            route = cursor
        cursor += 36
    if route<0:
        push_error("Atlas view not found.")
        quit(4)
        return
    var head := p.slice(0,cursor)
    var body := p.slice(start)
    var old := start+p.decode_u64(route)
    var path := p.slice(old,old+p.decode_u64(route+8))
    put(head,body,route,('[remap]\n\npath="res://'+HOOK+'"\n').to_utf8_buffer())
    var base_record := append_record(head,BASE)
    put(head,body,base_record,path)
    var hook_record := append_record(head,HOOK)
    put(head,body,hook_record,FileAccess.get_file_as_bytes(argv[1]))
    head.resize((head.size()+15)&~15)
    head.encode_u64(24,head.size())
    head.encode_u32(96,count+2)
    var output := FileAccess.open(argv[2],FileAccess.WRITE)
    if output==null:
        push_error("Could not create the temporary pack.")
        quit(5)
        return
    output.store_buffer(head)
    output.store_buffer(body)
    output.close()
    if FileAccess.get_sha256(argv[2])!=expected:
        push_error("Pack verification failed. Check the extracted preview files.")
        quit(6)
        return
    print("FRANKENSTEIN PACK VERIFIED ",expected)
    quit(0)
