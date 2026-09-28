extends Node
## 多语言：中文 / English。所有界面文本从这里取。
## 用法：L.t("menu_title")

signal language_changed

var current := "zh"

# 每条: key: [中文, English]
const STRINGS := {
	"game_title": ["The Backrooms", "The Backrooms"],
	"game_sub": ["切入，切出，活下去", "No-clip in. No-clip out. Stay alive."],
	"menu_continue": ["继续游戏", "Continue"],
	"menu_single": ["单人游戏", "Singleplayer"],
	"menu_multi": ["多人游戏", "Multiplayer"],
	"menu_settings": ["设置", "Settings"],
	"menu_quit": ["退出游戏", "Quit"],
	"back": ["返回", "Back"],
	"start": ["开始", "Start"],
	"cancel": ["取消", "Cancel"],
	"confirm": ["确定", "OK"],
	"close": ["关闭", "Close"],
	"save": ["保存", "Save"],
	"on": ["开", "On"],
	"off": ["关", "Off"],
	"done": ["完成", "Done"],
	"name": ["名称", "Name"],
	"address": ["地址", "Address"],
	"port": ["端口", "Port"],
	"apply": ["应用", "Apply"],

	# 单人游戏创建
	"new_world": ["创建新的游戏", "Create New Game"],
	"world_name": ["存档名", "World Name"],
	"difficulty": ["难度", "Difficulty"],
	"diff_peaceful": ["和平", "Peaceful"],
	"diff_easy": ["简单", "Easy"],
	"diff_normal": ["普通", "Normal"],
	"diff_hard": ["困难", "Hard"],
	"diff_peaceful_desc": ["不会出现敌对实体。", "No hostile entities."],
	"diff_easy_desc": ["实体较少、伤害较低。", "Fewer, weaker entities."],
	"diff_normal_desc": ["标准体验。", "The standard experience."],
	"diff_hard_desc": ["实体更多、伤害更高，理智流失更快。", "More entities, more damage, faster sanity loss."],
	"game_mode": ["游戏模式", "Game Mode"],
	"mode_survival": ["生存", "Survival"],
	"mode_creative": ["创造", "Creative"],
	"mode_spectator": ["观察者", "Spectator"],
	"mode_survival_desc": ["生命、饥饿与理智全部生效，物资靠自己找。", "Health, hunger and sanity matter. Scavenge to live."],
	"mode_creative_desc": ["不会受伤，可以飞行，物品用 /give 随意取。", "Invulnerable, flight, unlimited items via /give."],
	"mode_spectator_desc": ["穿过一切观察后室，实体看不见你。", "Pass through everything. Entities ignore you."],
	"seed_label": ["种子（留空随机）", "Seed (blank = random)"],

	# 多人
	"mp_title": ["多人游戏", "Multiplayer"],
	"mp_host": ["创建房间（主机）", "Host a World"],
	"mp_join": ["加入房间（直连）", "Join via Direct Connect"],
	"mp_join_addr": ["服务器地址", "Server Address"],
	"mp_join_hint": ["填主机的 IP:端口，例如 192.168.1.5:25565", "Enter host IP:port, e.g. 192.168.1.5:25565"],
	"mp_player_name": ["玩家名", "Player Name"],
	"mp_connect": ["连接", "Connect"],
	"mp_connecting": ["正在连接…", "Connecting…"],
	"mp_failed": ["连接失败", "Connection failed"],
	"mp_open_lan": ["对局域网开放", "Open to LAN"],
	"mp_lan_opened": ["已开放，端口 %d。其他玩家可直连你的 IP。", "Opened on port %d. Others can direct-connect to your IP."],
	"mp_disconnect": ["断开连接", "Disconnect"],
	"mp_players": ["在线玩家", "Players Online"],
	"mp_host_note": ["你就是主机；其他人直连你的 IP:端口。人数上限 1024。", "You are the host; others direct-connect to your IP:port. Cap: 1024."],
	"mp_kicked": ["你已被移出房间", "You were kicked"],
	"mp_host_left": ["主机已离开", "Host left"],

	# 暂停
	"pause_title": ["游戏菜单", "Game Menu"],
	"pause_resume": ["回到游戏", "Back to Game"],
	"pause_save_quit": ["保存并退出到主菜单", "Save & Quit to Title"],

	# 设置
	"set_general": ["通用", "General"],
	"set_controls": ["按键", "Controls"],
	"set_language": ["语言 Language", "Language"],
	"set_gamma": ["亮度（伽马）", "Brightness (Gamma)"],
	"set_gamma_dark": ["昏暗", "Moody"],
	"set_gamma_bright": ["明亮", "Bright"],
	"set_sens": ["鼠标灵敏度", "Mouse Sensitivity"],
	"set_fov": ["视场角", "Field of View"],
	"set_volume": ["主音量", "Master Volume"],
	"set_shadows": ["阴影", "Shadows"],
	"set_binds_hint": ["点击一个按键然后按下新键。Esc 取消。", "Click a bind, then press a new key. Esc cancels."],
	"set_binds_reset": ["恢复默认", "Reset to Defaults"],
	"set_press_key": ["按任意键…", "Press any key…"],

	# 动作名（键位界面）
	"act_move_forward": ["前进", "Move Forward"],
	"act_move_back": ["后退", "Move Backward"],
	"act_move_left": ["左移", "Strafe Left"],
	"act_move_right": ["右移", "Strafe Right"],
	"act_sprint": ["疾跑", "Sprint"],
	"act_jump": ["跳跃", "Jump"],
	"act_crouch": ["蹲下", "Crouch"],
	"act_interact": ["互动 / 打开合成台与电脑", "Interact / Crafting Table & Computers"],
	"act_use_item": ["使用物品", "Use Item"],
	"act_throw_item": ["投掷 / 重掷（按住蓄力）", "Throw (hold to charge)"],
	"act_inventory": ["物品栏", "Inventory"],
	"act_chat": ["聊天 / 命令", "Chat / Commands"],
	"act_flashlight": ["手电筒", "Flashlight"],
	"act_drop": ["丢弃手中物品", "Drop Held Item"],
	"act_fly": ["飞行开关（创造/观察者）", "Toggle Fly (Creative/Spectator)"],
	"act_players": ["玩家列表（按住）", "Player List (hold)"],

	# HUD
	"hud_hp": ["生命", "HP"],
	"hud_hunger": ["饱食", "Food"],
	"hud_sanity": ["理智", "Sanity"],
	"hud_stamina": ["体力", "Stamina"],
	"hud_presses": ["冲压币", "Presses"],
	"interact_prefix": ["按 %s", "Press %s"],
	"interact_pickup": ["拾取 %s", "Pick up %s"],
	"interact_open": ["打开", "Open"],
	"interact_door": ["开门", "Open door"],
	"interact_door_locked": ["需要对应的层级钥匙", "Requires the matching Level Key"],
	"interact_door_wrongkey": ["这把钥匙不对", "Wrong key"],
	"interact_craft": ["使用合成台", "Use crafting table"],
	"interact_computer": ["使用电脑", "Use computer"],
	"interact_trader": ["交易", "Trade"],
	"interact_stairs": ["走上楼梯", "Take the stairs"],
	"interact_stairs_down": ["走下楼梯", "Take the stairs down"],
	"interact_elevator": ["乘电梯", "Take the elevator"],
	"interact_dive": ["潜入水中", "Dive in"],
	"interact_hole": ["钻进地洞", "Climb into the hole"],
	"interact_car": ["检查车辆", "Search the car"],
	"interact_vending": ["使用售货机", "Use vending machine"],
	"interact_shelf": ["查看货架", "Check the shelf"],
	"interact_bed": ["休息（恢复并记录重生点）", "Rest (heal & set spawn)"],
	"interact_talk": ["交谈", "Talk"],
	"interact_sign": ["阅读告示", "Read the sign"],
	"interact_fountain": ["饮水", "Drink from fountain"],
	"interact_fridge": ["翻找冰箱", "Search the fridge"],
	"interact_terminal": ["使用终端", "Use terminal"],
	"interact_boiler": ["进入锅炉房", "Enter the boiler room"],
	"interact_door_wood": ["推开深色木门", "Push the dark wooden door"],
	"interact_road": ["沿土路走", "Follow the dirt road"],
	"interact_signs": ["沿指示牌方向走", "Follow the signs"],
	"interact_tower": ["爬上水塔", "Climb the water tower"],
	"interact_gate": ["穿过大门", "Go through the gate"],
	"interact_window": ["靠近窗户…", "Approach the window…"],

	# 物品栏 / 合成
	"inv_title": ["物品栏", "Inventory"],
	"inv_craft": ["合成", "Crafting"],
	"inv_craft_table": ["合成台", "Crafting Table"],
	"inv_recipes": ["配方", "Recipes"],
	"inv_result": ["产物", "Result"],
	"inv_trash": ["销毁槽", "Trash"],
	"inv_need_table": ["需要合成台", "Needs a crafting table"],
	"inv_missing": ["材料不足", "Missing ingredients"],
	"inv_full": ["物品栏已满", "Inventory full"],
	"obj_badge": ["后室物品", "Backrooms Object"],
	"obj_no": ["Object %s", "Object %s"],
	"item_use": ["使用", "Use"],
	"item_drink": ["饮用", "Drink"],
	"item_eat": ["食用", "Eat"],
	"item_throw": ["投掷", "Throw"],
	"item_spray": ["喷洒", "Spray"],
	"item_read": ["开机", "Power on"],
	"item_empty": ["是空的", "It's empty"],
	"item_sprayer_hint": ["拿在手里按使用键装填当前手持液体", "Hold and Use with a liquid equipped to load it"],
	"sprayer_loaded": ["已装填：%s（%d 次）", "Loaded: %s (%d charges)"],
	"sprayer_empty": ["喷雾器空了", "The sprayer is empty"],
	"lighter_need": ["需要打火机点燃", "Needs a lighter to ignite"],

	# 纸笔 / 墙标记 / 灭火器
	"writer_paper": ["写张纸条", "Write a Note"],
	"writer_sticky": ["写张便签", "Write a Sticky Note"],
	"writer_notebook": ["笔记本", "Notebook"],
	"writer_read": ["纸条上的字", "The Note Says"],
	"writer_placeholder": ["在这里写……", "Write here…"],
	"writer_sticky_hint": ["写好会贴在面前的墙上", "It will be stuck to the wall in front of you"],
	"writer_no_wall": ["面前没有可以贴的墙", "No wall in front to stick it on"],
	"wall_mark_arrow_r": ["右箭头", "right arrow"], "wall_mark_arrow_l": ["左箭头", "left arrow"],
	"wall_mark_arrow_u": ["上箭头", "up arrow"], "wall_mark_arrow_d": ["下箭头", "down arrow"],
	"wall_mark_x": ["X", "X"], "wall_mark_o": ["O", "O"],
	"wall_marked": ["在墙上画了个 %s", "Drew a %s on the wall"],
	"wall_mark_switch": ["下一个记号：%s", "Next symbol: %s"],
	"marker_dry": ["这支马克笔没墨了", "This marker ran dry"],
	"ext_use": ["嗤——干粉喷了出去", "Psssh — the extinguisher discharges"],
	"ext_put_out": ["火灭了", "Fire's out"],
	"ext_empty": ["灭火器空了", "The extinguisher is empty"],
	"ext_wall_take": ["从墙上取下灭火器", "Take the fire extinguisher"],
	"interact_ext": ["取走灭火器", "Take extinguisher"],
	"interact_sewer": ["掀开井盖下去", "Lift the cover and climb down"],
	"interact_ladder": ["爬上去", "Climb up"],
	"sewer_down": ["你顺着梯子爬进了下水道", "You climb down into the sewer"],
	"sewer_up": ["你爬回了地面", "You climb back up to the street"],
	"msg_note_taken": ["写好了", "Done"],
	"msg_note_read_empty": ["（空白）", "(blank)"],
	"warp_tele": ["视野一折，你掉进了别的位置", "Your vision folds — you blink somewhere else"],
	"squirt_msg": ["噗嗤——水花四溅", "Psshh — water everywhere"],
	"axe_hit": ["你抡起消防斧劈中了 %s", "You bury the fire axe in the %s"],
	"radio_close": ["收音机：噼啪声炸成一片——切出点就在这附近！", "Radio: crackle spikes — a no-clip point is right here!"],
	"radio_mid": ["收音机：不起眼的杂音在渐渐变强…", "Radio: an inconspicuous hum is slowly building…"],
	"radio_far": ["收音机：只有平静的静电", "Radio: nothing but calm static"],
	"amb_scream": ["远处传来一声长长的惨叫", "A long scream somewhere far away"],
	"amb_drag": ["什么被在地上拖行的声音，由远及近，又消失了", "Something dragged across the floor — coming closer, then silence"],
	"amb_thump": ["头顶传来沉重的敲击", "A heavy thud from above"],
	"amb_cry": ["像是有人在墙后哭", "Like someone crying behind the wall"],
	"amb_phone": ["一部公用电话在远处响了两声就断了", "A payphone rings twice far away, then stops"],
	"blackout_start": ["嗡的一声——整层的灯都灭了", "With a hum, every light on the level goes out"],
	"blackout_end": ["灯光闪烁几下，重新亮了起来", "The lights flicker and come back on"],
	"cmd_levels_head": ["本作的层级：", "Levels in this game:"],
	"l3999_wish": ["你摸了摸那扇发着暖光的门。心愿生效了", "You touch the softly glowing door. The wish takes hold"],

	# 使用反馈
	"drank_almond": ["杏仁水的味道让你镇定了下来。", "The almond taste steadies you."],
	"drank_super": ["温热的能量流遍全身。你感觉前所未有的好。", "Warm energy floods you. You feel incredible."],
	"drank_cashew": ["味道像杏仁水……但有什么东西注意到了你。", "Tastes like almond water… but something noticed you."],
	"drank_pain": ["烧灼般的剧痛吞没了你。", "Burning pain swallows you whole."],
	"ate_royal": ["无比满足。伤口在愈合，思绪也清晰了。", "Deeply satisfying. Wounds close, thoughts clear."],
	"ate_food": ["稍微不那么饿了。", "A little less hungry."],
	"bandaged": ["你包扎好了伤口。", "You patched yourself up."],
	"key_taken": ["钥匙入手冰凉，上面刻着看不懂的符号。", "The key is cold, etched with unreadable glyphs."],
	"jerry_touch": ["一阵纯粹的快乐涌上心头。", "A wave of pure happiness washes over you."],
	"deathmoth_dust": ["尘粉让你咳了起来。", "The dust makes you cough."],

	# 聊天 / 命令
	"chat_hint": ["输入消息，/ 开头为命令", "Type a message, / for commands"],
	"chat_say": ["<%s> %s", "<%s> %s"],
	"cmd_unknown": ["未知命令：%s。输入 /help 查看帮助。", "Unknown command: %s. Try /help."],
	"cmd_usage": ["用法：%s", "Usage: %s"],
	"cmd_help": ["命令：/help /gamemode /difficulty /give /level /tp /heal /feed /sanity /kill /seed /list /kick /time /clear", "Commands: /help /gamemode /difficulty /give /level /tp /heal /feed /sanity /kill /seed /list /kick /time /clear"],
	"cmd_no_perm": ["只有主机可以这么做", "Only the host can do that"],
	"cmd_give_ok": ["已获得 %s ×%d", "Gave %s ×%d"],
	"cmd_no_item": ["没有这个物品：%s", "No such item: %s"],
	"cmd_level_ok": ["前往 %s", "Travelling to %s"],
	"cmd_no_level": ["没有这个层级：%s", "No such level: %s"],
	"cmd_set": ["已设置", "Set"],

	# 死亡 / 出生
	"you_died": ["你死了", "You Died"],
	"death_cause_entity": ["被 %s 杀死了", "Killed by %s"],
	"death_cause_sanity": ["理智归零，你在这片黄色里消失了", "Your mind gave out somewhere in the yellow"],
	"death_cause_starve": ["饿死了", "Starved"],
	"death_cause_pain": ["液态痛苦带走了你", "Liquid Pain took you"],
	"respawn": ["重生", "Respawn"],
	"spawn_set": ["重生点已记录", "Spawn point set"],
	"level_enter": ["Level %s", "Level %s"],

	# 理智状态
	"sanity_low": ["墙壁的嗡鸣开始扎根在脑子里…", "The hum is taking root in your skull…"],
	"sanity_verylow": ["别睡了。别睡了。别睡了。", "Don't sleep. Don't sleep. Don't sleep."],
	"halluc_whisper": ["你听见有人叫你的名字", "You hear someone call your name"],
	"halluc_touch": ["有什么拍了拍你的肩膀", "Something taps your shoulder"],
	"halluc_stare": ["画里的人像在看你", "The figure in the painting is watching"],

	# 交易
	"trade_title": ["交易", "Trade"],
	"trade_you_have": ["你持有", "You have"],
	"trade_offer_get": ["获得", "Get"],
	"trade_offer_pay": ["支付", "Pay"],
	"trade_button": ["成交", "Trade"],
	"trade_cant": ["付不起", "Can't afford"],
	"trade_thanks": ["成交愉快。", "Pleasure doing business."],
	"trade_bntg_note": ["B.N.T.G. 只用冲压币交易，路过的可以按老规矩以物易物。", "B.N.T.G. trades in presses; passing wanderers may barter."],
	"trade_free": ["免费领取（新人补给）", "Free (newcomer supplies)"],

	# 电脑
	"pc_boot1": ["BIOS 自检通过", "BIOS check passed"],
	"pc_boot2": ["加载内核…", "Loading kernel…"],
	"pc_boot3": ["进入系统", "Entering system"],
	"pc_wiki": ["资料库", "Database"],
	"pc_terminal": ["终端", "Terminal"],
	"pc_notepad": ["记事本", "Notepad"],
	"pc_files": ["文件", "Files"],
	"pc_about": ["关于", "About"],
	"pc_shutdown": ["关机", "Shut Down"],
	"pc_search": ["搜索", "Search"],
	"pc_open_wiki": ["打开原页面", "Open source page"],
	"pc_pages_levels": ["层级", "Levels"],
	"pc_pages_entities": ["实体", "Entities"],
	"pc_pages_objects": ["物品", "Objects"],
	"pc_pages_groups": ["组织", "Groups"],
	"pc_no_net": ["无法连接外部网络（后室的 Wi-Fi 只会去它想去的地方）", "No uplink (Backrooms Wi-Fi goes where it wants)"],
	"pc_backrom": ["B.u.R.S 可移动计算系统", "B.u.R.S portable computing system"],
	"device_phone": ["手机", "Phone"],
	"device_tablet": ["平板", "Tablet"],
	"device_laptop": ["笔记本", "Laptop"],
	"device_obj93": ["Object 93", "Object 93"],
	"device_flashlight_app": ["手电筒", "Flashlight"],
	"device_battery": ["电量 %d%%", "Battery %d%%"],
	"device_low": ["电量不足", "Battery low"],

	# 玩家列表
	"plist_title": ["玩家列表", "Player List"],
	"plist_you": ["你", "you"],

	# 提示
	"tip_noclip": ["明灭的墙可以穿过去。盯着看太久，它可能就消失了。", "Flickering walls can be walked through. Look too long and they may vanish."],
	"tip_crouch": ["按 Ctrl 蹲下，能钻过低矮处、躲开注视。", "Hold Ctrl to crouch — crawl low, avoid eyes."],
	"tip_craft": ["找到合成台，按 E 打开。", "Find a crafting table, press E."],
	"tip_wiki": ["电脑里的资料库能查层级、实体和物品。", "The database on computers lists levels, entities and objects."],
	"tip_almond": ["杏仁水能稳住你的理智。", "Almond Water steadies the mind."],
	"tip_blink": ["Level 6 里任何光源都不起作用。", "No light source works in Level 6."],

	# 其他
	"loading": ["加载中…", "Loading…"],
	"travel_blackout": ["", ""],
	"door_glyphs": ["（门上的符号无法辨认）", "(The glyphs on the door are unreadable)"],
	"shelf_restocked": ["货架在你转身时悄悄补满了", "The shelves restocked while you looked away"],
	"hole_closing": ["地洞正在缓慢合拢", "The hole is slowly closing"],
	"safe_here": ["灯光下是安全的。它们不敢进来。", "The light is safe. They won't come in."],
	"windows_whisper": ["窗户后面有什么在动", "Something moved behind the window"],
	"infected": ["皮肤下面像是有纸页在翻动…", "Something like paper turns under your skin…"],
	"faded_away": ["你淡出了这一刻。", "You slip out of the moment."],

	# 基地 / 组织
	"base_meg_alpha": ["M.E.G. 阿尔法基地", "M.E.G. Base Alpha"],
	"base_bntg_keep": ["B.N.T.G. 商人之堡", "B.N.T.G. Trader's Keep"],
	"base_toms": ["汤姆餐馆", "Tom's Diner"],
	"base_capital": ["首都城区", "The Capital"],
	"base_bntg_nts": ["B.N.T.G. 新时报广场", "B.N.T.G. New Times Square"],
	"base_meg_beta": ["M.E.G. 贝塔前哨", "M.E.G. Outpost Beta"],
	"base_office_market": ["办公市场", "The Office Market"],
	"base_granary": ["谷仓庇护所", "The Granary Shelter"],
	"greeting_trader": ["看看货吧，冲压币或以物易物都行。", "Take a look. Presses or barter."],
	"greeting_meg": ["新手？先喝口水，资料随便查。", "New? Drink first, then read whatever you need."],
	"greeting_tom": ["坐。今天还剩点面条，可能是昨天剩的。", "Sit. Some noodles left. Maybe from yesterday."],
	"npc_gunsmith": ["军械员", "Quartermaster"],
	"npc_medic": ["医护员", "Medic"],
	"npc_trader": ["商人", "Trader"],
	"npc_wanderer": ["流浪者", "Wanderer"],

	# 剧情碎片
	"intro_1": ["你不记得自己是怎么摔倒的。", "You don't remember falling."],
	"intro_2": ["地毯潮得能拧出水，荧光灯在头顶永不停歇地嗡鸣。", "Damp carpet. Fluorescent hum that never ends."],
	"intro_3": ["这里没有门。只有墙——而墙，偶尔会出错。", "No doors. Just walls — and walls sometimes glitch."],
}

func t(key: String) -> String:
	var e = STRINGS.get(key)
	if e == null:
		return key
	return e[0] if current == "zh" else e[1]

func tf(key: String, args: Array) -> String:
	var s := t(key)
	for a in args:
		var idx := s.find("%s")
		var idxd := s.find("%d")
		if idx == -1 or (idxd != -1 and idxd < idx):
			idx = idxd
		if idx == -1:
			break
		s = s.substr(0, idx) + str(a) + s.substr(idx + 2)
	return s

func set_language(lang: String) -> void:
	if lang in ["zh", "en"]:
		current = lang
		language_changed.emit()
