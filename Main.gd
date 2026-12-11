extends Control

const SAVE = "user://disciple.cfg"
const XP = [0,30,85,160,265,405,580,790,1040,1320]
const COST = [0,7,11,16,22,29,37,46,57]
const CN = "〇一二三四五六七八九"
const SKILLS = ["炼丹","制器","画符"]
const SLOTS = ["飞剑","法衣","玉佩","剑穗"]
const GEAR = [["青竹剑","寒铁剑","断云剑"],["青布袍","云纹法衣","玄鳞剑袍"],["山纹玉","聚气玉","天青灵佩"],["松绳穗","流云穗","金羽剑穗"]]
const BEASTS = [
	["竹影径","青鬃狼","wolf",1,36,8,26,8],
	["断云崖","岩甲山豕","boar",3,89,15,60,17],
	["观剑峰","枯骨灵鹿","elk",6,180,25,118,30]]
var s = {"xp":0,"qi":0,"dao":0,"hp":80,"skills":[],"gear":[0,0,0,0],"bag":[],"herb":0,"ore":0,"ink":0,"pills":0,"talismans":0}
var page = "山门"
var notice = "在山门传剑台参悟青崖剑诀。"
var foe = -1
var enemy_hp = 0
var cooldown = 0
var column: VBoxContainer
var scroll: ScrollContainer
var pending = ""
var online_request: HTTPRequest
var online_timer: Timer
var online_data = {}
var online_error = ""
var online_busy = false
var device_token = ""
const WORLD_URL = "https://play.wushanlingqi.com/jiuxiao"

func _ready():
	var cfg = ConfigFile.new()
	if cfg.load(SAVE) == OK:
		s.merge(cfg.get_value("disciple","state",{}),true)
	var theme_data = Theme.new()
	theme_data.default_font = load("res://assets/chinese.otf")
	theme_data.default_font_size = 16
	theme = theme_data
	device_token = s.get("online_token", "")
	if device_token.is_empty():
		device_token = Crypto.new().generate_random_bytes(32).hex_encode()
		s["online_token"] = device_token
		persist()
	online_request = HTTPRequest.new()
	online_request.timeout = 7
	add_child(online_request)
	online_request.request_completed.connect(online_done)
	online_timer = Timer.new()
	add_child(online_timer)
	online_timer.wait_time = 5
	online_timer.timeout.connect(poll_world)
	online_timer.start()
	render()

func level():
	var lv = 1
	for n in XP.slice(1):
		if s.xp >= n: lv += 1
	return lv

func max_hp():
	return 80 + (level()-1)*14 + s.qi*5 + s.gear[2]*14

func persist():
	var cfg = ConfigFile.new()
	cfg.set_value("disciple","state",s)
	if cfg.save(SAVE) != OK: notice += "　存档失败。"

func refresh(msg):
	notice = msg
	persist()
	render()

func label(txt, size_px=16, tint="#cfdbce"):
	var item = Label.new()
	item.text = str(txt)
	item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	item.add_theme_font_size_override("font_size",size_px)
	item.modulate = Color(tint)
	column.add_child(item)

func button(parent, txt, action, locked=false):
	var b = Button.new()
	b.text = str(txt)
	b.disabled = locked
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 44
	for mode in ["normal","hover","pressed","disabled"]:
		var box = StyleBoxFlat.new()
		box.bg_color = Color("#283d32") if mode == "normal" else Color("#354c3b")
		if mode == "disabled": box.bg_color = Color("#202921")
		box.set_corner_radius_all(6)
		b.add_theme_stylebox_override(mode,box)
	b.pressed.connect(action)
	parent.add_child(b)

func banner(asset):
	var pic = TextureRect.new()
	pic.texture = load("res://assets/"+asset+".webp")
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.custom_minimum_size.y = 160
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(pic)

func render():
	for child in get_children():
		if child == online_request or child == online_timer: continue
		remove_child(child)
		child.queue_free()
	var margin = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left","right","top","bottom"]:
		margin.add_theme_constant_override("margin_"+edge,16)
	scroll = ScrollContainer.new()
	margin.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",9)
	scroll.add_child(column)
	label("山海玄天　·　御剑宗篇",25,"#efd39c")
	label("青崖初剑",18)
	var realm = "尚未入门" if not s.qi else "炼气"+CN[s.qi]+"层"
	label("Lv.%d　%s　气血 %d/%d" % [level(),realm,s.hp,max_hp()])
	if foe < 0:
		var tabs = HBoxContainer.new()
		column.add_child(tabs)
		for tab in ["山门","工坊","装备","同服"]:
			button(tabs,tab,open_page.bind(tab),page==tab)
	label(notice,15,"#e3c48e")
	if foe >= 0: battle_view()
	elif page == "同服": online_view()
	elif page == "工坊": workshop()
	elif page == "装备": inventory()
	else: mountain()

