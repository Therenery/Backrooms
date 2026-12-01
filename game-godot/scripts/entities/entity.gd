extends CharacterBody3D
## 通用实体：外观 + 行为由 ENTITY_DEFS 驱动。服务器模拟，客户端镜像。
## 危险程度按 Wikidot 原文：派对客力量与成年男子相当，赤手空拳能打赢一个，
## 但被一群围住就难说；它们近视、行动缓慢。无面灵通常无害；杰瑞不伤人，
## 但接触它可能被「重编程」成信徒（Entity 7）；笑魇被光吸引；暗行者怕杏仁水等。

var kind := "faceling"
var def := {}
var hp := 20.0
var state := "wander"     # wander / chase / stalk / flee / passive / mimic / hidden
var target: Node3D
var attack_cd := 0.0
var touch_cd := 0.0
var wander_to := Vector3.ZERO
var wander_wait := 0.0

## 外部模型库。工程约定：不用 class_name，一律 preload。
const ModelsDB := preload("res://scripts/world/models.gd")
## 人形模型"穿衣服"的分面上色。工程约定不用 class_name，走 preload。
const CharacterLook := preload("res://scripts/world/character_look.gd")
var life := 0.0
var provoked := false
var speed_mult := 1.0
var moth_female := false

# 新增 5 种实体专用变量
var _lightguide_mesh: MeshInstance3D = null
var _lightguide_light: OmniLight3D = null
var _guide_target_pos := Vector3.INF
var _guide_retarget_cd := 0.0
var _guide_waiting := false
var _guide_touch_cd := 0.0
var _guide_vanish_timer := 30.0
var _guide_fading := false

var _burster_state := "dormant"
var _burster_warn_timer := 0.0
var _burster_pustules: Array[MeshInstance3D] = []

# 派对客（Entity 67）部位 / 缠住 / 尸体状态
var _pg_arm_hp: Array = [30.0, 30.0]  # 左右鳗鱼手臂各自的血池
var _pg_stagger := 0.0                # 手臂被打断后的硬直剩余秒数
var _grab_target: Node3D = null       # 正被手臂缠住的玩家
var _grab_t := 0.0                    # 已缠住的累计秒数
var _pg_corpse := false               # 尸体状态：躺着等火化或再生
var _pg_corpse_t := 0.0               # 尸体剩余秒数（30 秒后再生）
var _pg_burn := 0.0                   # 尸体累计的火烧伤害（40 点火化）
var _pg_regenerated := false          # 只再生一次
# 爆裂者（Entity 11）杏仁水灼烧：剩余秒数，期间每秒 25 伤且后退
var _almond_burn := 0.0

var _swarm_rats: Array[Node3D] = []
var _rat_scream_timer := 60.0
var _rat_screaming := false
var _rat_scream_dur := 0.0
var _rat_scream_prey: Node3D = null

var _crane_wing_l: Node3D = null
var _crane_wing_r: Node3D = null
var _crane_flap_cd := 3.0
var _crane_flapping_timer := 0.0

var _human_speak_cd := 0.0
var _human_stop_timer := 0.0
var _flee_timer := 0.0

# 杰瑞（Entity 7）信徒状态：由杰瑞自己持有并逐帧驱动。
# 杰瑞不在 damageable 组里，玩家打不到它，它活着就能一直维护这个状态。
var _believer: Node3D = null
var _believer_left := 0.0
var _believer_last_sanity := 0.0
var _believer_overlay: Control = null

# 笑魇（Entity 3）专用状态
var _smiler_lit := 0.0      # 被手电直照脸的累计时长
var _smiler_vanish := 0.0   # 驱笑剂生效后的剩余消失时间
var _smiler_retreat := 0.0  # 被强光逼退后还没退完的距离

var body_root: Node3D
var mat: ShaderMaterial = null
var dead := false
var anim_player: AnimationPlayer = null
var current_anim := ""
var _anim_idle := ""
var _anim_walk := ""
var _anim_run := ""

const ENTITY_DEFS := {
	# 笑魇（Entity 3）：黑暗里的反光眼睛与一排尖牙；被光吸引，会追任何
	# 带光的东西（丢出去的灯优先）。保命法则是「保持对视，慢慢后退」——
	# 玩家正对它（视线夹角 25° 内、12 米内）时它降到 30% 速度逐渐后退；
	# 只有猎物背对它、跑动或弄出巨响时才加速扑击。
	# 直视侵蚀理智没有原文依据（旧版 sanity_aura/sanity_dps 已删）。
	# 杏仁水炸弹对它无效；对症药是驱笑剂（Object 3）。
	"smiler": {"name": ["笑魇", "Smiler"], "hp": 30, "dmg": 12, "speed": 2.4, "aggro": 18,
		"attack_r": 1.6, "behavior": "smiler", "ghost": true, "scale": 1.4,
		"light_lure": true, "wiki": "entity-3", "num": "3", "hostile": true},
	"deathmoth": {"name": ["死亡飞蛾", "Death Moth"], "hp": 5, "dmg": 6, "speed": 3.0, "aggro": 14,
		"attack_r": 2.2, "behavior": "moth", "flying": true, "scale": 0.5, "wiki": "entity-4", "num": "4",
		"light_lure": true, "hostile": true},
	"clump": {"name": ["肢团", "Clump"], "hp": 25, "dmg": 18, "speed": 1.4, "aggro": 10,
		"attack_r": 1.3, "behavior": "drift", "ghost": true, "scale": 1.5, "wiki": "entity-5", "num": "5",
		"almond_kill": true, "hostile": true},
	"duller": {"name": ["暗行者", "Duller"], "hp": 35, "dmg": 14, "speed": 2.6, "aggro": 20,
		"attack_r": 1.7, "behavior": "angel", "ghost": true, "scale": 1.9, "wiki": "entity-6", "num": "6",
		"almond_kill": true, "sanity_aura": 7.0, "sanity_dps": 2.0, "hostile": true},
	# 杰瑞（Entity 7）：蓝色金刚鹦鹉（紫蓝金刚鹦鹉体型），会说人话、能像
	# 口齿清晰的成年人一样理性交谈；不主动伤人。真正的危险在接触之后——
	# Wiki 原文写它能把接触者神经重编程成邪教式的「杰瑞的信徒」。
	# 游戏里摸它触发传教对话并进入 90 秒信徒状态（见 _tick_believer）。
	# 栖息层：原文是 Level 274，本工程没做 274 层，改为在 L1 与 L3 低概率
	# 出现（levels_db.gd 的 entities 表，各 0.02）。
	"jerry": {"name": ["杰瑞", "Jerry"], "hp": 30, "dmg": 0, "speed": 1.2, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "scale": 0.6, "bird": true, "wiki": "entity-7", "num": "7",
		"hostile": false, "jerry_touch": true},
	"dog": {"name": ["猎犬", "Hound"], "hp": 25, "dmg": 15, "speed": 3.6, "aggro": 16,
		"attack_r": 1.7, "behavior": "chase", "quad": true, "scale": 1.0, "wiki": "entity-8", "num": "8",
		"almond_kill": true, "hostile": true},
	"faceling": {"name": ["无面灵", "Faceling"], "hp": 30, "dmg": 10, "speed": 1.6, "aggro": 0,
		"attack_r": 1.6, "behavior": "faceling", "humanoid": true, "scale": 1.0, "wiki": "entity-9", "num": "9",
		"hostile": false},
	"skinstealer": {"name": ["窃皮者", "Skin-Stealer"], "hp": 40, "dmg": 18, "speed": 3.2, "aggro": 9,
		"attack_r": 1.8, "behavior": "mimic", "humanoid": true, "scale": 1.0, "wiki": "entity-10", "num": "10",
		"almond_kill": true, "hostile": true},
	"wretch": {"name": ["痉挛者", "Wretch"], "hp": 35, "dmg": 14, "speed": 3.4, "aggro": 18,
		"attack_r": 1.7, "behavior": "chase", "humanoid": true, "scale": 1.0, "wiki": "entity-15", "num": "15",
		"hostile": true, "almond_kill": true},
	# 派对客（Entity 67）——依据 wiki_db.gd entity-67 正文：
	#   力量与成年男子相当，赤手空拳能打赢一只；近视、行动慢，官方建议第一条是"跑"。
	#   真正的杀招是鳗鱼状手臂：被缠上就没有回头路，原文明说诅咒属超自然
	#   （The curse is not caused by infection, venom, or disease. This is supernatural.），
	#   所以没有任何药能压制——被手臂缠满 3 秒直接判定转化。
	#   击杀流程：先切手臂（周身最薄弱，受击伤害 ×2.5，打掉一只硬直 4 秒；
	#   硬直期间打头脸 ×3），打倒后尸体必须 30 秒内火化，否则以 50% 血量再生一次。
	#   皮肤防火抗切割：无来源伤害（火团、投掷迸溅）只算 10%；火化累计 40 点。
	#   火盐 / 酒精瓶 / 燃烧瓶（需打火机点燃）炸开后留下的火团都能火化。
	"partygoer": {"name": ["派对客", "Partygoer"], "hp": 35, "dmg": 6, "speed": 1.1, "aggro": 20,
		"attack_r": 1.8, "behavior": "chase", "party": true, "scale": 1.05, "wiki": "entity-67", "num": "67",
		"hostile": true, "almond_kill": true,
		"arm_mult": 2.5, "arm_hp": 30.0, "stagger_time": 4.0, "head_mult": 3.0,
		"grab_time": 3.0, "regen_time": 30.0, "regen_hp": 0.5,
		"fire_mult": 0.1, "cremate_burn": 40.0},
	# 派对之主（Entity 167 / The Party Hosts）——依据
	# https://backrooms-wiki.wikidot.com/entity-167（作者 Stretchsterz，CC BY-SA 3.0）。
	#
	# 原文：巨大、贪食的畸形体，看起来由蛋糕和糖霜做成，正中央一只巨大的人形眼睛。
	# 完全不能移动，总是黏在墙面或天花板上；身体厚可达 2 米，通常和附着的整块
	# 表面一样大。它不能主动攻击，只有猎物进入范围才进食：眼睛张开，露出嘴与
	# 多颗形似生日蜡烛的牙齿，伸出长长的、彩色缎带状附肢把人缠住，慢慢拖进口腔。
	# 原文说至今没有任何流浪者从它嘴里逃出来。
	#
	# 它是 Entity 67 派对客的首领，派对客靠疑似心灵感应听它指令，像蜂群；
	# 派对客抓到无法转化的人会拿去喂它。
	#
	# 栖息层：Level Fun、Level 199、Level 188、Level 20（Level 20 已绝迹）。
	# 本工程只做了 L26（The SS Fun =)），199 / 188 / 20 三层都没有，Level Fun
	# 也没有独立层级，所以只在 L26 生成，每局最多一只。
	#
	# 血量按"能被打死"给：原文提到 M.E.G. 打了三十多分钟才杀死一只。游戏里
	# 单人斧头约 55 伤害/秒，1800 血约半分钟，一队人更快；不学窗户、骨盗那种
	# 无敌写法。它不能动，玩家死在贪心上，不在数值上。
	"party_host": {"name": ["派对之主", "The Party Host"], "hp": 1800, "dmg": 0, "speed": 0.0, "aggro": 0,
		"attack_r": 3.0, "behavior": "party_host", "party": true, "scale": 1.0,
		"wiki": "entity-167", "num": "167", "hostile": true, "static_form": true, "flying": true,
		"feed_time": 2.5},
	"animation": {"name": ["动画生物", "Animation"], "hp": 30, "dmg": 12, "speed": 3.0, "aggro": 22,
		"attack_r": 1.6, "behavior": "chase", "toon": true, "scale": 1.2, "wiki": "level-94",
		"hostile": true, "night_only": true},
	"thing7": {"name": ["水下之物", "Thing On Level 7"], "hp": 100, "dmg": 25, "speed": 2.2, "aggro": 26,
		"attack_r": 2.4, "behavior": "lurk", "ghost": true, "scale": 3.0, "wiki": "level-7",
		"hostile": true, "sanity_aura": 14.0, "sanity_dps": 4.0},
	"thing8": {"name": ["洞中之物", "Thing On Level 8"], "hp": 80, "dmg": 22, "speed": 2.8, "aggro": 24,
		"attack_r": 2.0, "behavior": "chase", "ghost": true, "scale": 2.6, "wiki": "level-8",
		"hostile": true, "almond_kill": true},
	# 窗户（Entity 2）——Wiki 原文：人造武器伤不到它。原先靠 9999 血硬扛，
	# 高伤武器仍能打死；现在改用 invulnerable 标记，hurt() 直接不收伤害。
	"windows": {"name": ["窗户", "Windows"], "hp": 9999, "dmg": 16, "speed": 0.0, "aggro": 12,
		"attack_r": 3.5, "behavior": "window", "ghost": true, "scale": 2.0, "wiki": "entity-2", "num": "2",
		"hostile": true, "sanity_aura": 8.0, "sanity_dps": 2.5, "static_form": true,
		"invulnerable": true},
	# 实体潮出自隐藏层 Level !，该层是非正典内容，Wikidot 没有可对应的页面；
	# 原来填的 level-run 会拼出 404 链接，留空让调用方跳过外链。
	"horde": {"name": ["实体潮", "The Horde"], "hp": 25, "dmg": 16, "speed": 3.4, "aggro": 200,
		"attack_r": 1.8, "behavior": "horde", "ghost": true, "scale": 1.8, "wiki": "",
		"hostile": true},
	"hellspawn": {"name": ["地狱爪牙", "Hellspawn"], "hp": 55, "dmg": 20, "speed": 3.6, "aggro": 22,
		"attack_r": 1.9, "behavior": "chase", "humanoid": true, "scale": 1.15, "wiki": "level-666",
		"hostile": true, "sanity_aura": 7.0, "sanity_dps": 2.5},
	"wm_face": {"name": ["怀德梅之脸", "Wytchmer's Face"], "hp": 40, "dmg": 14, "speed": 2.2, "aggro": 20,
		"attack_r": 1.6, "behavior": "angel", "ghost": true, "scale": 1.6, "wiki": "level-404",
		"hostile": true, "sanity_aura": 8.0, "sanity_dps": 2.5},
	"hack": {"name": ["咔嚓者", "The Snipt"], "hp": 30, "dmg": 16, "speed": 2.8, "aggro": 16,
		"attack_r": 1.6, "behavior": "chase", "quad": true, "scale": 1.1, "wiki": "level-404",
		"hostile": true},
	"squippy": {"name": ["木偶斯奎皮", "Squippy"], "hp": 9999, "dmg": 0, "speed": 1.0, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "humanoid": true, "scale": 0.55, "wiki": "level-906",
		"hostile": false},
	# 骨盗（Entity 121）——依据 wiki_db.gd entity-121 正文：
	#   巨大、土豆形、疙瘩状病黄皮肤；人造武器几乎免疫（核武器除外，游戏里
	#   没有核武器，所以无敌）。完全静止，不追人；靠模仿人声与实体声把猎物
	#   引到面前。骨窃之力一次只能锁定一个人：锁定后 8 秒内与它对视
	#   （视线夹角 30° 内、20 米内）骨头被无声抽光，直接死亡；
	#   不对视则全程被减速 40%（骨头被抽走一部分）。窗口结束即骨窃得手，
	#   进入 120 秒消化期：完全不动、不攻击、不锁定（原文：闭口消化，
	#   约一周失去骨窃能力；游戏按 120 秒折算）。
	"bone_thief": {"name": ["骨盗", "Bone Thief"], "hp": 9999, "dmg": 999, "speed": 0.0, "aggro": 0,
		"attack_r": 20.0, "behavior": "bonethief", "ghost": true, "scale": 2.2, "wiki": "entity-121", "num": "121",
		"hostile": true, "static_form": true, "invulnerable": true},
	# 5 个新 Wikidot 实体
	"lightguide": {"name": ["光导", "Light Guide"], "hp": 999, "dmg": 0, "speed": 1.6, "aggro": 0,
		"attack_r": 0, "behavior": "guide", "scale": 0.35, "wiki": "entity-35", "num": "35",
		"hostile": false, "invulnerable": true, "flying": true},
	# 爆裂者（Entity 11）——依据 wiki_db.gd entity-11 正文：
	#   只在 Level 3 出现，四肢着地爬行；背上胼胝被激怒时爆开喷酸。
	#   极怕杏仁水：接触会造成严重灼伤，通常恢复不了——实现为灼烧状态
	#   每秒 25 点并后退（_almond_burn），持续泼溅会刷新。
	#   受伤后结茧自保，打破茧就死——代码里没有结茧阶段（只有
	#   dormant/warning/chase），按任务要求不新增，见 docs/ENTITY_BEHAVIOR.md。
	"burster": {"name": ["爆裂者", "Burster"], "hp": 28, "dmg": 9, "speed": 2.2, "aggro": 6,
		"attack_r": 1.6, "behavior": "burster", "quad": true, "scale": 0.95, "wiki": "entity-11", "num": "11",
		"hostile": true},
	"deathrat": {"name": ["死亡鼠", "Death Rat"], "hp": 4, "dmg": 3, "speed": 4.6, "aggro": 0,
		"attack_r": 0.7, "behavior": "swarm", "scale": 0.28, "wiki": "entity-24", "num": "24",
		"hostile": false, "swarm": true},
	"luckycrane": {"name": ["幸运纸鹤", "Lucky Crane"], "hp": 3, "dmg": 4, "speed": 0.8, "aggro": 0,
		"attack_r": 0.8, "behavior": "crane", "scale": 0.12, "wiki": "entity-46", "num": "46",
		"hostile": false, "pickup": "paper_crane"},
	"human": {"name": ["人类", "Human"], "hp": 30, "dmg": 0, "speed": 1.5, "aggro": 0,
		"attack_r": 0, "behavior": "wanderer", "humanoid": true, "scale": 1.0, "wiki": "entity-1", "num": "1",
		"hostile": false},
	"mangled": {"name": ["残缺者", "The Mangled"], "hp": 120, "dmg": 28, "speed": 3.2, "aggro": 24,
		"attack_r": 2.2, "behavior": "chase", "scale": 2.2, "wiki": "entity-63", "num": "63",
		"hostile": true, "sanity_aura": 10.0, "sanity_dps": 3.0},
	# 以下为按原页补点的层级专属实体。行为复用现有分支，外观由 humanoid / quad / flying 程序生成。
	"clicker": {"name": ["咔哒者", "Clicker"], "hp": 20, "dmg": 8, "speed": 3.0, "aggro": 14,
		"attack_r": 1.4, "behavior": "chase", "humanoid": true, "scale": 0.9, "wiki": "", "hostile": true},
	"carny": {"name": ["卡尼", "Carny"], "hp": 40, "dmg": 16, "speed": 2.8, "aggro": 18,
		"attack_r": 1.7, "behavior": "chase", "humanoid": true, "scale": 1.1, "wiki": "", "hostile": true},
	"species388": {"name": ["绯红漫游者", "Species-388"], "hp": 60, "dmg": 10, "speed": 2.2, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "humanoid": true, "scale": 1.2, "wiki": "", "hostile": false},
	"kitty": {"name": ["凯蒂", "Kitty"], "hp": 200, "dmg": 0, "speed": 1.0, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "humanoid": true, "scale": 3.2, "wiki": "", "hostile": false},
	"keymaster": {"name": ["钥匙管理员", "The Keymaster"], "hp": 50, "dmg": 0, "speed": 1.4, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "humanoid": true, "scale": 1.0, "wiki": "", "hostile": false},
	"transporter": {"name": ["传送者", "Transporter"], "hp": 40, "dmg": 0, "speed": 1.5, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "humanoid": true, "scale": 1.0, "wiki": "", "hostile": false},
	"anithika": {"name": ["阿尼西卡", "Anithika"], "hp": 45, "dmg": 18, "speed": 2.6, "aggro": 16,
		"attack_r": 1.6, "behavior": "chase", "humanoid": true, "scale": 1.1, "wiki": "", "hostile": true},
	"wrangler": {"name": ["牧手", "Wrangler"], "hp": 35, "dmg": 14, "speed": 3.0, "aggro": 16,
		"attack_r": 1.5, "behavior": "chase", "humanoid": true, "scale": 1.0, "wiki": "", "hostile": true},
	"arachnid": {"name": ["蛛形实体", "Arachnid"], "hp": 25, "dmg": 12, "speed": 3.2, "aggro": 12,
		"attack_r": 1.3, "behavior": "chase", "quad": true, "scale": 0.8, "wiki": "", "hostile": true},
	"evolved_faceling": {"name": ["进化无面灵", "Evolved Faceling"], "hp": 45, "dmg": 15, "speed": 2.4, "aggro": 14,
		"attack_r": 1.7, "behavior": "chase", "humanoid": true, "scale": 1.1, "wiki": "", "hostile": true},
	"balloon": {"name": ["食肉气球", "Carnivorous Balloon"], "hp": 10, "dmg": 8, "speed": 1.6, "aggro": 10,
		"attack_r": 1.5, "behavior": "drift", "flying": true, "scale": 0.8, "wiki": "", "hostile": true},
	"tiny": {"name": ["小不点", "Tiny"], "hp": 20, "dmg": 6, "speed": 2.2, "aggro": 8,
		"attack_r": 1.2, "behavior": "chase", "humanoid": true, "scale": 0.7, "wiki": "", "hostile": true},
	"blanche": {"name": ["布兰奇", "Blanche"], "hp": 500, "dmg": 0, "speed": 1.2, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "humanoid": true, "scale": 1.0, "wiki": "", "hostile": false},
}

