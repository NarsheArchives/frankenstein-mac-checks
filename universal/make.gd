extends SceneTree

# Only a pinned, unencrypted 4.4 pack may enter the temporary workspace.
const ROUTE := "scripts/game_view.gd.remap"
const BASE := "scripts/frankenstein_base.gd.remap"
const HOOK := "scripts/menu_trial.gd"
const ORIGINAL := "[remap]\n\npath=\"res://scripts/game_view.gdc\"\n"
const REDIRECT := "[remap]\n\npath=\"res://scripts/menu_trial.gd\"\n"
const DIALOGUE := "c85503de5d2ac41dc7e88258d8c510f95dca70ff5f094fd1d59a51a7c0bf2e0f"

func profile(path: String, platform: String, digest: String) -> String:
    var found := ""
    for line in FileAccess.get_file_as_string(path).split("\n",false):
        var fields := line.split(" ")
        if fields.size()!=3:
            return ""
        if fields[0]==platform and fields[1]==digest.sha256_text():
            if found!="":
                return ""
            found = fields[2]
    return found

func checksum(data: PackedByteArray) -> PackedByteArray:
    var ctx := HashingContext.new()
    ctx.start(HashingContext.HASH_MD5)
    if not data.is_empty():
        ctx.update(data)
    return ctx.finish()

func index_pack(p: PackedByteArray) -> Dictionary:
    if p.size()<100 or p.slice(0,4).get_string_from_ascii()!="GDPC" or p.decode_u32(4)!=2:
        return {}
    if p.decode_u32(8)!=4 or p.decode_u32(12)!=4 or p.decode_u32(20)!=0:
        return {}
    var start := p.decode_u64(24)
    var count := p.decode_u32(96)
    if start<100 or start>p.size() or count<2 or count>50000:
        return {}
    var cursor := 100
    var entries := {}
    for i in count:
        if cursor+4>start:
            return {}
        var n := p.decode_u32(cursor)
        if n<1 or n>4096 or n%4!=0 or cursor+4+n+36>start:
            return {}
        var key := p.slice(cursor+4,cursor+4+n).get_string_from_utf8()
        cursor += 4+n
        var offset := p.decode_u64(cursor)
        var size := p.decode_u64(cursor+8)
        if key.is_empty() or entries.has(key) or p.decode_u32(cursor+32)!=0:
            return {}
        if offset<0 or size<0 or offset>p.size()-start or size>p.size()-start-offset:
            return {}
        var digest := p.slice(cursor+16,cursor+32)
        if checksum(p.slice(start+offset,start+offset+size))!=digest:
            return {}
        entries[key] = [cursor, start+offset, size]
        cursor += 36
    return {"rows":entries,"end":cursor,"start":start}

func read_entry(p: PackedByteArray, row: Array) -> PackedByteArray:
    return p.slice(row[1],row[1]+row[2])

func append_record(head: PackedByteArray, key: String) -> int:
    var name := key.to_utf8_buffer()
    name.resize((name.size()+3)&~3)
    var pos := head.size()
    head.resize(pos+4)
    head.encode_u32(pos,name.size())
    head.append_array(name)
    pos=head.size()
    head.resize(pos+36)
    return pos

func put(head: PackedByteArray, body: PackedByteArray, pos: int, data: PackedByteArray):
    var digest := checksum(data)
    head.encode_u64(pos,body.size())
    head.encode_u64(pos+8,data.size())
    for i in 16:
        head[pos+16+i]=digest[i]
    head.encode_u32(pos+32,0)
    body.append_array(data)
    body.resize((body.size()+15)&~15)

func validate(p: PackedByteArray, rows: Dictionary, out: PackedByteArray, hook: PackedByteArray) -> bool:
    var parsed := index_pack(out)
    if parsed.is_empty():
        return false
    var after: Dictionary = parsed.rows
    if after.size()!=rows.size()+2 or not after.has_all([BASE,HOOK,ROUTE]):
        return false
    for key in rows:
        if not after.has(key):
            return false
        var destination: String = BASE if key==ROUTE else key
        if read_entry(p,rows[key])!=read_entry(out,after[destination]):
            return false
    return read_entry(out,after[ROUTE])==REDIRECT.to_utf8_buffer() and read_entry(out,after[HOOK])==hook

func reject(code: int, reason: String):
    push_error(reason)
    quit(code)

func _initialize():
    var args := OS.get_cmdline_user_args()
    if args.size()!=5 or FileAccess.file_exists(args[2]) or args[2].get_file()!="Preview.pck":
        reject(2,"Expected an unused Preview.pck destination.")
        return
    if args[4]!=Engine.get_architecture_name() or args[4] not in ["x86_64","arm64"]:
        reject(3,"Architecture mismatch.")
        return
    var p := FileAccess.get_file_as_bytes(args[0])
    var ctx := HashingContext.new()
    ctx.start(HashingContext.HASH_SHA256)
    if p.size()<100:
        reject(3,"Pack too short.")
        return
    ctx.update(p)
    var expected := profile(args[3],args[4],ctx.finish().hex_encode())
    if expected=="":
        reject(3,"Unrecognized Mac pack.")
        return
    var hook := FileAccess.get_file_as_bytes(args[1])
    ctx.start(HashingContext.HASH_SHA256)
    if not hook.is_empty():
        ctx.update(hook)
    if ctx.finish().hex_encode()!=DIALOGUE:
        reject(3,"Dialogue script changed.")
        return
    var parsed := index_pack(p)
    if parsed.is_empty():
        reject(4,"Unsupported layout or file integrity error.")
        return
    var rows: Dictionary = parsed.rows
    if not rows.has_all([ROUTE,"scripts/game_view.gdc"]) or rows.has(BASE) or rows.has(HOOK) or rows.has("scripts/game_view.gd") or rows.has("scripts/frankenstein_base.gd") or rows.has(HOOK+".remap"):
        reject(4,"Missing or conflicting view route.")
        return
    var path := read_entry(p,rows[ROUTE])
    if path!=ORIGINAL.to_utf8_buffer():
        reject(4,"Unrecognized view remap.")
        return
    var head := p.slice(0,parsed.end)
    var body := p.slice(parsed.start)
    put(head,body,rows[ROUTE][0],REDIRECT.to_utf8_buffer())
    put(head,body,append_record(head,BASE),path)
    put(head,body,append_record(head,HOOK),hook)
    head.resize((head.size()+15)&~15)
    head.encode_u64(24,head.size())
    head.encode_u32(96,rows.size()+2)
    var output := FileAccess.open(args[2],FileAccess.WRITE)
    if output==null:
        reject(5,"Unable to create temporary pack.")
        return
    output.store_buffer(head)
    output.store_buffer(body)
    output.close()
    var raw := FileAccess.get_file_as_bytes(args[2])
    var result := FileAccess.get_sha256(args[2])
    if (expected!="inspect" and result!=expected) or raw.size()!=head.size()+body.size() or raw.slice(0,head.size())!=head or raw.slice(head.size())!=body or not validate(p,rows,raw,hook):
        reject(6,"Temporary pack verification failed.")
        return
    print("FRANKENSTEIN PACK VERIFIED ",result)
    quit(0)