func open_page(tab):
	page = tab
	if tab == "同服": poll_world()
	pending = ""
	render()

func mountain():
	banner("mountain")
	if not s.qi:
		button(column,"参悟《青崖剑诀》",initiate)
		return
	label("修行",22)
	label("经验 %d / %d　·　道行 %d" % [s.xp,XP[mini(level(),9)],s.dao])
	if s.qi < 9:
		button(column,"运转剑诀　·　%d 道行" % COST[s.qi],cultivate,s.dao<COST[s.qi])
	button(column,"山门调息",rest,s.hp>=max_hp())
	label("山中猎妖",22)
	for i in BEASTS.size():
		var b = BEASTS[i]
		button(column,"%s　·　%s　 Lv.%d" % [b[0],b[1],b[3]],hunt.bind(i),level()<b[3])

func initiate():
	s.qi = 1
	s.hp = max_hp()
	s.bag.append(0)
	refresh("习得青崖剑诀，获赠青竹剑，可在装备页佩戴。")

func rest():
	s.hp = max_hp()
	refresh("气血已恢复。")

func cultivate():
	if s.qi < 1 or s.qi >= 9 or s.dao < COST[s.qi]: return
	s.dao -= COST[s.qi]
	s.qi += 1
	s.hp = max_hp()
	refresh("剑气归元，突破至炼气"+CN[s.qi]+"层。")

func hunt(i):
	if not s.qi or level()<BEASTS[i][3]: return
	foe = i
	enemy_hp = BEASTS[i][4]
	cooldown = 0
	refresh(BEASTS[i][1]+"在山道上现身。")

func battle_view():
	var b = BEASTS[foe]
	banner(b[2])
	label("%s　%d / %d" % [b[1],enemy_hp,b[4]],22)
	button(column,"青锋",turn.bind("青锋"))
	button(column,"断云　·　炼气三层",turn.bind("断云"),s.qi<3 or cooldown>0)
	button(column,"服用回春丹　×%d" % s.pills,turn.bind("回春丹"),not s.pills or s.hp==max_hp())
	button(column,"催动破邪符　×%d" % s.talismans,turn.bind("破邪符"),not s.talismans)
	button(column,"撤回山门",retreat)

func retreat():
	foe = -1
	refresh("已撤回山门。")

func turn(move):
	if foe < 0: return
	var b = BEASTS[foe]
	var damage = 12 + level()*4 + s.qi*3 + s.gear[0]*5 + s.gear[3]*2
	if move == "断云":
		if cooldown or s.qi < 3: return
		damage = roundi(damage*1.85)
		cooldown = 2
	elif move == "回春丹":
		if not s.pills: return
		s.pills -= 1
		s.hp = mini(max_hp(),s.hp+45)
		damage = 0
	elif move == "破邪符":
		if not s.talismans: return
		s.talismans -= 1
		damage += 36
	cooldown = maxi(0,cooldown-1)
	enemy_hp -= damage
	if enemy_hp <= 0:
		win()
		return
	var hit = maxi(2,b[5]-floori(s.qi/2.0)-s.gear[1]*3)
	s.hp -= hit
	if s.hp <= 0:
		foe = -1
		s.hp = max_hp()
		refresh("战败，由同门护送回山门调息。")
	else: refresh("%s已施展，妖兽反击造成 %d 伤害。" % [move,hit])

func win():
	var b = BEASTS[foe]
	var old = level()
	var earned = mini(1320-s.xp,b[6])
	s.xp += earned
	s.dao += b[7]
	var qty = foe+1
	s.herb += qty
	s.ore += qty
	s.ink += qty
	var msg = "击败%s，经验 +%d，道行 +%d。灵草、玄铁、灵墨各 +%d。" % [b[1],earned,b[7],qty]
	if randf()<0.48:
		var slot = randi_range(0,3)
		var rank_idx = randi_range(0,foe)
		var id = slot*3+rank_idx
		if not s.bag.has(id): s.bag.append(id)
		else: s.ore += 1
		msg += "　缴获"+GEAR[slot][rank_idx]+"，重复装备化为玄铁。"
	if level()>old: s.hp = max_hp()
	foe = -1
	refresh(msg)