var trade_key := ""

static func get_def(kind2: String) -> Dictionary:
	# 兼容旧存档/旧调用：流浪者商人现在就是人类，不再单开种类；hound 映射至 dog (猎犬)
	var k := "human" if kind2 == "npc_wanderer" else ("dog" if kind2 == "hound" else kind2)
	return ENTITY_DEFS.get(k, {})

static func e_name(kind2: String) -> String:
	var d := get_def(kind2)
	if d.is_empty():
		return kind2
	var n: Array = d.get("name", [kind2, kind2])
	return n[0] if L.current == "zh" else n[1]

## 全部实体种类（给 /summon 补全用）
static func all_kinds() -> Array:
	var out: Array = ENTITY_DEFS.keys()
	out.sort()
	return out

func setup(kind2: String, level_def: Dictionary) -> void:
	var k := "human" if kind2 == "npc_wanderer" else ("dog" if kind2 == "hound" else kind2)
	kind = k
	# 复制一份：def 是共享常量，改它会影响同类的所有实例
	def = get_def(k).duplicate(true)
	# 死亡飞蛾：只有雌蛾会攻击（晓艾尔杜/弹字典读者和官方描述一致）
	if k == "deathmoth":
		moth_female = randf() < 0.5
	hp = float(def.get("hp", 20))
	if k == "partygoer":
		var ah := float(def.get("arm_hp", 30.0))
		_pg_arm_hp = [ah, ah]
	trade_key = str(def.get("trades", ""))
	collision_layer = Geom.LAYER_ENTITY
	collision_mask = 0 if kind == "lightguide" else Geom.LAYER_WORLD
	add_to_group("entities")
	if (def.get("hostile", false) or kind in ["human", "luckycrane", "deathrat", "faceling"]) and not def.get("invulnerable", false):
		add_to_group("damageable")
	_build_root()
	# 外观
	# 先试**用户提供的专用模型**（如果有），它比任何程序化外观都贴切。
	# 注意：幽灵类（笑魇）原本用 _ghost_tex(randi()) 每只随机贴图；
	# 用户给了 "smiley" 模型后优先用它 —— 真模型 > 随机程序化贴图。
	var used_user_model := false
	if USER_MODEL.has(kind2) and not has_meta("bake_force_code"):
		var un := str(USER_MODEL[kind2])
		if ModelsDB.has(un):
			var r0: Dictionary = ModelsDB.spawn(un)
			var n0 = r0.get("node")
			if n0 != null:
				var nn := n0 as Node3D
				# 这些模型不是按"米"导出的，尺寸差异很大，按表归一
				var usc := float(USER_MODEL_SCALE.get(un, 1.0))
				nn.scale = Vector3(usc, usc, usc)
				body_root.add_child(nn)
				used_user_model = true
				# 无面灵的原模型是裸体低模，站在走廊里像服装店的假人模特。
				# 按身体部位重新分面上色，穿成一身洗旧的工装；脸仍然是空的（设定如此）。
				if k == "faceling":
					var mm := _first_mesh(nn)
					if mm != null:
						CharacterLook.dress(mm)
				# 记录视觉来源，方便自检/排查（别靠网格数猜）
				set_meta("visual_source", "user:" + un)
	if not used_user_model:
		if kind == "party_host":
			_build_party_host()
		elif kind == "mangled":
			_build_mangled()
		elif kind == "lightguide":
			_build_lightguide()
		elif kind == "burster":
			_build_burster()
		elif kind == "deathrat":
			var is_hairless: bool = str(level_def.get("id", "")) == "L2"
			_build_deathrat(is_hairless)
		elif kind == "luckycrane":
			_build_luckycrane()
		elif def.get("ghost", false):
			_build_ghost()
		elif def.get("humanoid", false) or def.get("party", false):
			_build_humanoid()
		elif def.get("bird", false):
			_build_bird()
		elif def.get("quad", false):
			_build_quad()
		elif def.get("flying", false):
			_build_moth()
		elif def.get("toon", false):
			_build_toon()
	# 体型
	#
	# 注意是**相乘**不是赋值：Kenney 角色那条路会把 body_root 直接替换成模型节点
	# （模型自己带了归一缩放），赋值的会把它冲掉 —— 实测表现就是"改了系数没反应，
	# 一直停在 2.70 米"。相乘则能让模型缩放和 def 体型叠加。
	var s := float(def.get("scale", 1.0))
	body_root.scale = body_root.scale * Vector3(s, s, s)
	# 模型挂到 body_root 之后，递归查找 AnimationPlayer 并初始化动画
	anim_player = _find_anim_player(body_root)
	if anim_player != null:
		_anim_idle = _pick_anim("idle")
		_anim_walk = _pick_anim("walk")
		_anim_run = _pick_anim("run")
		_update_anim()
	# 碰撞
	var cs := CollisionShape3D.new()
	if kind == "party_host":
		# 贴墙的团块：用一颗球就够了，球体不怕天花板翻转。
		# 半径必须小于贴附间距 0.78，否则球会插进墙里，物理引擎把整只往外推，
		# 表现就是明明贴在墙上却浮空 0.2 米。
		var hs := SphereShape3D.new()
		hs.radius = 0.72
		cs.shape = hs
	else:
		var cap := CapsuleShape3D.new()
		if kind == "luckycrane":
			cap.radius = 0.25
			cap.height = 0.5
			cs.position = Vector3(0, 0.25, 0)
		else:
			cap.radius = 0.35 * s
			cap.height = 1.5 * s
			cs.position = Vector3(0, 0.85 * s, 0)
		cs.shape = cap
	add_child(cs)
	# 首次发声错开，避免一次刷一群实体时所有 3D 播放器同时开火
	_growl_cd = randf_range(2.0, 7.0)
	# 昼夜：仅夜间
	if def.get("night_only", false) and level_def.get("dnight", false):
		visible = false
	else:
		visible = true

## 让某个普通人变成能交易的流浪者——不是单独的种类，Wiki 里就是人类（Entity 1）
func set_trader(key: String) -> void:
	if key == "":
		return
	trade_key = key
	def["trader"] = true

func _ready() -> void:
	# 派对之主：进树之后才做射线，生成时关卡几何已经在了。
	# 它不会移动，贴到哪面墙就一辈子待在哪面墙。
	if kind == "party_host":
		_snap_to_surface()

func _build_root() -> void:
	body_root = Node3D.new()
	add_child(body_root)

func _ghost_tex(seed2: int, base: Color) -> ImageTexture:
	var px := 64
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = seed2
	noise.frequency = 5.0 / px * 8.0
	for y in range(px):
		for x in range(px):
			var dx := (x - px/2.0) / (px/2.0)
			var dy := (y - px/2.0) / (px/2.0)
			var r := sqrt(dx*dx + dy*dy)
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf((0.95 - r) * (0.55 + 0.75 * n), 0.0, 1.0)
			var c := base * (0.6 + 0.7 * n)
			c.a = a
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

func _build_ghost() -> void:
	var base := Color(0.06, 0.06, 0.08)
	if kind == "thing7": base = Color(0.05, 0.10, 0.12)
	var spr := Sprite3D.new()
	spr.texture = _ghost_tex(randi(), base)
	spr.position = Vector3(0, 1.2, 0)
	spr.pixel_size = 0.02
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = false
	spr.double_sided = true
	body_root.add_child(spr)
	# 眼睛
	var eye_mat := StandardMaterial3D.new()
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1, 1, 0.95)
	eye_mat.emission_energy_multiplier = 2.5
	eye_mat.albedo_color = Color(0, 0, 0)
	for sx in [-0.22, 0.22]:
		var e := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.10, 0.14)
		e.mesh = q
		e.material_override = eye_mat
		e.position = Vector3(sx, 1.75, -0.3)
		body_root.add_child(e)
	if kind == "smiler":
		# 咧嘴：一条弯曲白弧
		var grin := MeshInstance3D.new()
		var q2 := QuadMesh.new()
		q2.size = Vector2(0.62, 0.10)
		grin.mesh = q2
		var gm := StandardMaterial3D.new()
		gm.emission_enabled = true
		gm.emission = Color(1, 1, 0.9)
		gm.emission_energy_multiplier = 2.2
		grin.material_override = gm
		grin.position = Vector3(0, 1.35, -0.3)
		grin.rotation_degrees.z = 0
		body_root.add_child(grin)

## 用户提供的专用模型（assets/models/imported/user/）。
## 这些是"就是这个实体本人"的模型。
const USER_MODEL := {
	"partygoer": "user_partygoer",
	"smiler": "user_smiley",
	"skinstealer": "user_skinstealer",
	"faceling": "user_faceling",
	"wretch": "user_wretch",
	"dog": "user_dog",
	"bone_thief": "user_bone_thief",
	# 基地 NPC（M.E.G. 前哨的商人/流浪者）：不再用程序化方块人。
	# kind2 是 setup() 的原始参数，所以 npc_wanderer 也要单独映射一次。
	"human": "user_human",
	"npc_wanderer": "user_human",
}

## 用户模型的缩放修正。
##
## **这些系数是实测反推的**，不是拍脑袋：先按 1.0 跑一遍，用 tools/diag_entities.gd
## 量出每个模型的实际高度，再按"目标高度 / 实测高度"算出系数。
## 教训：之前是按 AABB 的 x 尺寸估的，结果剥皮者高了 4.78 米、派对客只有 1.24 米。
const USER_MODEL_SCALE := {
	"user_partygoer": 1.16,      # -> 约 2.0 米
	"user_smiley": 0.62,         # -> 约 1.8 米（飘着的脸）
	"user_skinstealer": 0.16,    # -> 约 2.2 米
	# 以下 4 个由 tools/diag_user_model_heights.gd 实测反推（2026-10-22）：
	#   实测高度 → 目标高度 → 系数
	"user_faceling": 1.039,      # 1.83m -> 1.9m
	"user_wretch": 0.221,        # 8.15m -> 1.8m（Quaternius 僵尸导出尺度偏大）
	"user_dog": 0.336,           # 2.68m -> 0.9m（四足犬，按肩高量）
	"user_bone_thief": 0.574,    # 4.53m -> 2.6m（MushroomKing 原始偏大）
	# Blender 导出前已归一化：1.78m、脚底 y=0、面朝 -Z，系数保持 1.0。
	"user_human": 1.0,
}

## 人形的视觉原型做成了场景（可视化编辑）：scenes/entities/<kind>.tscn。
## 里面只有 **视觉子树**（躯干/头/四肢的网格与材质），碰撞体和行为仍在代码里。
##
## 优先级：用户模型 > 预制写实场景 > 代码程序化人形。彻底不使用低模方块人。
## 模型里第一个蒙皮网格。改材质、重新分面都作用在它上面。
static func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var r := _first_mesh(c)
		if r != null:
			return r
	return null

static func _humanoid_scene_path(kind2: String) -> String:
	match kind2:
		"faceling", "partygoer", "skinstealer", "wretch":
			return "res://scenes/entities/" + kind2 + ".tscn"
	return ""