func workshop():
	label("山门工坊",22)
	label("可习两门　%d / 2　·　灵草 %d　玄铁 %d　灵墨 %d" % [s.skills.size(),s.herb,s.ore,s.ink])
	if not s.qi:
		label("先到山门参悟剑诀，再习生活技艺。")
		return
	for skill in SKILLS:
		label(skill,20,"#e4c68e")
		if not s.skills.has(skill):
			if pending == skill:
				button(column,"确认习得"+skill+" · 占用一个名额",learn.bind(skill))
			else:
				button(column,"研习"+skill,choose.bind(skill),s.skills.size()>=2)
		elif skill == "炼丹":
			button(column,"回春丹　·　灵草 2　｜　回复45气血",craft.bind(skill),s.herb<2)
		elif skill == "画符":
			button(column,"破邪符　·　灵墨 2　｜　额外36伤害",craft.bind(skill),s.ink<2)
		else:
			for slot in SLOTS.size():
				var rank_idx = mini(2,floori((level()-1)/3.0))
				var id = slot*3+rank_idx
				button(column,"%s　·　玄铁 %d" % [GEAR[slot][rank_idx],(rank_idx+1)*3],forge.bind(slot,rank_idx),s.ore<(rank_idx+1)*3 or s.bag.has(id))

func choose(skill):
	pending = skill
	render()

func learn(skill):
	if not s.qi or not SKILLS.has(skill) or s.skills.has(skill) or s.skills.size()>=2: return
	s.skills.append(skill)
	pending = ""
	refresh("习得"+skill+"。")

func craft(skill):
	if not s.skills.has(skill): return
	if skill=="炼丹" and s.herb>=2:
		s.herb -= 2
		s.pills += 1
		refresh("炼成回春丹，可在猎妖时服用。")
	elif skill=="画符" and s.ink>=2:
		s.ink -= 2
		s.talismans += 1
		refresh("绘成破邪符，可在猎妖时催动。")

func forge(slot,rank_idx):
	var cost = (rank_idx+1)*3
	var id = slot*3+rank_idx
	if not s.skills.has("制器") or s.ore<cost or s.bag.has(id): return
	s.ore -= cost
	s.bag.append(id)
	refresh("制成"+GEAR[slot][rank_idx]+"。")

func inventory():
	label("随身装备",22)
	for slot in SLOTS.size():
		var worn = s.gear[slot]
		label(SLOTS[slot]+"　·　"+("未装备" if not worn else GEAR[slot][worn-1]),19,"#e4c68e")
		for i in 3:
			if s.bag.has(slot*3+i):
				var stat = ["攻击 +%d","减伤 +%d","气血上限 +%d","攻击 +%d"][slot] % ((i+1)*[5,3,14,2][slot])
				button(column,"%s　%s　%s" % [GEAR[slot][i],stat,"已穿戴" if worn==i+1 else "穿戴"],equip.bind(slot,i),worn==i+1)
	label("丹符　·　回春丹 %d　破邪符 %d" % [s.pills,s.talismans])

func equip(slot,rank_idx):
	if not s.bag.has(slot*3+rank_idx): return
	s.gear[slot] = rank_idx+1
	s.hp = mini(s.hp,max_hp())
	refresh("已穿戴"+GEAR[slot][rank_idx]+"。")

func online_view():
	label("同服猎妖 · 青崖山",22)
	banner("elk")
	if not online_error.is_empty(): label(online_error)
	if online_data.has("hp"):
		label("第%d轮　灵鹿气血 %d/120" % [int(online_data.wave),int(online_data.hp)])
		label("在线修士 %d　累计贡献 %d" % [int(online_data.online),int(online_data.score)])
		label(str(online_data.get("message","")))
	else: label("正在联络香港服，可返回山门继续修行。")
	button(column,"合力出剑",contact_world.bind(true),not s.qi or online_busy or online_data.get("hp",0)<=0)

func poll_world():
	if page == "同服": contact_world(false)

func contact_world(attack):
	if online_busy: return
	online_busy = true
	var route = "/strike" if attack else "/world"
	var method = HTTPClient.METHOD_POST if attack else HTTPClient.METHOD_GET
	var err = online_request.request(WORLD_URL+route,["Authorization: Bearer "+device_token],method)
	if err != OK:
		online_busy = false
		online_error = "香港服连接失败，稍后自动重试。"

func online_done(result, code, _headers, body):
	online_busy = false
	var data = JSON.parse_string(body.get_string_from_utf8()) if result==HTTPRequest.RESULT_SUCCESS and code==200 else null
	if data is Dictionary and data.has("hp"):
		online_data = data
		online_error = ""
	else:
		online_data = {}
		online_error = "香港服暂时无法连接，稍后自动重试。"
	if page=="同服": render()