func _build_humanoid() -> void:
	# 1) 场景优先：有预制场景就把整个 body_root 换成它的实例。
	# 直接替换根节点（而不是把子节点一个个搬过来）—— 搬的话实例化场景的
	# 子节点还带着原场景的 owner，会报 "owner inconsistent" 警告。
	# `bake_force_code` 是给烘焙器用的：它要从代码生成的结果里打包出场景，
	# 如果这里又去加载那个场景，就会形成自引用（Godot 会报 circular reference）。
	var sp := _humanoid_scene_path(kind)
	if sp != "" and ResourceLoader.exists(sp) and not has_meta("bake_force_code"):
		var inst = (load(sp) as PackedScene).instantiate()
		if inst is Node3D:
			var old := body_root
			body_root = inst as Node3D
			add_child(body_root)
			if old != null and is_instance_valid(old):
				old.free()
			return
		if inst != null:
			inst.free()
	# ---- 回退：代码生成（与场景内容一致）----
	var is_party: bool = def.get("party", false)
	var is_stealer := kind == "skinstealer"
	var skin := Color(0.75, 0.62, 0.5)
	var shirt := Color(0.3, 0.35, 0.4)
	if kind == "human":
		var h_shirts: Array = [
			Color(0.28, 0.42, 0.58),
			Color(0.55, 0.28, 0.25),
			Color(0.35, 0.45, 0.32),
			Color(0.50, 0.45, 0.38),
			Color(0.32, 0.32, 0.35)
		]
		shirt = h_shirts[randi() % h_shirts.size()]
	if is_party:
		skin = Color(0.9, 0.8, 0.3)
		shirt = Color(0.9, 0.8, 0.3)
	if kind == "faceling":
		shirt = Color(0.4, 0.42, 0.45)
	if kind == "wretch":
		skin = Color(0.55, 0.5, 0.35)
		shirt = Color(0.25, 0.2, 0.18)
	if is_stealer:
		skin = Color(0.8, 0.7, 0.6)
	var bm := Geom.plain_material("hskin:" + kind + str(randi() % 4), skin, 0.95)
	var sm2 := Geom.plain_material("hshirt:" + kind + str(randi() % 4), shirt, 0.95)
	# 身体 (躯干)
	var torso := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.42, 0.75, 0.25)
	torso.mesh = box
	torso.material_override = sm2
	torso.position = Vector3(0, 1.15, 0)
	body_root.add_child(torso)
	# 头
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.22
	head.mesh = sph
	head.material_override = bm
	head.position = Vector3(0, 1.68, 0)
	body_root.add_child(head)
	# 手臂
	var arm_l := MeshInstance3D.new()
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(0.12, 0.7, 0.12)
	arm_l.mesh = arm_mesh
	arm_l.material_override = sm2
	arm_l.position = Vector3(0.28, 1.15, 0)
	body_root.add_child(arm_l)
	var arm_r := MeshInstance3D.new()
	arm_r.mesh = arm_mesh
	arm_r.material_override = sm2
	arm_r.position = Vector3(-0.28, 1.15, 0)
	body_root.add_child(arm_r)
	# 腿部
	var leg_l := MeshInstance3D.new()
	var leg_mesh := BoxMesh.new()
	leg_mesh.size = Vector3(0.16, 0.75, 0.16)
	leg_l.mesh = leg_mesh
	leg_l.material_override = bm
	leg_l.position = Vector3(0.12, 0.38, 0)
	body_root.add_child(leg_l)
	var leg_r := MeshInstance3D.new()
	leg_r.mesh = leg_mesh
	leg_r.material_override = bm
	leg_r.position = Vector3(-0.12, 0.38, 0)
	body_root.add_child(leg_r)
	
	# 商人与人类流浪者外观：大背包
	if def.get("trader", false) or kind == "human":
		var pack := MeshInstance3D.new()
		var pmesh := BoxMesh.new()
		pmesh.size = Vector3(0.48, 0.6, 0.35)
		pack.mesh = pmesh
		pack.material_override = Geom.plain_material("backpack", Color(0.35, 0.28, 0.18), 0.9)
		pack.position = Vector3(0, 1.2, 0.25)
		body_root.add_child(pack)
	if is_party:
		# 咧笑 + 气球
		var grin := MeshInstance3D.new()
		var q3 := QuadMesh.new()
		q3.size = Vector2(0.3, 0.07)
		grin.mesh = q3
		var gm2 := StandardMaterial3D.new()
		gm2.emission_enabled = true
		gm2.emission = Color(0.9, 0.2, 0.2)
		gm2.emission_energy_multiplier = 1.6
		grin.material_override = gm2
		grin.position = Vector3(0, 1.62, -0.21)
		body_root.add_child(grin)
		var bal := MeshInstance3D.new()
		var bsp := SphereMesh.new()
		bsp.radius = 0.18
		bal.mesh = bsp
		var cols := [Color(0.65, 0.28, 0.30), Color(0.30, 0.42, 0.58), Color(0.68, 0.58, 0.28)]
		bal.material_override = Geom.plain_material("balloon" + str(randi() % 99), cols[randi() % cols.size()], 0.85, 0.0)
		bal.position = Vector3(0.45, 1.9, 0)
		body_root.add_child(bal)

## 派对之主（Entity 167）：蛋糕与糖霜堆成的团块，正中一只人形眼睛。
## 原文说它完全不能移动，所以整只都是摆件；会动的只有眼皮、嘴和缎带。
## 坐标以团块中心为原点，贴墙时由 _snap_to_surface 摆到表面外 0.78 米。
func _build_party_host() -> void:
	var cake := Geom.plain_material("host_cake", Color(0.72, 0.53, 0.36), 0.95)
	var cake_dark := Geom.plain_material("host_cake_dark", Color(0.52, 0.36, 0.24), 0.95)
	var frosting := Geom.plain_material("host_frosting", Color(0.95, 0.86, 0.90), 0.7)
	var cream := Geom.plain_material("host_cream", Color(0.99, 0.95, 0.83), 0.8)
	var mouth_m := StandardMaterial3D.new()
	mouth_m.albedo_color = Color(0.09, 0.03, 0.04)
	mouth_m.roughness = 0.9
	var tooth_m := Geom.plain_material("host_tooth", Color(0.98, 0.96, 0.86), 0.45, 0.15)
	var sclera := Geom.plain_material("host_sclera", Color(0.95, 0.93, 0.86), 0.35, 0.08)
	var iris := Geom.plain_material("host_iris", Color(0.24, 0.16, 0.10), 0.3)

	# 主体：压扁的球，宽约 2.5 米、厚约 1.5 米
	var core := MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 1.0
	core_mesh.height = 2.0
	core.mesh = core_mesh
	core.material_override = cake
	core.scale = Vector3(1.25, 1.0, 0.75)
	body_root.add_child(core)

	# 蛋糕块与糖霜团：把轮廓打乱，别是一颗光滑的球
	var lumps: Array = [
		[Vector3(-0.72, 0.55, 0.12), Vector3(0.55, 0.45, 0.5), cake_dark],
		[Vector3(0.78, 0.40, 0.05), Vector3(0.60, 0.50, 0.55), cake],
		[Vector3(-0.35, -0.62, 0.18), Vector3(0.75, 0.40, 0.55), cake_dark],
		[Vector3(0.45, -0.55, 0.10), Vector3(0.60, 0.42, 0.50), cake],
		[Vector3(0.0, 0.88, 0.0), Vector3(0.95, 0.35, 0.65), frosting],
		[Vector3(-0.55, 0.15, 0.50), Vector3(0.42, 0.55, 0.30), cream],
		[Vector3(0.62, 0.05, 0.42), Vector3(0.36, 0.62, 0.28), cream],
	]
	for l in lumps:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		mi.mesh = sm
		mi.material_override = l[2]
		mi.position = l[0]
		mi.scale = l[1]
		body_root.add_child(mi)

	# 糖霜滴落
	for i in range(7):
		var drip := MeshInstance3D.new()
		var dm := SphereMesh.new()
		dm.radius = 0.14
		dm.height = 0.28
		drip.mesh = dm
		drip.material_override = frosting if i % 2 == 0 else cream
		var a := TAU * float(i) / 7.0
		drip.position = Vector3(cos(a) * 0.95, 0.55 + sin(a * 2.0) * 0.12, 0.35 + sin(a) * 0.25)
		drip.scale = Vector3(1.0, 1.4, 1.0)
		body_root.add_child(drip)

	# 眼睛：深色眼眶 + 眼白 + 虹膜，平时被糖霜眼皮盖住
	var socket := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.34
	tor.outer_radius = 0.46
	tor.rings = 24
	tor.ring_segments = 10
	socket.mesh = tor
	socket.material_override = cake_dark
	socket.position = Vector3(0, 0.18, 0.70)
	body_root.add_child(socket)

	var eye := MeshInstance3D.new()
	var es := SphereMesh.new()
	es.radius = 0.34
	es.height = 0.68
	eye.mesh = es
	eye.material_override = sclera
	eye.position = Vector3(0, 0.18, 0.72)
	eye.scale = Vector3(1.0, 1.05, 0.55)
	body_root.add_child(eye)

	var pupil := MeshInstance3D.new()
	var ps := SphereMesh.new()
	ps.radius = 0.15
	ps.height = 0.30
	pupil.mesh = ps
	pupil.material_override = iris
	pupil.position = Vector3(0, 0.16, 0.90)
	pupil.scale = Vector3(1.0, 1.0, 0.4)
	body_root.add_child(pupil)

	_host_lid = Node3D.new()
	_host_lid.position = Vector3(0, 0.18, 0.76)
	body_root.add_child(_host_lid)
	var lid := MeshInstance3D.new()
	var ls := SphereMesh.new()
	ls.radius = 0.42
	ls.height = 0.84
	lid.mesh = ls
	lid.material_override = frosting
	lid.scale = Vector3(1.0, 1.0, 0.26)
	_host_lid.add_child(lid)

	# 嘴：眼睛下面一道横裂。张开时露出多颗细长的牙，形状像生日蜡烛。
	_host_mouth = Node3D.new()
	_host_mouth.position = Vector3(0, -0.36, 0.72)
	body_root.add_child(_host_mouth)
	var lip := MeshInstance3D.new()
	var mq := SphereMesh.new()
	mq.radius = 0.5
	mq.height = 1.0
	lip.mesh = mq
	lip.material_override = mouth_m
	lip.scale = Vector3(0.62, 0.30, 0.12)
	_host_mouth.add_child(lip)
	for i in range(9):
		var t := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.012
		cyl.bottom_radius = 0.055
		cyl.height = 0.26
		t.mesh = cyl
		t.material_override = tooth_m
		var u := (float(i) / 8.0) * 2.0 - 1.0
		t.position = Vector3(u * 0.42, 0.02 - absf(u) * 0.03, 0.07)
		t.rotation.z = -u * 0.5
		_host_mouth.add_child(t)

	# 缎带附肢：六条彩色细带，平时藏起来，进食时伸向猎物
	var ribbon_cols := [Color(0.95, 0.45, 0.62), Color(0.45, 0.78, 0.95), Color(0.98, 0.82, 0.38),
		Color(0.62, 0.90, 0.55), Color(0.80, 0.55, 0.95), Color(0.98, 0.62, 0.35)]
	_host_ribbons.clear()
	for i in range(ribbon_cols.size()):
		var r := Node3D.new()
		r.name = "Ribbon%d" % i
		body_root.add_child(r)
		var seg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.11, 1.0, 0.03)
		seg.mesh = bm
		seg.position = Vector3(0, 0.5, 0)
		seg.material_override = Geom.plain_material("host_ribbon%d" % i, ribbon_cols[i], 0.45, 0.25)
		r.add_child(seg)
		r.visible = false
		_host_ribbons.append(r)

	_apply_host_visuals()

## 把团块贴到最近的墙或天花板。位置定死，之后不再移动。
## 生成点通常在开阔地，射线找的是它旁边最近的表面。
func _snap_to_surface() -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var base := global_position + Vector3(0, 1.1, 0)
	var wall_n := Vector3.ZERO
	var wall_p := Vector3.ZERO
	var wall_d := 9.0
	var fallback_n := Vector3.ZERO
	var fallback_p := Vector3.ZERO
	var fallback_d := 9.0
	for i in range(12):
		var a := TAU * float(i) / 12.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		var q := PhysicsRayQueryParameters3D.create(base, base + dir * 9.0, Geom.LAYER_WORLD, [get_rid()])
		var h := space.intersect_ray(q)
		if h.is_empty():
			continue
		var d: float = base.distance_to(h["position"])
		var n := (h["normal"] as Vector3).normalized()
		if d < fallback_d:
			fallback_d = d
			fallback_n = n
			fallback_p = h["position"]
		# 贴得太近说明落点就在墙里或墙角，换个方向。少于 0.9 米会把团块
		# 整个埋进墙，玩家从外面看不见它。
		if d < 0.9:
			continue
		if d < wall_d:
			wall_d = d
			wall_n = n
			wall_p = h["position"]
	if wall_n == Vector3.ZERO and fallback_n != Vector3.ZERO:
		wall_n = fallback_n
		wall_p = fallback_p

	var up_q := PhysicsRayQueryParameters3D.create(base, base + Vector3(0, 3.0, 0), Geom.LAYER_WORLD, [get_rid()])
	var up_hit := space.intersect_ray(up_q)
	# 墙和顶都够得着时按坐标奇偶挑，免得每只都趴在墙上
	var prefer_ceiling := int(absf(global_position.x) + absf(global_position.z)) % 2 == 1
	if prefer_ceiling and not up_hit.is_empty():
		var cd: float = base.distance_to(up_hit["position"])
		if cd < 3.0:
			_host_on_ceiling = true
			global_position = (up_hit["position"] as Vector3) + Vector3.DOWN * 0.78
			_host_face = Vector3(sin(rotation.y), 0.0, cos(rotation.y))
			# 绕 X 转 90°，让正面（+Z）朝下
			body_root.rotation.x = PI * 0.5
			return

	if wall_n != Vector3.ZERO:
		_host_on_ceiling = false
		global_position = wall_p + wall_n * 0.78
		# 命中法线朝房间内侧（射线从房间里打出去），正面就朝它
		_host_face = wall_n
		rotation.y = atan2(_host_face.x, _host_face.z)
	else:
		# 九米内没有墙，只能悬在原地，至少别陷进地板
		global_position += Vector3(0, 0.9, 0)
		_host_face = Vector3(sin(rotation.y), 0.0, cos(rotation.y))

func _build_bird() -> void:
	var bm2 := Geom.plain_material("jerry", Color(0.22, 0.35, 0.52), 0.9)
	var bod := MeshInstance3D.new()
	var cap2 := CapsuleMesh.new()
	cap2.radius = 0.18
	cap2.height = 0.4
	bod.mesh = cap2
	bod.material_override = bm2
	bod.position = Vector3(0, 0.9, 0)
	bod.rotation_degrees.x = 30
	body_root.add_child(bod)
	var head2 := MeshInstance3D.new()
	var sph2 := SphereMesh.new()
	sph2.radius = 0.14
	head2.mesh = sph2
	head2.material_override = bm2
	head2.position = Vector3(0, 1.16, -0.1)
	body_root.add_child(head2)
	var beak := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.05
	cone.height = 0.16
	beak.mesh = cone
	beak.material_override = Geom.plain_material("beak", Color(0.60, 0.48, 0.32), 0.9)
	beak.position = Vector3(0, 1.14, -0.24)
	beak.rotation_degrees.x = 90
	body_root.add_child(beak)

func _build_quad() -> void:
	var bm3 := Geom.plain_material("hound", Color(0.35, 0.28, 0.2), 1.0)
	var bod2 := MeshInstance3D.new()
	var box2 := BoxMesh.new()
	box2.size = Vector3(0.45, 0.5, 1.1)
	bod2.mesh = box2
	bod2.material_override = bm3
	bod2.position = Vector3(0, 0.5, 0)
	body_root.add_child(bod2)
	var head3 := MeshInstance3D.new()
	var box3 := BoxMesh.new()
	box3.size = Vector3(0.3, 0.3, 0.4)
	head3.mesh = box3
	head3.material_override = bm3
	head3.position = Vector3(0, 0.75, -0.6)
	body_root.add_child(head3)
	var eye_m := StandardMaterial3D.new()
	eye_m.emission_enabled = true
	eye_m.emission = Color(1, 0.8, 0.4)
	eye_m.emission_energy_multiplier = 1.6
	for sx in [-0.08, 0.08]:
		var e := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.05, 0.05)
		e.mesh = q
		e.material_override = eye_m
		e.position = Vector3(sx, 0.8, -0.81)
		body_root.add_child(e)

func _build_moth() -> void:
	var bm4 := Geom.plain_material("moth", Color(0.5, 0.45, 0.4), 1.0)
	for i in range(3):
		var wing := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.3, 0.2)
		wing.mesh = q
		wing.material_override = bm4
		wing.position = Vector3(randf_range(-0.2, 0.2), 1.0 + randf_range(-0.1, 0.4), randf_range(-0.2, 0.2))
		body_root.add_child(wing)

func _build_toon() -> void:
	var bm5 := Geom.plain_material("toon" + str(randi() % 8), Color(0.12, 0.1, 0.09), 1.0)
	var bod3 := MeshInstance3D.new()
	var cap3 := CapsuleMesh.new()
	cap3.radius = 0.3
	cap3.height = 1.3
	bod3.mesh = cap3
	bod3.material_override = bm5
	bod3.position = Vector3(0, 0.85, 0)
	body_root.add_child(bod3)
	var eye_m2 := StandardMaterial3D.new()
	eye_m2.emission_enabled = true
	eye_m2.emission = Color(1, 1, 1)
	eye_m2.emission_energy_multiplier = 3.0
	for sx in [-0.12, 0.12]:
		var e := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.12)
		e.mesh = q
		e.material_override = eye_m2
		e.position = Vector3(sx, 1.4, -0.3)
		body_root.add_child(e)

func _build_lightguide() -> void:
	var sphere := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	sphere.mesh = sm
	var mat_lg := StandardMaterial3D.new()
	mat_lg.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_lg.albedo_color = Color(0.4, 0.95, 1.0)
	sphere.material_override = mat_lg
	sphere.position = Vector3(0, 1.0, 0)
	body_root.add_child(sphere)
	_lightguide_mesh = sphere

	var light := OmniLight3D.new()
	light.light_energy = 0.6
	light.omni_range = 6.0
	light.light_color = Color(0.4, 0.95, 1.0)
	light.position = Vector3(0, 1.0, 0)
	body_root.add_child(light)
	_lightguide_light = light

func _build_burster() -> void:
	var skin_m := Geom.plain_material("burster_skin", Color(0.45, 0.42, 0.38), 0.9)
	# 躯干 (压低俯卧)
	var torso := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.46, 0.36, 0.85)
	torso.mesh = tb
	torso.material_override = skin_m
	torso.position = Vector3(0, 0.42, 0)
	body_root.add_child(torso)

	# 头
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.18
	hs.height = 0.34
	head.mesh = hs
	head.material_override = skin_m
	head.position = Vector3(0, 0.46, 0.52)
	body_root.add_child(head)

	# 前肢 (类人手臂趴地)
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(0.11, 0.45, 0.11)
	for sx in [-0.22, 0.22]:
		var arm := MeshInstance3D.new()
		arm.mesh = arm_mesh
		arm.material_override = skin_m
		arm.position = Vector3(sx, 0.22, 0.32)
		body_root.add_child(arm)

	# 后肢 (类犬后腿)
	var leg_mesh := BoxMesh.new()
	leg_mesh.size = Vector3(0.12, 0.42, 0.14)
	for sx in [-0.22, 0.22]:
		var leg := MeshInstance3D.new()
		leg.mesh = leg_mesh
		leg.material_override = skin_m
		leg.position = Vector3(sx, 0.24, -0.32)
		leg.rotation.x = -0.3
		body_root.add_child(leg)

	# 背上胼胝/脓包 (6 个)
	_burster_pustules.clear()
	var pustule_mat := StandardMaterial3D.new()
	pustule_mat.albedo_color = Color(0.68, 0.58, 0.16)
	pustule_mat.emission_enabled = true
	pustule_mat.emission = Color(0.72, 0.56, 0.1)
	pustule_mat.emission_energy_multiplier = 1.0

	var offsets := [
		Vector3(0.0, 0.62, 0.2),
		Vector3(-0.12, 0.63, 0.05),
		Vector3(0.11, 0.64, 0.08),
		Vector3(-0.06, 0.62, -0.12),
		Vector3(0.09, 0.63, -0.16),
		Vector3(-0.08, 0.60, -0.30),
	]
	for off in offsets:
		var p_mesh := MeshInstance3D.new()
		var ps := SphereMesh.new()
		var r := randf_range(0.06, 0.11)
		ps.radius = r
		ps.height = r * 1.8
		p_mesh.mesh = ps
		p_mesh.material_override = pustule_mat
		p_mesh.position = off
		body_root.add_child(p_mesh)
		_burster_pustules.append(p_mesh)

func _build_deathrat(is_hairless: bool) -> void:
	_swarm_rats.clear()
	var count := randi_range(4, 7)
	var rat_col: Color = Color(0.86, 0.66, 0.62) if is_hairless else Color(0.24, 0.21, 0.19)
	var rat_mat := Geom.plain_material("deathrat_" + ("naked" if is_hairless else "fur"), rat_col, 0.5 if is_hairless else 0.95)

	var bod_m := CapsuleMesh.new()
	bod_m.radius = 0.11
	bod_m.height = 0.32
	var head_m := SphereMesh.new()
	head_m.radius = 0.07
	head_m.height = 0.14
	var tail_m := CylinderMesh.new()
	tail_m.top_radius = 0.01
	tail_m.bottom_radius = 0.02
	tail_m.height = 0.22

	for i in range(count):
		var rat := Node3D.new()
		rat.position = Vector3(randf_range(-0.55, 0.55), 0, randf_range(-0.55, 0.55))

		var bod := MeshInstance3D.new()
		bod.mesh = bod_m
		bod.material_override = rat_mat
		bod.position = Vector3(0, 0.11, 0)
		bod.rotation.x = PI * 0.5
		rat.add_child(bod)

		var hd := MeshInstance3D.new()
		hd.mesh = head_m
		hd.material_override = rat_mat
		hd.position = Vector3(0, 0.10, 0.18)
		rat.add_child(hd)

		var tl := MeshInstance3D.new()
		tl.mesh = tail_m
		tl.material_override = rat_mat
		tl.position = Vector3(0, 0.08, -0.22)
		tl.rotation.x = -PI * 0.4
		rat.add_child(tl)

		body_root.add_child(rat)
		_swarm_rats.append(rat)

func _build_luckycrane() -> void:
	var cols := [
		Color(0.96, 0.96, 0.96),
		Color(0.98, 0.72, 0.76),
		Color(0.68, 0.85, 0.98),
		Color(0.98, 0.88, 0.52),
		Color(0.72, 0.95, 0.80),
		Color(0.85, 0.75, 0.95),
		Color(0.95, 0.42, 0.42)
	]
	var c: Color = cols[randi() % cols.size()]
	var mat_crane := Geom.plain_material("crane_mat" + str(randi() % 80), c, 0.92)

	# 身体 (菱形块)
	var body_m := MeshInstance3D.new()
	var b_box := BoxMesh.new()
	b_box.size = Vector3(0.26, 0.12, 0.26)
	body_m.mesh = b_box
	body_m.material_override = mat_crane
	body_m.position = Vector3(0, 0.6, 0)
	body_m.rotation.y = PI * 0.25
	body_root.add_child(body_m)

	# 尾羽
	var tail := MeshInstance3D.new()
	var t_box := BoxMesh.new()
	t_box.size = Vector3(0.04, 0.02, 0.26)
	tail.mesh = t_box
	tail.material_override = mat_crane
	tail.position = Vector3(0, 0.7, -0.20)
	tail.rotation.x = -0.55
	body_root.add_child(tail)

	# 脖子
	var neck := MeshInstance3D.new()
	var n_box := BoxMesh.new()
	n_box.size = Vector3(0.04, 0.02, 0.30)
	neck.mesh = n_box
	neck.material_override = mat_crane
	neck.position = Vector3(0, 0.72, 0.20)
	neck.rotation.x = 0.65
	body_root.add_child(neck)

	# 头部/鸟喙 (从脖子前端折下)
	var head_c := MeshInstance3D.new()
	var h_box := BoxMesh.new()
	h_box.size = Vector3(0.035, 0.02, 0.09)
	head_c.mesh = h_box
	head_c.material_override = mat_crane
	head_c.position = Vector3(0, 0.84, 0.32)
	head_c.rotation.x = -0.7
	body_root.add_child(head_c)

	# 左翼
	_crane_wing_l = Node3D.new()
	_crane_wing_l.position = Vector3(0.12, 0.62, 0)
	var wl_mesh := MeshInstance3D.new()
	var wl_box := BoxMesh.new()
	wl_box.size = Vector3(0.36, 0.015, 0.22)
	wl_mesh.mesh = wl_box
	wl_mesh.material_override = mat_crane
	wl_mesh.position = Vector3(0.18, 0, 0)
	_crane_wing_l.add_child(wl_mesh)
	body_root.add_child(_crane_wing_l)

	# 右翼
	_crane_wing_r = Node3D.new()
	_crane_wing_r.position = Vector3(-0.12, 0.62, 0)
	var wr_mesh := MeshInstance3D.new()
	var wr_box := BoxMesh.new()
	wr_box.size = Vector3(0.36, 0.015, 0.22)
	wr_mesh.mesh = wr_box
	wr_mesh.material_override = mat_crane
	wr_mesh.position = Vector3(-0.18, 0, 0)
	_crane_wing_r.add_child(wr_mesh)
	body_root.add_child(_crane_wing_r)

func _build_mangled() -> void:
	# Entity 63: The Mangled (残缺者) - 庞大、扭曲、类似蜘蛛长肢的人形怪物
	var skin_m := Geom.plain_material("mangled_skin", Color(0.26, 0.23, 0.25), 0.88)
	var eye_m := StandardMaterial3D.new()
	eye_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_m.albedo_color = Color(0.95, 0.20, 0.20)

	# 1. 扭曲中央躯干 (Torso)
	var torso := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.65, 1.3, 0.55)
	torso.mesh = tb
	torso.material_override = skin_m
	torso.position = Vector3(0, 1.8, 0)
	body_root.add_child(torso)

	# 2. 诡异人首 (Humanoid Head)
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.24
	hs.height = 0.48
	head.mesh = hs
	head.material_override = skin_m
	head.position = Vector3(0, 2.7, 0.1)
	body_root.add_child(head)

	# 凹陷血红双目
	var eye_l := MeshInstance3D.new()
	var em := BoxMesh.new()
	em.size = Vector3(0.06, 0.06, 0.04)
	eye_l.mesh = em
	eye_l.material_override = eye_m
	eye_l.position = Vector3(-0.11, 2.75, 0.32)
	body_root.add_child(eye_l)

	var eye_r := MeshInstance3D.new()
	eye_r.mesh = em
	eye_r.material_override = eye_m
	eye_r.position = Vector3(0.11, 2.75, 0.32)
	body_root.add_child(eye_r)

	# 3. 六根弯折蛛形长肢 (Spider-like Limbs)
	for i in range(6):
		var side := -1.0 if (i % 2 == 0) else 1.0
		var row := int(i / 2)
		var z_off := -0.25 + float(row) * 0.25
		var hip_pos := Vector3(side * 0.35, 1.6 + float(row) * 0.2, z_off)

		var leg_root := Node3D.new()
		leg_root.name = "Limb_%d" % i
		leg_root.position = hip_pos
		body_root.add_child(leg_root)

		# 大腿向上外侧伸展
		var thigh := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.11, 1.4, 0.11)
		thigh.mesh = tm
		thigh.material_override = skin_m
		thigh.position = Vector3(side * 0.55, 0.6, 0)
		thigh.rotation.z = -side * 0.65
		leg_root.add_child(thigh)

		# 小腿向下触地
		var shin := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.08, 2.0, 0.08)
		shin.mesh = sm
		shin.material_override = skin_m
		shin.position = Vector3(side * 1.1, -0.6, 0)
		shin.rotation.z = side * 0.25
		leg_root.add_child(shin)

## 递归查找 AnimationPlayer
func _find_anim_player(n: Node) -> AnimationPlayer:
	if n == null:
		return null
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var r := _find_anim_player(c)
		if r != null:
			return r
	return null

## 从 AnimationPlayer 的动画列表中按关键词挑动画并设置循环
@warning_ignore("shadowed_variable")
func _pick_anim(kind: String) -> String:
	if anim_player == null or not is_instance_valid(anim_player):
		return ""
	var anims := anim_player.get_animation_list()
	if anims.is_empty():
		return ""
	var k := kind.to_lower()
	var picked := ""
	if k in ["idle", "stand", "站立"]:
		# 站立：优先 "idle"（但别选到 "idle_talking"/"idle_hitreact" 这类，先精确匹配结尾是 idle 的，退而求其次再包含）
		# ① 精确匹配以 idle 结尾的（如 Rig|Idle, Zombie|ZombieIdle, AnimalArmature|Idle）
		for a in anims:
			var l := a.to_lower()
			if l.ends_with("idle"):
				if not ("crouch" in l or "sitting" in l or "talking" in l or "hitreact" in l or "sword" in l or "pistol" in l or "spell" in l or "swim" in l):
					picked = a
					break
		# ② 若过滤太严格没挑到，再匹配任意以 idle 结尾的
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if l.ends_with("idle"):
					picked = a
					break
		# ③ 退而求其次，包含 idle 的
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "idle" in l and not ("hitreact" in l or "talking" in l):
					picked = a
					break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "idle" in l:
					picked = a
					break
	elif k in ["walk", "行走"]:
		# 行走：优先 "walk"，其次 "jog_fwd"，其次 "gallop"
		for a in anims:
			var l := a.to_lower()
			if "walk" in l:
				picked = a
				break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "jog_fwd" in l:
					picked = a
					break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "gallop" in l:
					picked = a
					break
	elif k in ["run", "奔跑"]:
		# 奔跑：优先 "run"，其次 "sprint"，其次 "gallop"
		for a in anims:
			var l := a.to_lower()
			if "run" in l:
				picked = a
				break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "sprint" in l:
					picked = a
					break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "gallop" in l:
					picked = a
					break

	if picked != "":
		var anim: Animation = anim_player.get_animation(picked)
		if anim != null:
			anim.loop_mode = Animation.LOOP_LINEAR
	return picked

## 根据实体当前移动速度更新并播放动画
func _update_anim() -> void:
	if anim_player == null or not is_instance_valid(anim_player):
		return
	if _anim_idle == "" and _anim_walk == "" and _anim_run == "":
		_anim_idle = _pick_anim("idle")
		_anim_walk = _pick_anim("walk")
		_anim_run = _pick_anim("run")

	var speed := float(def.get("speed", 1.5)) * speed_mult
	var cur_speed := Vector2(velocity.x, velocity.z).length()
	var target_anim := ""
	if speed > 0.0 and cur_speed > speed * 0.55:
		target_anim = _anim_run if _anim_run != "" else (_anim_walk if _anim_walk != "" else _anim_idle)
	elif speed > 0.0 and cur_speed > speed * 0.15:
		target_anim = _anim_walk if _anim_walk != "" else _anim_idle
	else:
		target_anim = _anim_idle

	if target_anim == "":
		return
	if target_anim != current_anim:
		current_anim = target_anim
		anim_player.play(target_anim)

# ---- 行为 ----

func _physics_process(delta: float) -> void:
	if Net.connected and not Net.is_server:
		return  # 客户端镜像只做插值（net_apply）
	# 派对客尸体：不追人不受击，只等火化或 30 秒后再生
	if _pg_corpse:
		_pg_corpse_tick(delta)
		return
	if dead:
		return
	life += delta
	attack_cd = maxf(0.0, attack_cd - delta)
	touch_cd = maxf(0.0, touch_cd - delta)
	_lure_msg_cd = maxf(0.0, _lure_msg_cd - delta)

	# 和平难度：不追不咬
	var hostile: bool = def.get("hostile", false) and Game.difficulty != "peaceful"
	if kind == "faceling" and provoked:
		hostile = true
	# 发声：敌对时叫得勤，非敌对偶尔出声。离玩家 40m 以外不发声，
	# 省下 3D 播放器给近处的脚步与门。
	if not dead and has_voice():
		_growl_cd -= delta
		if _growl_cd <= 0.0:
			_growl_cd = _voice_interval(hostile)
			var vp := _nearest_player()
			if vp != null and global_position.distance_to(vp.global_position) <= 40.0:
				_play_entity_growl(-3.0 if hostile else -12.0, 1.0)

	var p := _nearest_player()
	var behavior := str(def.get("behavior", "passive"))
	var speed := float(def.get("speed", 1.5)) * speed_mult

	# 夜晚限制
	if def.get("night_only", false):
		var lvl = get_tree().get_first_node_in_group("level")
		var night := bool(lvl.get_meta("is_night", false)) if lvl else true
		visible = night and not dead
		if not night:
			return

	match behavior:
		"guide":
			_tick_lightguide(delta, p, speed)
		"burster":
			_tick_burster(delta, p, speed, hostile)
		"swarm":
			_tick_deathrat(delta, p, speed)
		"crane":
			_tick_luckycrane(delta, p, speed)
		"wanderer":
			_tick_human(delta, p, speed)
		"passive", "npc", "faceling":
			_wander(delta, speed)
			if behavior == "faceling" and hostile and p and _dist(p) < float(def.get("aggro", 10)):
				_chase_player(p, speed)
				_try_attack(p)
		"smiler":
			# Entity 3 笑魇，按 Wikidot 原文实现：
			#   被光吸引，会追任何带光的东西（丢出去的灯最优先）；
			#   保命法则「保持对视，慢慢后退」——玩家视线正对它（夹角 25° 内、
			#   距离 12 米内）时，它把速度降到 30% 并逐渐后退；
			#   只有玩家背对它、跑动、或触发 loud 标记（近战命中/爆炸迸溅，
			#   本工程没有枪械）时，才加速到 1.6 倍扑上来；
			#   直视侵蚀理智没有原文依据，已删。
			#   手电直照脸累计 3 秒逼它退开 5 米；
			#   驱笑剂（Object 3）让它消失 60 秒（见 _repel）；
			#   杏仁水炸弹对它无效（见 splash_almond）。
			if _smiler_vanish > 0.0:
				# 驱笑剂生效中：隐身定住，60 秒后现身
				_smiler_vanish -= delta
				_stand_still()
				velocity.y = 0.0
				visible = false
				if _smiler_vanish <= 0.0:
					visible = true
			elif p and hostile:
				var d := _dist(p)
				# 玩家朝向：水平面上「玩家前方」与「玩家→笑魇」的点积
				var pf := -p.global_transform.basis.z
				pf.y = 0.0
				var to_e := global_position - p.global_position
				to_e.y = 0.0
				var facing := 0.0
				if to_e.length_squared() > 0.0001 and pf.length_squared() > 0.0001:
					facing = pf.normalized().dot(to_e.normalized())
				var staring := facing > 0.906 and d < 12.0    # 视线夹角 25° 内
				var back_turned := facing < -0.34             # 背对：夹角超过 110°
				var spd2 = p.get("speed2d")
				var running: bool = spd2 != null and float(spd2) > 4.0   # 走 3.4 / 跑 5.6，>4 算在跑
				var loud: bool = p.has_meta("loud_until") and Time.get_ticks_msec() < int(p.get_meta("loud_until"))
				var player_lit := bool(p.get_meta("flash_on", false))
				# 强光直照：手电亮着且正对它脸，累计 3 秒 → 退开 5 米
				if player_lit and staring:
					_smiler_lit += delta
					if _smiler_lit >= 3.0:
						_smiler_lit = 0.0
						_smiler_retreat = 5.0
						Game.msg(L.t("smiler_beam"), Color(0.75, 0.85, 1.0))
				else:
					_smiler_lit = maxf(0.0, _smiler_lit - delta * 2.0)
				if back_turned or running or loud:
					# 逃跑或巨响：加速扑击
					_chase_player(p, speed * 1.6)
					_try_attack(p)
				elif _smiler_retreat > 0.0:
					# 被强光逼退：全速后退，退够 5 米为止
					var away := to_e.normalized()
					velocity.x = away.x * speed
					velocity.z = away.z * speed
					rotation.y = lerp_angle(rotation.y, atan2(-away.x, -away.z), 0.1)
					_smiler_retreat -= speed * delta
				elif staring:
					# 保持对视：降到 30% 速度，慢慢向后退
					var back := to_e.normalized()
					velocity.x = back.x * speed * 0.3
					velocity.z = back.z * speed * 0.3
					rotation.y = lerp_angle(rotation.y, atan2(-back.x, -back.z), 0.1)
				else:
					# 没被盯着：被光吸引凑近，黑了就躲回暗处
					var lure_node = _nearest_lit_drop(20.0)
					if lure_node != null and global_position.distance_to(lure_node.global_position) > 1.6:
						_chase_player(lure_node, speed * 1.05)
					elif player_lit and d < 13.0:
						_chase_player(p, speed * 0.8)
					elif _is_lit_here():
						_move_to_dark(delta, speed)
					else:
						_hide_in_dark(delta)
			else:
				visible = _smiler_vanish <= 0.0
				_wander(delta, speed * 0.4)
		"angel":
			# 暗行者：你看它它不动；你移开视线它接近
			if p and hostile:
				var d := _dist(p)
				if p.is_looking_at(global_position, 0.55) and d < 14.0:
					_stand_still()
				elif d < float(def.get("aggro", 20)):
					_chase_player(p, speed)
					_try_attack(p)
			else:
				_wander(delta, speed * 0.3)
		"moth":
			# 雌蛾酸液会烧你；雄蛾只围着光转，碰你也没事
			if moth_female and p and hostile and _dist(p) < float(def.get("attack_r", 2.2)):
				_chase_player(p, speed)
				_try_attack(p)
			else:
				_fly_to_light(delta, speed)
		"drift":
			if p and hostile and _dist(p) < float(def.get("aggro", 10)):
				_chase_player(p, speed)
				_try_attack(p)
			else:
				_wander(delta, speed * 0.6)
		"chase":
			# 派对客（Entity 67）：手臂被打断后硬直 4 秒，站着挨打；
			# 硬直结束恢复正常追击，缠住猎物 3 秒即判定转化。
			if kind == "partygoer" and _pg_stagger > 0.0:
				_pg_stagger -= delta
				_stand_still()
			elif kind == "partygoer" and _obey_party_host(delta, speed):
				pass
			elif p and hostile and _dist(p) < float(def.get("aggro", 18)):
				_chase_player(p, speed)
				if kind == "partygoer":
					_pg_grab_tick(delta, p)
				_try_attack(p)
			else:
				_wander(delta, speed * 0.5)
		"party_host":
			_tick_party_host(delta, p, speed, hostile)
		"mimic":
			# 窃皮者: 站立呼救，靠近时爆发追逐
			if p and hostile:
				var d := _dist(p)
				if d < 5.0:
					_chase_player(p, speed)
					_try_attack(p)
				elif d < float(def.get("aggro", 9)):
					_stand_still()
				else:
					_wander(delta, speed * 0.3)
			else:
				_wander(delta, speed * 0.3)
		"lurk":
			# Level 7 水下：缓慢接近泡在水里的人
			if p and hostile and p.get_meta("in_water", false):
				if _dist(p) < float(def.get("aggro", 26)):
					_chase_player(p, speed)
					_try_attack(p)
			else:
				_wander(delta, speed * 0.4)
		"horde":
			if p and hostile:
				var lvl = get_tree().get_first_node_in_group("level")
				var safe := false
				if lvl and lvl.has_method("is_safe_here"):
					safe = lvl.is_safe_here(global_position) or lvl.is_safe_here(p.global_position)
				if safe:
					_stand_still()
				else:
					_chase_player(p, speed * 1.05)
					_try_attack(p)
		"window":
			# 窗户：不动，盯着看它的人；够近就抓
			_stand_still()
			if p and hostile and _dist(p) < float(def.get("attack_r", 3.5)):
				_try_attack(p)
		"bonethief":
			# 骨盗（Entity 121）：完全静止的捕食者，不追人。
			# 消化期（120 秒）：完全不动、不攻击、不锁定——原文写它进食完毕
			# 后闭口消化，约一周内失去骨窃能力，游戏按 120 秒折算。
			# 骨窃：一次只锁最近的一个人；锁定后 8 秒内与它对视（夹角 30° 内、
			# 20 米内）直接死亡，不对视则全程被减速 40%。窗口结束即得手，
			# 进入消化期。没被锁定的人看它眼睛安然无恙。
			_stand_still()
			if _bt_digest > 0.0:
				_bt_digest -= delta
				_bone_target = null
			elif p == null or bool(p.get("dead")):
				_bone_target = null
				_bt_lock_t = 0.0
			else:
				# 25 米内显示引诱提示（占位音效用文字代替）
				if _dist(p) < 25.0 and _lure_msg_cd <= 0.0:
					_lure_msg_cd = 8.0
					Game.msg(L.t("bonethief_lure"), Color(0.8, 0.75, 0.5))
				_bt_mimic_tick(delta)
				# 还没锁定：锁最近的一名玩家（一次只能锁一个人）
				if _bone_target == null or not is_instance_valid(_bone_target) or bool(_bone_target.get("dead")):
					_bone_target = null
					_bt_lock_t = 0.0
					if hostile and _dist(p) < float(def.get("attack_r", 20.0)) and not p.get_meta("spectator", false):
						_bone_target = p
						_bt_lock_t = 0.0
						Game.msg(L.t("bonethief_locked"), Color(0.85, 0.8, 0.55))
				if _bone_target != null and is_instance_valid(_bone_target):
					var td := _dist(_bone_target)
					# 对视：视线夹角 30° 内（cos30° ≈ 0.866）、20 米内
					var staring: bool = td < 20.0 and _bone_target.is_looking_at(global_position + Vector3(0, 1.4, 0), 0.866)
					if staring and attack_cd <= 0.0:
						attack_cd = 2.0
						# 对视去骨：无声无息，骨头抽光，尸体完好
						_bone_target.hurt(9999.0, def.get("name", ["", ""])[0], global_position)
						_bone_target = null
						_bt_lock_t = 0.0
						_bt_digest = 120.0
						Game.msg(L.t("bonethief_digest"), Color(0.7, 0.65, 0.45))
					elif not staring:
						# 不对视：骨头被抽走一部分，全程减速 40%
						_bt_lock_t += delta
						_clamp_player_speed(_bone_target, 0.6)
						if _bt_lock_t >= 8.0:
							_bone_target = null
							_bt_lock_t = 0.0
							_bt_digest = 120.0
							Game.msg(L.t("bonethief_digest"), Color(0.7, 0.65, 0.45))

	# static_form：骨盗、窗户这类钉在原地的实体。行为分支本来就站着不动，
	# 这里再兜一层，防止其他分支或外力把它们推开。只清水平速度，重力照常，
	# 免得悬空。
	if bool(def.get("static_form", false)):
		velocity.x = 0.0
		velocity.z = 0.0

	# 杰瑞（Entity 7）触碰：Wiki 原文写接触过它的人可能被神经重编程。
	# 摸它随机触发一句传教台词，随后进入 90 秒「信徒」状态；状态期间再摸，
	# 计时重置回 90 秒。（旧版摸一下 +90 理智没有原文依据，已删。）
	if def.get("jerry_touch", false) and p and _dist(p) < 1.3 and touch_cd <= 0.0:
		touch_cd = 6.0
		_jerry_talk(p)

	# 信徒状态逐帧维护（只有杰瑞驱动）
	if kind == "jerry":
		_tick_believer(delta)

	# 理智光环
	if def.get("sanity_aura", 0.0) > 0.0 and p and _dist(p) < float(def.get("sanity_aura", 0.0)) and hostile:
		Game.add_stat("sanity", -float(def.get("sanity_dps", 2.0)) * 0.35 * delta * Game.diff_scale_sanity())

	# 重力
	if not def.get("flying", false) and behavior != "crane":
		if not is_on_floor():
			velocity.y -= 18.0 * delta
		else:
			velocity.y = -0.5
	elif behavior not in ["guide", "crane"]:
		velocity.y = 0
	move_and_slide()
	_update_anim()

## 派对之主（Entity 167）：不动的蛋糕团块。原文说它无法主动攻击，
## 只有猎物自己走进范围才会被吃。所以这里没有任何移动或寻路代码。
func _tick_party_host(delta: float, p: Node3D, _speed: float, hostile: bool) -> void:
	_stand_still()
	velocity.y = 0.0
	_host_fed_cd = maxf(0.0, _host_fed_cd - delta)
	_host_beat_cd = maxf(0.0, _host_beat_cd - delta)
	_swarm_tick(delta)

	# 已经缠住人：剩下的只有拖和吞，距离再远也不松手
	if _host_state == "drag":
		_tick_host_drag(delta)
		_host_eye = 1.0
		_apply_host_visuals()
		return

	var target_eye := 0.0
	if hostile and p != null:
		var d := _dist(p)
		# 原文里睁眼就是进食的第一步，没有"远远盯着你"这回事。
		# 所以只在进食距离外侧留 0.6 米，让眼睛在抓到人之前张到位。
		if _host_state == "idle" and d < 3.6 and _host_side_ok(p):
			_host_state = "alert"
			_play_entity_growl(-2.0, 0.6)
			Game.msg(L.t("party_host_eye"), Color(0.95, 0.6, 0.7))
		elif _host_state == "alert" and (d > 5.0 or not _host_side_ok(p)):
			_host_state = "idle"
		if _host_state == "alert":
			target_eye = 1.0
			if d < 3.0 and _host_side_ok(p):
				_start_drag(p)
				_host_eye = 1.0
				_apply_host_visuals()
				return
	if _host_state == "fed" and _host_fed_cd <= 0.0:
		_host_state = "idle"
	_host_eye = move_toward(_host_eye, target_eye, delta * 6.0)
	_apply_host_visuals()

## 猎物是否在它正面。原文写的是"进入范围"，没写必须正对，
## 但眼睛长在正面，背后贴脸不该被吃。天花板上的只要求人在下方。
func _host_side_ok(p: Node3D) -> bool:
	if p == null:
		return false
	var to := p.global_position - global_position
	if _host_on_ceiling:
		return to.y < 0.6
	to.y = 0.0
	if to.length() < 0.01:
		return true
	return to.normalized().dot(_host_face) > 0.15

func _start_drag(p: Node3D) -> void:
	_host_state = "drag"
	_host_drag_t = 0.0
	_host_victim = p
	_host_beat_cd = 0.0
	p.set_meta("dragged_by", "party_host")
	_play_entity_growl(2.0, 0.55)
	Game.msg(L.t("party_host_drag"), Color(0.95, 0.55, 0.65))

## 拖入过程：2.5 秒，不给挣脱。玩家看得见自己被一点点拽向那张嘴。
func _tick_host_drag(delta: float) -> void:
	var v := _host_victim
	if v == null or not is_instance_valid(v) or bool(v.get("dead")):
		_end_drag(false)
		return
	_host_drag_t += delta
	var mouth := _host_mouth_world()
	var to := mouth - v.global_position
	if to.length() > 0.01:
		v.global_position += to.normalized() * minf(to.length(), 1.7 * delta)
	if v is CharacterBody3D:
		(v as CharacterBody3D).velocity = Vector3.ZERO
	if _host_beat_cd <= 0.0:
		_host_beat_cd = 0.7
		Audio.play_world("entity/growl_2", global_position, -3.0, 0.62)
		SubtitleFeed.say("sub_growl", global_position)
		Game.msg(L.t("party_host_struggle"), Color(0.95, 0.45, 0.5))
	if _host_drag_t >= float(def.get("feed_time", 2.5)):
		_end_drag(true)

func _end_drag(kill: bool) -> void:
	var v := _host_victim
	_host_victim = null
	_host_drag_t = 0.0
	for r in _host_ribbons:
		if r != null:
			r.visible = false
	if kill:
		_host_state = "fed"
		_host_fed_cd = 10.0
		_play_entity_growl(0.0, 0.5)
		Game.msg(L.t("party_host_devour"), Color(0.85, 0.15, 0.2))
		if v != null and is_instance_valid(v):
			if v.has_meta("dragged_by"):
				v.remove_meta("dragged_by")
			v.hurt(9999.0, "派对之主", global_position)
	else:
		_host_state = "idle"
		if v != null and is_instance_valid(v) and v.has_meta("dragged_by"):
			v.remove_meta("dragged_by")

## 眼皮、嘴、缎带都靠一个 0~1 的开合量驱动。
func _apply_host_visuals() -> void:
	if _host_lid != null:
		_host_lid.position.y = lerpf(0.18, 0.82, _host_eye)
		_host_lid.scale = Vector3(1.0, lerpf(1.0, 0.32, _host_eye), 1.0)
	if _host_mouth != null:
		_host_mouth.scale = Vector3(1.0, lerpf(0.06, 1.0, _host_eye), 1.0)
	var out := _host_state == "drag"
	for r in _host_ribbons:
		if r != null:
			r.visible = out
	if out and _host_victim != null and is_instance_valid(_host_victim):
		_update_ribbons()

## 缎带伸向猎物。每根都从嘴边出发，用一根被拉长的方条表示，
## 加一点随时间摆动的偏移，看起来像几条带子同时缠上去。
func _update_ribbons() -> void:
	var target := body_root.to_local(_host_victim.global_position + Vector3(0, 1.0, 0))
	for i in range(_host_ribbons.size()):
		var r := _host_ribbons[i]
		if r == null:
			continue
		var a := float(i) * 1.05
		var origin := Vector3(sin(a) * 0.18, -0.34 + cos(a) * 0.08, 0.82)
		var wob := Vector3(sin(life * 7.0 + a) * 0.28, cos(life * 5.0 + a) * 0.22, 0.0)
		var dir := target + wob - origin
		var ln := maxf(0.05, dir.length())
		dir = dir / ln
		var up := Vector3.UP
		if absf(dir.dot(up)) > 0.95:
			up = Vector3.RIGHT
		var x := up.cross(dir).normalized()
		var z := x.cross(dir).normalized()
		r.transform = Transform3D(Basis(x, dir, z), origin)
		r.scale = Vector3(1.0, ln, 1.0)

func _host_mouth_world() -> Vector3:
	if body_root == null:
		return global_position
	return body_root.to_global(Vector3(0, -0.36, 0.95))

## 蜂群：20 米内的派对客围着它巡逻；它进食时，附近的派对客停手看着。
## 原文说派对客靠疑似心灵感应听它指挥，这里用 meta 传两个值就够了。
func _swarm_tick(delta: float) -> void:
	_host_swarm_cd = maxf(0.0, _host_swarm_cd - delta)
	if _host_swarm_cd > 0.0:
		return
	_host_swarm_cd = 0.25
	var watch := _host_state == "drag"
	for e in get_tree().get_nodes_in_group("entities"):
		if e == self or not is_instance_valid(e):
			continue
		if str(e.get("kind")) != "partygoer":
			continue
		var en := e as Node3D
		if en == null:
			continue
		if global_position.distance_to(en.global_position) <= 20.0:
			e.set_meta("host_anchor", global_position)
			e.set_meta("host_watch", watch)
		elif e.has_meta("host_anchor"):
			e.remove_meta("host_anchor")
			e.remove_meta("host_watch")

func _release_swarm() -> void:
	for e in get_tree().get_nodes_in_group("entities"):
		if not is_instance_valid(e) or not e.has_meta("host_anchor"):
			continue
		var en := e as Node3D
		if en != null and global_position.distance_to(en.global_position) <= 25.0:
			e.remove_meta("host_anchor")
			e.remove_meta("host_watch")

## 派对客版的跟随逻辑。返回 true 表示这一帧已经被首领占用，不再追人。
## 被玩家贴身打、或被激怒时交还给原来的追击分支。
func _obey_party_host(_delta: float, speed: float) -> bool:
	if not has_meta("host_anchor"):
		return false
	var anchor: Vector3 = get_meta("host_anchor")
	if bool(get_meta("host_watch", false)):
		_stand_still()
		rotation.y = lerp_angle(rotation.y, atan2(anchor.x - global_position.x, anchor.z - global_position.z), 0.08)
		return true
	var pl := _nearest_player()
	if pl != null and (_dist(pl) < 2.2 or provoked):
		return false
	var phase := float(get_index()) * 1.7
	var orbit := anchor + Vector3(cos(life * 0.45 + phase), 0.0, sin(life * 0.45 + phase)) * 2.8
	var dir := orbit - global_position
	dir.y = 0.0
	if dir.length() > 0.5:
		dir = dir.normalized()
		velocity.x = dir.x * speed * 0.55
		velocity.z = dir.z * speed * 0.55
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.06)
	else:
		_stand_still()
	return true

# ---- 派对客（Entity 67）----

## 鳗鱼状手臂缠人。原文：被它缠上就没有回头路，诅咒属超自然，无药可压。
## 所以这里没有挣脱成功的分支——缠满 3 秒直接判定转化（死亡）。
## 玩家唯一的活路是被队友拉开距离，或在那之前把它打硬直。
func _pg_grab_tick(delta: float, p: Node3D) -> void:
	if p == null or bool(p.get("dead")):
		_grab_target = null
		_grab_t = 0.0
		return
	# 手臂够得着才算"缠着"；被拉开一段距离就松手重来
	if _dist(p) > float(def.get("attack_r", 1.8)) + 0.6:
		_grab_target = null
		_grab_t = 0.0
		return
	if _grab_target != p:
		_grab_target = p
		_grab_t = 0.0
		Game.msg(L.t("partygoer_grab"), Color(1.0, 0.45, 0.45))
	_grab_t += delta
	if _grab_t >= float(def.get("grab_time", 3.0)):
		_grab_target = null
		_grab_t = 0.0
		Game.msg(L.t("partygoer_convert"), Color(0.9, 0.2, 0.25))
		p.hurt(9999.0, def.get("name", ["", ""])[0], global_position)

## 玩家这刀/这拳打在哪个部位。近战没有命中点数据，用攻击者的视线反推：
## 从相机位置沿视线方向量各部位中心，视线离哪个部位中心最近且在
## 部位半径内就算打中哪里；都不沾边算打中躯干。够不着 3 米以外。
## 部位坐标与 _build_humanoid 的人形一致（手臂 ±0.33、头 1.68）。
func _aim_part(attacker: Node3D) -> String:
	if attacker == null or not attacker.has_method("get_camera_pos") or not attacker.has_method("get_camera_forward"):
		return "body"
	var cam_o: Vector3 = attacker.get_camera_pos()
	var cam_d: Vector3 = (attacker.get_camera_forward() as Vector3).normalized()
	var best := "body"
	var best_perp := 1e9
	# [部位名, 局部坐标, 判定半径]；半径取 mesh 尺寸的近似值
	var parts := [
		["arm_l", Vector3(0.33, 1.15, 0), 0.24],
		["arm_r", Vector3(-0.33, 1.15, 0), 0.24],
		["head", Vector3(0, 1.68, 0), 0.32],
	]
	for part in parts:
		var c := body_root.to_global(part[1])
		var t := (c - cam_o).dot(cam_d)
		if t <= 0.0 or t > 3.0:
			continue
		var perp: float = (c - cam_o - cam_d * t).length()
		if perp <= float(part[2]) and perp < best_perp:
			best_perp = perp
			best = part[0]
	return best

## 手臂受击：伤害 ×2.5 只扣手臂血池，不进本体；打掉一只硬直 4 秒。
func _pg_arm_hit(dmg: float, idx: int) -> void:
	_pg_arm_hp[idx] -= dmg * float(def.get("arm_mult", 2.5))
	if _pg_arm_hp[idx] <= 0.0:
		_pg_arm_hp[idx] = 0.0
		_pg_stagger = float(def.get("stagger_time", 4.0))
		Game.msg(L.t("partygoer_arm_off"), Color(1.0, 0.8, 0.5))
		_play_entity_growl(0.0, 1.4)

## 尸体逐帧：躺在原地，30 秒没人火化就以 50% 血量再生一次。
## 原文：尸体必须彻底火化，才能阻止再生。
func _pg_corpse_tick(delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	if not is_on_floor():
		velocity.y -= 18.0 * delta
	else:
		velocity.y = -0.5
	move_and_slide()
	_pg_corpse_t -= delta
	if _pg_corpse_t <= 0.0:
		_pg_corpse = false
		_pg_regenerated = true
		dead = false
		_pg_stagger = 0.0
		visible = true
		hp = float(def.get("hp", 35)) * float(def.get("regen_hp", 0.5))
		var ah := float(def.get("arm_hp", 30.0))
		_pg_arm_hp = [ah, ah]
		_pg_lie_down(false)
		Game.msg(L.t("partygoer_regen"), Color(0.9, 0.3, 0.3))
		_play_entity_growl(0.0, 1.2)

## 尸体火化：烧够了就地化灰，queue_free，永远不会再站起来。
func _pg_cremate() -> void:
	_pg_corpse = false
	Game.msg(L.t("partygoer_cremated"), Color(1.0, 0.6, 0.3))
	queue_free()

## 倒下 / 起身的姿势。只转视觉子树，碰撞体保持原地。
func _pg_lie_down(down: bool) -> void:
	if body_root == null:
		return
	body_root.rotation.x = -PI * 0.5 if down else 0.0

func _tick_lightguide(delta: float, p: Node3D, speed: float) -> void:
	# 颜色变幻循环 (青色与暖白)
	if _lightguide_light and is_instance_valid(_lightguide_light):
		var t_col := sin(life * 0.8) * 0.5 + 0.5
		var cur_col := Color(0.25, 0.92, 1.0).lerp(Color(1.0, 0.95, 0.82), t_col)
		_lightguide_light.light_color = cur_col
		if _lightguide_mesh and is_instance_valid(_lightguide_mesh) and _lightguide_mesh.material_override is StandardMaterial3D:
			(_lightguide_mesh.material_override as StandardMaterial3D).albedo_color = cur_col

	# 周期淡出并重定位 (每 25~45 秒)
	_guide_vanish_timer -= delta
	if _guide_vanish_timer <= 0.0 and not _guide_fading:
		_guide_fading = true
		var tw := create_tween()
		tw.tween_property(body_root, "scale", Vector3.ZERO, 0.8)
		tw.tween_callback(func():
			if not is_instance_valid(self): return
			var p2 := _nearest_player()
			if p2:
				var ang := randf() * TAU
				var dist := randf_range(20.0, 40.0)
				global_position = p2.global_position + Vector3(cos(ang) * dist, randf_range(1.0, 2.0), sin(ang) * dist)
			var tw_in := create_tween()
			var orig_s := float(def.get("scale", 0.35))
			tw_in.tween_property(body_root, "scale", Vector3(orig_s, orig_s, orig_s), 0.8)
			tw_in.tween_callback(func():
				_guide_fading = false
				_guide_vanish_timer = randf_range(25.0, 45.0)
			)
		)

	# 触碰玩家恢复 1 点理智
	_guide_touch_cd = maxf(0.0, _guide_touch_cd - delta)
	if p and _dist(p) < 1.3 and _guide_touch_cd <= 0.0:
		_guide_touch_cd = 2.5
		Game.add_stat("sanity", 1.0)

	# 重新挑选引导目标点 (每 3 秒)
	_guide_retarget_cd -= delta
	if _guide_retarget_cd <= 0.0 or _guide_target_pos == Vector3.INF:
		_guide_retarget_cd = 3.0
		_guide_target_pos = _find_guide_target(p)

	# 玩家跟随与停等逻辑 (3m 内前方 4~6m 处停下等待，8m 外继续飘)
	var dp := _dist(p) if p else 999.0
	if dp < 3.0:
		_guide_waiting = true
	elif dp > 8.0:
		_guide_waiting = false

	if _guide_waiting and p:
		var p_fwd := -p.global_transform.basis.z
		p_fwd.y = 0.0
		if p_fwd.length_squared() < 0.01:
			p_fwd = Vector3.FORWARD
		else:
			p_fwd = p_fwd.normalized()
		var wait_spot := p.global_position + p_fwd * 5.0 + Vector3(0, 1.2, 0)
		var to_wait := wait_spot - global_position
		if to_wait.length() > 0.5:
			velocity = to_wait.normalized() * (speed * 1.1)
		else:
			velocity = Vector3(cos(life * 1.8) * 0.2, sin(life * 2.2) * 0.15, sin(life * 1.8) * 0.2)
	else:
		if _guide_target_pos != Vector3.INF:
			var to_tgt := _guide_target_pos - global_position
			if to_tgt.length() > 1.2:
				var norm := to_tgt.normalized()
				var perp := Vector3(-norm.z, 0, norm.x).normalized()
				var curve := perp * (sin(life * 2.0) * 0.35)
				var move_dir := (norm + curve).normalized()
				move_dir.y = sin(life * 1.6) * 0.15 + clampf((_guide_target_pos.y + 1.0) - global_position.y, -0.3, 0.3)
				velocity = move_dir * speed
				rotation.y = lerp_angle(rotation.y, atan2(move_dir.x, move_dir.z), 0.06)
			else:
				_guide_retarget_cd = 0.0
				velocity = Vector3(0, sin(life * 1.5) * 0.1, 0)
		else:
			_wander(delta, speed * 0.5)

func _find_guide_target(p: Node3D) -> Vector3:
	var best_d := 1e9
	var best_pos := Vector3.INF
	# 优先：最近的 pickup
	for item in get_tree().get_nodes_in_group("pickups"):
		if is_instance_valid(item) and item is Node3D:
			var d := global_position.distance_to(item.global_position)
			if d < best_d:
				best_d = d
				best_pos = item.global_position
	if best_pos != Vector3.INF:
		return best_pos

	# 其次：本层出口门
	for door in get_tree().get_nodes_in_group("exit_doors"):
		if is_instance_valid(door) and door is Node3D:
			var d := global_position.distance_to(door.global_position)
			if d < best_d:
				best_d = d
				best_pos = door.global_position
	if best_pos != Vector3.INF:
		return best_pos

	# 再次：随机周围点
	if p:
		var ang := randf() * TAU
		return p.global_position + Vector3(cos(ang) * 12.0, 1.2, sin(ang) * 12.0)
	return global_position + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))

func _tick_burster(delta: float, p: Node3D, speed: float, hostile: bool) -> void:
	# 杏仁水灼烧（Entity 11）：原文写它极怕杏仁水，接触造成严重灼伤。
	# 灼烧期间每秒 25 点、背对玩家后退，不追人不攻击；烧完为止。
	if _almond_burn > 0.0:
		_almond_burn -= delta
		hp -= 25.0 * delta
		var np := _nearest_player()
		if np != null:
			var away := global_position - np.global_position
			away.y = 0.0
			if away.length_squared() > 0.0001:
				var aw := away.normalized()
				velocity.x = aw.x * speed * 0.9
				velocity.z = aw.z * speed * 0.9
				rotation.y = lerp_angle(rotation.y, atan2(aw.x, aw.z), 0.15)
		if hp <= 0.0:
			die()
		return
	match _burster_state:
		"dormant":
			body_root.rotation.x = 0.5
			velocity.x = 0
			velocity.z = 0
			if hostile and p and _dist(p) < float(def.get("aggro", 6.0)):
				var pv: Vector3 = p.velocity if p.get("velocity") != null else Vector3.ZERO
				if pv.length() > 0.5:
					_burster_state = "warning"
					_burster_warn_timer = 0.35
		"warning":
			_burster_warn_timer -= delta
			var pulse := sin(_burster_warn_timer * 35.0) * 0.5 + 0.5
			for pust in _burster_pustules:
				if is_instance_valid(pust) and pust.material_override is StandardMaterial3D:
					(pust.material_override as StandardMaterial3D).emission_energy_multiplier = 1.0 + pulse * 3.5
			velocity.x = 0
			velocity.z = 0
			if p:
				var to_p := p.global_position - global_position
				to_p.y = 0.0
				if to_p.length_squared() > 0.01:
					rotation.y = lerp_angle(rotation.y, atan2(to_p.x, to_p.z), 0.25)
			if _burster_warn_timer <= 0.0:
				for pust in _burster_pustules:
					if is_instance_valid(pust) and pust.material_override is StandardMaterial3D:
						(pust.material_override as StandardMaterial3D).emission_energy_multiplier = 1.0
				_trigger_burst(float(def.get("dmg", 9)), true)
				_burster_state = "chase"
				body_root.rotation.x = 0.0
		"chase":
			body_root.rotation.x = 0.0
			if hostile and p and _dist(p) < 18.0:
				_chase_player(p, speed)
				_try_attack(p)
			else:
				_wander(delta, speed * 0.6)

func _trigger_burst(burst_dmg: float, do_blind: bool) -> void:
	_play_entity_growl(3.0, 1.45)
	var p := _nearest_player()
	if p == null:
		return
	var to_p := p.global_position - global_position
	var dist := to_p.length()
	if dist <= 3.5:
		var fwd := Vector3(sin(rotation.y), 0, cos(rotation.y)).normalized()
		var to_p_h := Vector3(to_p.x, 0, to_p.z).normalized()
		if fwd.dot(to_p_h) >= 0.866:
			p.hurt(burst_dmg * Game.diff_scale_dmg(), def.get("name", ["", ""])[0], global_position)
			if do_blind:
				get_tree().call_group("ui", "flash", Color(0.85, 0.98, 0.85, 0.92), randf_range(3.0, 5.0))

func _tick_deathrat(delta: float, p: Node3D, speed: float) -> void:
	for i in range(_swarm_rats.size()):
		var rat: Node3D = _swarm_rats[i]
		if is_instance_valid(rat):
			rat.rotation.y = sin(life * 15.0 + float(i) * 1.5) * 0.15

	if p and _dist(p) < float(def.get("attack_r", 0.7)) and attack_cd <= 0.0:
		provoked = true
		target = p
		_try_attack(p)

	_rat_scream_timer -= delta
	if _rat_scream_timer <= 0.0 and not _rat_screaming:
		_rat_screaming = true
		_rat_scream_dur = randf_range(5.0, 8.0)
		_rat_scream_timer = randf_range(60.0, 150.0)
		var best_prey: Node3D = null
		var bd := 1e9
		for node in get_tree().get_nodes_in_group("damageable"):
			if node != self and is_instance_valid(node) and not bool(node.get("dead")):
				if not node.is_in_group("player"):
					var is_hostile := false
					if node.get("def") is Dictionary:
						is_hostile = bool(node.get("def").get("hostile", false))
					elif node.get("hostile") != null:
						is_hostile = bool(node.get("hostile"))
					if is_hostile:
						var d := global_position.distance_to(node.global_position)
						if d < bd and d < 30.0:
							bd = d
							best_prey = node
		if best_prey == null:
			best_prey = p
		_rat_scream_prey = best_prey
		_play_entity_growl(4.0, 1.85)
		_trigger_light_flicker(12.0, _rat_scream_dur)

	if _rat_screaming:
		_rat_scream_dur -= delta
		var valid_prey: bool = _rat_scream_prey != null and is_instance_valid(_rat_scream_prey) and not bool(_rat_scream_prey.get("dead"))
		if valid_prey and _rat_scream_dur > 0.0:
			_chase_player(_rat_scream_prey, speed)
			if global_position.distance_to(_rat_scream_prey.global_position) < float(def.get("attack_r", 0.7)):
				_try_attack(_rat_scream_prey)
		else:
			_rat_screaming = false
			_rat_scream_prey = null
			_wander(delta, speed)
	elif provoked and (target or p):
		var tgt: Node3D = target if (target and is_instance_valid(target)) else p
		_chase_player(tgt, speed)
		_try_attack(tgt)
	else:
		_wander(delta, speed)

func _trigger_light_flicker(radius: float, duration: float) -> void:
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl == null or not lvl.get("lights_all") is Array:
		return
	for l in lvl.lights_all:
		if is_instance_valid(l) and l is Light3D:
			if l.global_position.distance_to(global_position) <= radius:
				var orig_e: float = float(l.get_meta("orig_energy", l.light_energy))
				l.set_meta("orig_energy", orig_e)
				var tw := create_tween().bind_node(l)
				var steps := int(duration / 0.25)
				for s in range(steps):
					var target_e := 0.05 if (s % 2 == 0) else orig_e
					tw.tween_property(l, "light_energy", target_e, randf_range(0.08, 0.16))
				tw.tween_property(l, "light_energy", orig_e, 0.1)

func _tick_luckycrane(delta: float, p: Node3D, speed: float) -> void:
	if provoked:
		var flap := sin(life * 28.0) * 0.45
		if _crane_wing_l and is_instance_valid(_crane_wing_l):
			_crane_wing_l.rotation.z = flap
		if _crane_wing_r and is_instance_valid(_crane_wing_r):
			_crane_wing_r.rotation.z = -flap
	else:
		_crane_flap_cd -= delta
		if _crane_flap_cd <= 0.0:
			_crane_flap_cd = randf_range(2.5, 5.0)
			_crane_flapping_timer = 0.6
		if _crane_flapping_timer > 0.0:
			_crane_flapping_timer -= delta
			var flap := sin(_crane_flapping_timer * 16.0) * 0.35
			if _crane_wing_l and is_instance_valid(_crane_wing_l):
				_crane_wing_l.rotation.z = flap
			if _crane_wing_r and is_instance_valid(_crane_wing_r):
				_crane_wing_r.rotation.z = -flap
		else:
			if _crane_wing_l and is_instance_valid(_crane_wing_l):
				_crane_wing_l.rotation.z = 0.1
			if _crane_wing_r and is_instance_valid(_crane_wing_r):
				_crane_wing_r.rotation.z = -0.1

	if provoked:
		var tgt: Node3D = target if (target and is_instance_valid(target)) else p
		if tgt and is_instance_valid(tgt) and not bool(tgt.get("dead")):
			var to_tgt := tgt.global_position + Vector3(0, 1.0, 0) - global_position
			var norm := to_tgt.normalized() if to_tgt.length() > 0.01 else Vector3.FORWARD
			var flutter := Vector3(sin(life * 14.0), cos(life * 11.0), sin(life * 17.0)) * 0.55
			velocity = (norm + flutter).normalized() * 3.5
			rotation.y = lerp_angle(rotation.y, atan2(norm.x, norm.z), 0.15)
			if _dist(tgt) < float(def.get("attack_r", 0.8)):
				_try_attack(tgt)
		else:
			provoked = false
			speed_mult = 1.0
			_stand_still()
	else:
		velocity.x = cos(life * 0.7) * (speed * 0.3)
		velocity.z = sin(life * 0.7) * (speed * 0.3)
		velocity.y = sin(life * 1.4) * 0.08

func alert_crane_swarm(attacker: Node3D) -> void:
	provoked = true
	target = attacker
	speed_mult = 3.5 / float(def.get("speed", 0.8))

func _tick_human(delta: float, p: Node3D, speed: float) -> void:
	_human_speak_cd = maxf(0.0, _human_speak_cd - delta)
	if state == "flee":
		_flee_timer -= delta
		if _flee_timer <= 0.0 or not p:
			state = "wander"
			speed_mult = 1.0
		else:
			var away := global_position - p.global_position
			away.y = 0.0
			if away.length() > 0.1:
				var dir := away.normalized()
				if not _path_clear(dir):
					dir = dir.rotated(Vector3.UP, PI / 3.0)
				velocity.x = dir.x * (speed * speed_mult)
				velocity.z = dir.z * (speed * speed_mult)
				rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.15)
	else:
		var d := _dist(p) if p else 999.0
		if p and d < 8.0:
			var to_p := p.global_position - global_position
			to_p.y = 0.0
			if to_p.length() > 0.1:
				rotation.y = lerp_angle(rotation.y, atan2(to_p.x, to_p.z), 0.1)
			if d < 3.0 and _human_speak_cd <= 0.0:
				_human_speak_cd = randf_range(16.0, 26.0)
				_human_stop_timer = 2.5
				var lines := ["human_dialog_warn", "human_dialog_guide", "human_dialog_water"]
				var line_key: String = lines[randi() % lines.size()]
				Game.msg("「" + e_name(kind) + "」" + L.t(line_key), Color(0.92, 0.88, 0.78))
			if _human_stop_timer > 0.0:
				_human_stop_timer -= delta
				_stand_still()
			else:
				_wander(delta, speed)
		else:
			_wander(delta, speed)

func _dist(p: Node3D) -> float:
	return global_position.distance_to(p.global_position)

func _nearest_player() -> Node3D:
	var players = get_tree().get_nodes_in_group("player")
	var best = null
	var bd := 1e9
	for pl in players:
		if pl.get_meta("spectator", false):
			continue
		# 躲在柜子里的玩家：看不见、也听不见。柜门一关就等于从这层消失了，
		# 实体继续在走廊里游荡，玩家可以等它走远再出来。
		if pl.get_meta("hidden", false):
			continue
		var d := _dist(pl)
		if d < bd:
			bd = d
			best = pl
	return best

func _chase_player(p: Node3D, speed: float) -> void:
	if not _spotted_player:
		_spotted_player = true
		_play_entity_growl(1.0, 1.15)
	target = p
	var dir := (p.global_position - global_position)
	dir.y = 0
	if dir.length() > 0.01:
		dir = dir.normalized()
		# 简单避障：正面被挡则侧移
		if not _path_clear(dir):
			dir = dir.rotated(Vector3.UP, PI / 3.0)
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.12)

func _try_attack(p) -> void:
	if attack_cd > 0.0:
		return
	if _dist(p) > float(def.get("attack_r", 1.6)):
		return
	attack_cd = 1.25
	# 扑咬的那一下带声，玩家背对时也能听出攻击来自哪个方向
	_play_entity_growl(1.0, 1.3)
	var dmg := float(def.get("dmg", 10)) * Game.diff_scale_dmg()
	if dmg > 0.0:
		p.hurt(dmg, def.get("name", ["", ""])[0], global_position)
	# 派对客（Entity 67）旧版「抓伤感染」已删：原文说诅咒属超自然，
	# 与病毒感染无关；转化判定在 _pg_grab_tick（缠满 3 秒）里做。

func _wander(delta: float, speed: float) -> void:
	wander_wait -= delta
	if wander_wait <= 0.0 or global_position.distance_to(wander_to) < 1.2:
		wander_wait = randf_range(2.0, 6.0)
		var lvl = get_tree().get_first_node_in_group("level")
		if lvl and lvl.has_meta("walk_points"):
			var pts: Array = lvl.get_meta("walk_points")
			if not pts.is_empty():
				wander_to = pts[randi() % pts.size()]
				return
		wander_to = global_position + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))
	var dir := (wander_to - global_position)
	dir.y = 0
	if dir.length() > 0.5:
		dir = dir.normalized()
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.08)
	else:
		velocity.x = 0
		velocity.z = 0

func _stand_still() -> void:
	velocity.x = 0
	velocity.z = 0

func _hide_in_dark(_delta: float) -> void:
	_stand_still()

func _is_lit_here() -> bool:
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl and lvl.has_method("is_lit"):
		return lvl.is_lit(global_position)
	return false

func _nearest_lit_drop(range_d: float):
	var best = null
	var bd := range_d
	for n in get_tree().get_nodes_in_group("light_drops"):
		if n is Node3D:
			var d: float = global_position.distance_to((n as Node3D).global_position)
			if d < bd:
				bd = d
				best = n
	return best

var _dark_target := Vector3.INF

## 把玩家的水平速度夹到当前档速（走/跑/蹲）的 mult 倍。
## 档速常量从玩家脚本常量表里读，取不到用兜底值（与 player.gd 一致）。
## 杰瑞信徒（-10%）与骨盗减速（-40%）共用。
func _clamp_player_speed(p: Node3D, mult: float) -> void:
	if p == null or not is_instance_valid(p) or not p is CharacterBody3D:
		return
	var consts: Dictionary = {}
	var scr: Script = p.get_script()
	if scr != null:
		consts = scr.get_script_constant_map()
	var crouched: bool = bool(p.get("crouched"))
	var want_run: bool = Input.is_action_pressed("sprint") and Game.stamina > 1.0 and not crouched
	var base := float(consts.get("WALK_SPEED", 3.4))
	if crouched:
		base = float(consts.get("CROUCH_SPEED", 1.7))
	elif want_run:
		base = float(consts.get("RUN_SPEED", 5.6))
	var cap := base * mult
	var v2 := Vector2(p.velocity.x, p.velocity.z)
	if v2.length() > cap:
		v2 = v2.normalized() * cap
		p.velocity.x = v2.x
		p.velocity.z = v2.y

## 骨盗：一次只能锁定一个目标（去骨）。锁定后只对这个人生效，
## 其他人哪怕对视也没事。
var _bone_target: Node3D = null
## 骨盗锁定窗口已过秒数（8 秒窗口）
var _bt_lock_t := 0.0
## 骨盗消化期剩余秒数（120 秒，期间完全不动、不锁定）
var _bt_digest := 0.0
## 骨盗下一次模仿发声的倒计时（20~40 秒）
var _bt_mimic_cd := 0.0

## 骨盗的模仿：每 20~40 秒在它周围 8 米内随机位置播放一次
## 玩家脚步声或实体低吼——原文写它靠模仿人声与实体声把猎物引到面前，
## 听见熟悉的声音先掂量一下。
func _bt_mimic_tick(delta: float) -> void:
	_bt_mimic_cd -= delta
	if _bt_mimic_cd > 0.0:
		return
	_bt_mimic_cd = randf_range(20.0, 40.0)
	var pos := global_position + Vector3(randf_range(-8.0, 8.0), 0.0, randf_range(-8.0, 8.0))
	if randf() < 0.5:
		var surfaces: Array = ["carpet", "concrete", "grass", "snow", "wood"]
		var surf: String = surfaces[randi() % surfaces.size()]
		Audio.play_world("footstep/%s_%d" % [surf, randi() % 5], pos, -2.0, 1.0)
		SubtitleFeed.say("sub_steps", pos)
	else:
		Audio.play_world("entity/growl_1", pos, -2.0, 0.9)
		SubtitleFeed.say("sub_growl", pos)
## 派对之主（Entity 167）：贴在墙或顶上的静态实体。
## 状态：idle 闭眼 / alert 睁眼 / drag 拖人 / fed 吞完休息
var _host_on_ceiling := false
var _host_face := Vector3.FORWARD
var _host_state := "idle"
var _host_eye := 0.0
var _host_drag_t := 0.0
var _host_victim: Node3D = null
var _host_fed_cd := 0.0
var _host_beat_cd := 0.0
var _host_swarm_cd := 0.0
var _host_lid: Node3D = null
var _host_mouth: Node3D = null
var _host_ribbons: Array[Node3D] = []
## 引诱提示冷却，避免每帧刷屏
var _lure_msg_cd := 0.0
var _growl_cd := 0.0
var _spotted_player := false

func _base_growl_pitch() -> float:
	match kind:
		"bone_thief": return 0.55
		"dog": return 1.25
		"partygoer": return 1.0
		"party_host": return 0.88
		"burster": return 1.45
		"deathrat": return 1.85
		_: return 0.85

## 各实体的声音归属。按 Wikidot 条目描述分：
##   Entity 8「猎犬」低沉的喉音；Entity 10「窃皮者」学人说话的气声低语；
##   Entity 3「笑魇」压抑的笑；Entity 67「派对客」走调的派对喇叭与笑。
## 其余种类沿用通用低吼。
const VOICE_SETS := {
	"dog": "entity/hound_%d",
	"skinstealer": "entity/stealer_%d",
	"smiler": "entity/smiler_%d",
	"partygoer": "entity/party_%d",
	"party_host": "entity/party_%d",
}
const VOICE_COUNTS := {
	"entity/hound_%d": 4,
	"entity/stealer_%d": 3,
	"entity/smiler_%d": 3,
	"entity/party_%d": 3,
	"entity/growl_%d": 5,
}

## 不发声的种类：人类商人与杰瑞会说话，光导、纸鹤、木偶不发出兽吼。
## 给它们套通用低吼会直接把「人」演成怪物，违背 Wiki 描述。
const VOICE_SILENT := ["human", "jerry", "lightguide", "luckycrane", "squippy"]

## 叫一次的间隔。派对客的素材是整段派对声，放太密会吵成背景音乐。
func _voice_interval(hostile: bool) -> float:
	match kind:
		"partygoer", "party_host":
			return randf_range(7.0, 14.0) if hostile else randf_range(15.0, 28.0)
		"smiler":
			return randf_range(5.0, 10.0) if hostile else randf_range(12.0, 22.0)
		"skinstealer":
			return randf_range(6.0, 11.0) if hostile else randf_range(12.0, 24.0)
		_:
			return randf_range(4.0, 9.0) if hostile else randf_range(10.0, 22.0)

func _voice_key() -> String:
	var pat := str(VOICE_SETS.get(kind, "entity/growl_%d"))
	var n := int(VOICE_COUNTS.get(pat, 5))
	return pat % randi_range(1, n)

## 这个种类会不会发声。人类、杰瑞、光导这类不该有兽吼。
func has_voice() -> bool:
	return not kind in VOICE_SILENT

func _play_entity_growl(vol_db := 0.0, pitch_mult := 1.0) -> void:
	if not has_voice():
		return
	var p := _nearest_player()
	if p == null:
		return
	if global_position.distance_to(p.global_position) > 60.0:
		return
	var sound := _voice_key()
	var pitch := _base_growl_pitch() * pitch_mult * randf_range(0.95, 1.05)
	Audio.play_world(sound, global_position, vol_db, pitch)
	SubtitleFeed.say("sub_growl", global_position)

## 倒地的一声：通用死亡音按种类变调，比低吼长、比低吼沉。
func _play_entity_death() -> void:
	if not has_voice():
		return
	var p := _nearest_player()
	if p == null:
		return
	if global_position.distance_to(p.global_position) > 60.0:
		return
	var sound := "entity/death_" + str(randi_range(1, 2))
	Audio.play_world(sound, global_position, 1.0, _base_growl_pitch() * 0.9)
	SubtitleFeed.say("sub_growl", global_position)

func _move_to_dark(delta: float, speed := 1.2) -> void:
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl == null or not lvl.get("walk_pts") is Array or (lvl.walk_pts as Array).is_empty():
		_stand_still()
		return
	if _dark_target == Vector3.INF or global_position.distance_to(_dark_target) < 1.2 or randf() < delta * 0.25:
		# 挑一个离所有灯都挺远的点
		var best := global_position
		var best_score := 8.0
		for i in range(14):
			var c: Vector3 = lvl.walk_pts[(lvl.rng as RandomNumberGenerator).randi() % (lvl.walk_pts as Array).size()]
			if c.distance_to(global_position) > 30.0:
				continue
			var score := 999.0
			for lp in lvl.light_pts:
				score = minf(score, c.distance_to(lp))
			if score > best_score:
				best_score = score
				best = c
		_dark_target = best
	var dir := _dark_target - global_position
	dir.y = 0
	if dir.length() > 0.01:
		dir = dir.normalized()
		velocity.x = dir.x * speed * 0.9
		velocity.z = dir.z * speed * 0.9
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.1)

func _fly_to_light(delta: float, speed: float) -> void:
	var lvl = get_tree().get_first_node_in_group("level")
	var light_pts: Array = []
	if lvl and lvl.has_meta("light_points"):
		light_pts = lvl.get_meta("light_points")
	if light_pts.is_empty():
		_wander(delta, speed * 0.5)
		return
	# 找最近光源，绕圈
	var best := Vector3.ZERO
	var bd := 1e9
	for lp in light_pts:
		var d := global_position.distance_to(lp)
		if d < bd:
			bd = d
			best = lp
	var t := Time.get_ticks_msec() / 1000.0
	var orbit := best + Vector3(cos(t * 1.4 + float(get_index())) * 1.4, -0.6, sin(t * 1.4 + float(get_index())) * 1.4)
	var dir := (orbit - global_position)
	velocity = dir.normalized() * speed if dir.length() > 0.3 else Vector3.ZERO
	# 雌性偶尔吐酸：站在灯下太久会挨一口
	var p := _nearest_player()
	if p and _dist(p) < float(def.get("attack_r", 2.2)) and attack_cd <= 0.0:
		attack_cd = 3.0
		p.hurt(float(def.get("dmg", 6)) * Game.diff_scale_dmg(), def.get("name", ["x", "x"])[1], global_position)

func _path_clear(dir: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.8, 0),
		global_position + Vector3(0, 0.8, 0) + dir * 1.2, Geom.LAYER_WORLD, [get_rid()])
	return space.intersect_ray(q).is_empty()

# ---- 受击 ----

func hurt(dmg: float, _from = null) -> void:
	# 派对客（Entity 67）特殊路径（要在 dead 检查之前：尸体是 dead=true 的）。
	# 约定：带攻击者来源的伤害（近战）正常结算；无来源伤害（火团灼烧、
	# 投掷迸溅）视为火焰/泼溅——它的皮肤防火抗切割，只算 10%。
	# 尸体只收无来源的火伤，累计到 40 点算火化完成；近战砍尸体没有意义。
	if kind == "partygoer":
		if _pg_corpse:
			if _from == null:
				_pg_burn += dmg
				if _pg_burn >= float(def.get("cremate_burn", 40.0)):
					_pg_cremate()
			return
		if _from == null:
			dmg *= float(def.get("fire_mult", 0.1))
	# invulnerable：Wiki 里明说"人造武器伤不到"的实体（窗户、骨盗）。
	# 它们的杀招都在行为分支里（对视去骨、近身抓人），不经过这里，
	# 所以直接返回不影响那些行为。
	if dead or def.get("invulnerable", false):
		return
	# 响动标记：玩家打中实体算「弄出巨响」，笑魇（Entity 3）据此扑击。
	# 本工程没有枪械，loud 动作以近战命中与爆炸迸溅（splash_almond）近似。
	if _from is Node3D and (_from as Node3D).is_in_group("player"):
		(_from as Node3D).set_meta("loud_until", Time.get_ticks_msec() + 4000)
	# 部位判定（仅派对客）：视线落在还连着的手臂上，伤害 ×2.5 进手臂血池；
	# 硬直期间打中头部，伤害 ×3。其余按本体正常结算。
	if kind == "partygoer" and _from is Node3D and (_from as Node3D).is_in_group("player"):
		var part := _aim_part(_from as Node3D)
		if part == "arm_l" and _pg_arm_hp[0] > 0.0:
			_pg_arm_hit(dmg, 0)
			return
		if part == "arm_r" and _pg_arm_hp[1] > 0.0:
			_pg_arm_hit(dmg, 1)
			return
		if part == "head" and _pg_stagger > 0.0:
			dmg *= float(def.get("head_mult", 3.0))
	hp -= dmg
	if kind == "faceling":
		provoked = true
	elif kind == "deathrat":
		provoked = true
		if _from is Node3D:
			target = _from
	elif kind == "burster":
		# 无来源伤害（投掷迸溅、火团）按杏仁水接触处理：进入灼烧状态。
		# 超级杏仁水没有喷雾路径，投掷迸溅走这里触发同样的灼烧。
		if _from == null:
			_almond_burn = maxf(_almond_burn, 2.0)
		if _burster_state == "dormant":
			_trigger_burst(float(def.get("dmg", 9)), true)
			_burster_state = "chase"
			body_root.rotation.x = 0.0
	elif kind == "luckycrane":
		var atk_node: Node3D = _from if _from is Node3D else _nearest_player()
		for e in get_tree().get_nodes_in_group("entities"):
			if is_instance_valid(e) and e.get("kind") == "luckycrane":
				if global_position.distance_to(e.global_position) <= 15.0:
					e.call("alert_crane_swarm", atk_node)
	elif kind == "human":
		state = "flee"
		_flee_timer = randf_range(6.0, 10.0)
		speed_mult = 3.0 / float(def.get("speed", 1.5))
	_play_entity_growl(2.0, 1.25)
	if hp <= 0.0:
		die()

func splash_almond() -> void:
	# 爆炸本身是巨响：给 20 米内的玩家打上 loud 标记（笑魇据此扑击）
	var near := _nearest_player()
	if near != null and _dist(near) < 20.0:
		near.set_meta("loud_until", Time.get_ticks_msec() + 4000)
	# 笑魇例外：Wikidot 原文没写杏仁水对它有任何作用（对症的是 Object 3
	# 驱笑剂），所以杏仁水炸弹对它无效，这里直接返回。
	if kind == "smiler":
		return
	# 爆裂者（Entity 11）：极怕杏仁水，接触造成严重灼伤——进入灼烧状态
	# （每秒 25 点、后退），持续泼溅刷新计时。普通击杀概率不适用。
	if kind == "burster":
		_almond_burn = maxf(_almond_burn, 2.0)
		Game.msg(L.t("burster_burn"), Color(0.75, 0.95, 0.6))
		_repel(2.5)
		return
	if not def.get("hostile", false):
		return
	if def.get("almond_kill", false) and randf() < 0.45:
		die()
	else:
		_repel(12.0)

func die() -> void:
	if kind == "burster":
		_trigger_burst(float(def.get("dmg", 9)) * 0.5, true)
	if kind == "partygoer" and not _pg_regenerated:
		# 派对客（Entity 67）第一次被打倒：留尸体躺原地，30 秒内没人火化
		# 就以 50% 血量再生一次。原文：尸体必须彻底火化，才能阻止再生。
		dead = true
		_pg_corpse = true
		_pg_corpse_t = float(def.get("regen_time", 30.0))
		_pg_burn = 0.0
		_grab_target = null
		_grab_t = 0.0
		velocity = Vector3.ZERO
		visible = true
		_pg_lie_down(true)
		_play_entity_death()
		Game.msg(L.t("partygoer_down"), Color(1.0, 0.75, 0.5))
		return
	if kind == "party_host":
		# 首领死了：松口、收起缎带、周围的派对客不再围着它转
		_end_drag(false)
		_release_swarm()
		Game.msg(L.t("party_host_dead"), Color(0.9, 0.82, 0.7))
	_play_entity_death()
	dead = true
	visible = false
	set_physics_process(false)
	await get_tree().create_timer(0.4).timeout
	queue_free()

func _repel(dist: float) -> void:
	# 驱笑剂（Object 3）：Wikidot 原文——直接接触能让笑魇从视野里消失，
	# 再没有回来过。游戏里消失 60 秒。调用来源只有两种：
	# smiler_spray（驱笑剂）传 10.0，灭火器喷脸传 6.0；只认前者。
	if kind == "smiler" and dist >= 10.0:
		_smiler_vanish = 60.0
		_smiler_retreat = 0.0
		visible = false
		Game.msg(L.t("smiler_vanish"), Color(0.7, 0.8, 1.0))
		return
	# 钉死在原地的实体（窗户、骨盗、派对之主）不吃击退，否则会被杏仁水
	# 泼到墙外面去。
	if def.get("static_form", false):
		return
	var p := _nearest_player()
	if p == null:
		return
	var dir := (global_position - p.global_position)
	dir.y = 0
	dir = dir.normalized() * dist
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl and lvl.has_meta("walk_points"):
		var pts: Array = lvl.get_meta("walk_points")
		var best := global_position
		var bd := 0.0
		for i in range(10):
			var c: Vector3 = pts[randi() % pts.size()]
			var d := c.distance_to(p.global_position)
			if d > bd:
				bd = d
				best = c
		global_position = best
	else:
		global_position += dir

# ---- 互动 ----

## 按状态挑台词：附近有敌对实体 -> 恐惧；玩家重伤 -> 关心；否则闲聊
var _last_human_line := ""

func _human_line_pool(p) -> Array:
	if p != null:
		var hpv = p.get("hp")
		if hpv != null and float(hpv) < 40.0:
			return ["human_dialog_hurt", "human_dialog_hurt2", "human_dialog_hurt3"]
	for e in get_tree().get_nodes_in_group("entities"):
		var ed = e.get("def")
		var is_foe := ed is Dictionary and bool(ed.get("hostile", false))
		if is_instance_valid(e) and e != self and is_foe and global_position.distance_to(e.global_position) < 20.0:
			return ["human_dialog_fear", "human_dialog_fear2", "human_dialog_fear3"]
	return ["human_dialog_idle1", "human_dialog_idle2", "human_dialog_idle3", "human_dialog_idle4", "human_dialog_idle5", "human_dialog_idle6", "human_dialog_idle7", "human_dialog_idle8"]

func ilabel(_p) -> String:
	if def.get("pickup", "") != "":
		return L.tf("interact_pickup", [e_name(kind)])
	if def.get("trader", false):
		return L.t("interact_trader") + " · " + e_name(kind)
	if def.get("humanoid", false) and not def.get("hostile", false):
		return L.t("interact_talk") + " · " + e_name(kind)
	return e_name(kind)

## 无面灵指路（Entity 9）。Wiki 里无面灵大多无害，有时会替流浪者指方向。
## 找最近的出口门或切出点，报方向与距离；两样都没有就直说不知道。
## 被激怒过的无面灵不帮忙。
func _faceling_point(p) -> void:
	if p == null:
		return
	if provoked:
		Game.msg(L.t("faceling_point_angry"), Color(0.85, 0.8, 0.7))
		return
	var best: Node3D = null
	var bd := 1e9
	var is_tear := false
	for n in get_tree().get_nodes_in_group("exit_doors"):
		if n is Node3D:
			var d: float = p.global_position.distance_to((n as Node3D).global_position)
			if d < bd:
				bd = d
				best = n as Node3D
				is_tear = false
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl != null and lvl.get("noclip_mgr") != null:
		for n in (lvl.noclip_mgr as Node).get_children():
			if n is Node3D and n.has_meta("tear_target"):
				var d2: float = p.global_position.distance_to((n as Node3D).global_position)
				if d2 < bd:
					bd = d2
					best = n as Node3D
					is_tear = true
	if best == null:
		Game.msg(L.t("faceling_point_none"), Color(0.8, 0.8, 0.78))
		return
	var dx: float = best.global_position.x - p.global_position.x
	var dz: float = best.global_position.z - p.global_position.z
	var key := "faceling_point_tear" if is_tear else "faceling_point_door"
	var line := L.tf(key, [L.t(_compass_key(dx, dz)), str(int(round(bd)))])
	Game.msg(line, Color(0.85, 0.88, 0.8))

## 世界方向：北 = -Z，东 = +X。返回 lang.gd 里的方向 key。
const COMPASS_KEYS := ["dir_n", "dir_ne", "dir_e", "dir_se", "dir_s", "dir_sw", "dir_w", "dir_nw"]

func _compass_key(dx: float, dz: float) -> String:
	var deg := rad_to_deg(atan2(dx, -dz))
	var idx := int(round(deg / 45.0)) % 8
	if idx < 0:
		idx += 8
	return COMPASS_KEYS[idx]

# ---- 杰瑞（Entity 7）信徒状态 ----

## 摸杰瑞：随机一句传教台词；已是信徒则把计时重置回 90 秒，否则入教。
func _jerry_talk(p: Node3D) -> void:
	var key := "jerry_talk_" + str(randi_range(1, 4))
	Game.msg("「" + e_name(kind) + "」" + L.t(key), Color(0.55, 0.85, 1.0))
	if _believer != null and is_instance_valid(_believer) and _believer == p:
		_believer_left = 90.0
		Game.msg(L.t("jerry_believer_extend"), Color(0.55, 0.85, 1.0))
		return
	_start_believer(p)

func _start_believer(p: Node3D) -> void:
	_believer = p
	_believer_left = 90.0
	_believer_last_sanity = Game.sanity
	Game.msg(L.t("jerry_believer"), Color(0.55, 0.85, 1.0))
	_believer_overlay_make()

## 信徒状态逐帧维护：
##   1. 理智不再自然流失——每帧把小幅度的理智下跌补回去（诱惑）。
##      单帧超过 2 点的下跌是一次性事件（喝液态痛苦、挨打击心智），不补。
##   2. 移动速度 -10%——把玩家水平速度夹到当前档速（走/跑/蹲）的九成。
##   3. 屏幕四边淡蓝描边（挂在 HUD 上，透明度 0.12，见 _believer_overlay_make）。
## 计时结束：理智一次性扣 15，提示「你回过神来」。
func _tick_believer(delta: float) -> void:
	if _believer == null:
		return
	var p := _believer
	var dead_v = p.get("dead")
	if not is_instance_valid(p) or (dead_v != null and bool(dead_v)) or Game.is_creative() or Game.is_spectator():
		_end_believer(false)
		return
	_believer_left -= delta
	if _believer_left <= 0.0:
		_end_believer(true)
		return
	# 抵消自然流失
	var cur := Game.sanity
	var drop := _believer_last_sanity - cur
	if drop > 0.0 and drop < 2.0:
		Game.add_stat("sanity", drop)
	_believer_last_sanity = Game.sanity
	# 移动 -10%：夹水平速度（走/跑/蹲三档常量从玩家脚本里取）
	_clamp_player_speed(p, 0.9)

func _end_believer(penalty: bool) -> void:
	_believer = null
	if _believer_overlay != null and is_instance_valid(_believer_overlay):
		_believer_overlay.queue_free()
	_believer_overlay = null
	if penalty:
		Game.add_stat("sanity", -15.0)
		Game.msg(L.t("jerry_come_to"), Color(0.7, 0.8, 1.0))

## 信徒视觉：HUD 上加一圈淡蓝描边（四条 ColorRect，透明度 0.12）。
## 规矩是不改 hud.gd，运行时直接往 HUD 节点下挂子节点。
func _believer_overlay_make() -> void:
	if _believer_overlay != null and is_instance_valid(_believer_overlay):
		return
	var hud = get_tree().get_first_node_in_group("hud")
	if hud == null or not (hud is Control):
		return
	var box := Control.new()
	box.name = "JerryBelieverOverlay"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	var blue := Color(0.3, 0.5, 1.0, 0.12)
	var strips := [
		[Control.PRESET_TOP_WIDE, "offset_bottom", 26.0],
		[Control.PRESET_BOTTOM_WIDE, "offset_top", -26.0],
		[Control.PRESET_LEFT_WIDE, "offset_right", 26.0],
		[Control.PRESET_RIGHT_WIDE, "offset_left", -26.0],
	]
	for s in strips:
		var r := ColorRect.new()
		r.color = blue
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(r)
		r.set_anchors_preset(s[0])
		r.set(s[1], s[2])
	hud.add_child(box)
	box.move_to_front()
	_believer_overlay = box

func _exit_tree() -> void:
	# 杰瑞被回收（切层等）时收尾信徒状态：摘掉描边，不扣那 15 点。
	if kind == "jerry" and _believer != null:
		_end_believer(false)

func interact(_p) -> void:
	if def.get("pickup", "") != "":
		var itm := str(def.get("pickup", ""))
		var left: int = _p.give(itm, 1, {})
		if left <= 0:
			Audio.play_at_player("world/pickup_1")
			queue_free()
		else:
			Game.msg(L.t("inv_full"), Color(1, 0.8, 0.6))
		return
	if def.get("trader", false):
		get_tree().call_group("ui", "open_trade", trade_key, e_name(kind))
	elif kind == "faceling":
		_faceling_point(_p)
	elif kind == "human":
		var pool := _human_line_pool(_p)
		var line_key: String = pool[randi() % pool.size()]
		if line_key == _last_human_line and pool.size() > 1:
			line_key = pool[(pool.find(line_key) + 1) % pool.size()]
		_last_human_line = line_key
		Game.msg("「" + e_name(kind) + "」" + L.t(line_key), Color(0.92, 0.88, 0.78))

# ---- 网络镜像 ----

func net_apply(pos: Vector3, _yaw: float, _st: int) -> void:
	global_position = global_position.lerp(pos, 0.35)
	rotation.y = lerp_angle(rotation.y, _yaw, 0.35)
