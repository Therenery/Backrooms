// 游戏内置 wiki 阅读器（Object 93 "后室第一台便携式数字计算机"）。
// 页面内容是便于游玩时查阅的简要说明，不是逐字引用。每条都附有来源链接，方便核对完整页面。
// Wiki 页面依 CC BY-SA 3.0 发布；来源与许可信息保留在本阅读器中。

export interface WikiEntry {
  title: string;
  source: string; // wikidot 页面 slug
  url: string;
  text: string;
}

export const LEVEL_WIKI: Record<string, WikiEntry> = {
  L0: {
    title: 'Level 0 - "Threshold"',
    source: 'backrooms-wiki / level-0',
    url: 'https://backrooms-wiki.wikidot.com/level-0',
    text:
      '荧光灯嗡鸣的黄色迷宫，地面铺着潮湿的粗织地毯。走廊会在你转开视线后改变，标记和路线不可靠。\n' +
      '生存难度为 Class 1。是否存在实体尚未确认；有人报告看见远处的人影，但没有直接证据。\n' +
      '常见入口是从现实中跌出。出口：找到一面闪烁的墙，穿过去进入 Level 1。\n' +
      '地毯可能浸有杏仁水、液态痛苦等液体；地毯不能食用，液体也不一定安全。',
  },
  L1: {
    title: 'Level 1 - "The Habitable Zone"',
    source: 'backrooms-wiki / level-1',
    url: 'https://backrooms-wiki.wikidot.com/level-1',
    text:
      '"一片荒芜的停车结构，望不到头的混凝土。头顶管道随机传来金属敲击声，地面上有零散的液体。\n' +
      '……我曾指望那面闪烁的墙送我回家——没有。但有人在贴满笔记的房间里写道：去找那些看起来奇怪的墙。"\n' +
      '（现行重写版正文与第一人称记述。）\n' +
      '本层是"闪烁的墙 = 切出入口"这一设定在本作中的相关页面。',
  },
  L2: {
    title: 'Level 2 - "Abandoned Utility Halls"',
    source: 'backrooms-wiki / level-2',
    url: 'https://backrooms-wiki.wikidot.com/level-2',
    text:
      '无尽的维修通道，走廊常以 45 度转向，墙边布满机器、管线和电线；灯光不均，有些区域会陷入黑暗。未上锁的异常门是常见出口。\n' +
      '常见去向包括 Level 1、Level 3 和 Level 4。游戏已改为通过走廊中的门进入这三层；其他特殊门和通往更多层级的出口尚未制作。',
  },
  L3: {
    title: 'Level 3 - "Electrical Station"',
    source: 'backrooms-wiki / level-3',
    url: 'https://backrooms-wiki.wikidot.com/level-3',
    text:
      '"最初的 4000 英里是电线横飞的漆黑隧道。"\n' +
      '周期性"紫化"（Purpification）：雾与底光整段发紫。\n' +
      '资源富集：杏仁水、苦痛汁液（液态痛苦）、火盐、皇家口粮均可在此捡到（Wiki），但 M.E.G. 仍视其为高危层。\n' +
      '出口：电梯/继续深入 → Level 4；偶尔退回 Level 2。',
  },
  L4: {
    title: 'Level 4 - "Abandoned Office"',
    source: 'backrooms-wiki / level-4',
    url: 'https://backrooms-wiki.wikidot.com/level-4',
    text:
      '一座几乎完全搬空的办公楼。杏仁水在全后室最高频出现于此（饮水机、售货机、喷泉）。\n' +
      '本层几乎无实体：仅见 Hound 与 Duller。部分窗户被涂黑——没涂黑的窗户不是窗，是 Entity 2 本身：陷阱，绝对不要碰。\n' +
      '出口：办公室式楼梯/电梯 → Level 5、Level 6，偶尔回 Level 3。"和一切后室出口一样，一旦失去视线，它们可能消失。"\n' +
      '（所以本作的切出点在 4 层活得更短、消失得更随机。）',
  },
  L5: {
    title: 'Level 5 - "Terror Hotel"',
    source: 'backrooms-wiki / level-5',
    url: 'https://backrooms-wiki.wikidot.com/level-5',
    text:
      '无限延伸的酒店，布置和家具大多来自 1920 至 1930 年代。主厅有红木色与金色壁纸、古董家具和随机播放的爵士乐。\n' +
      '锅炉房里有高温、蒸汽和机器；本层还记录了大量死亡飞蛾，以及猎犬、窃皮者等实体。\n' +
      '出口方式包括 Level 3 的电梯、回 Level 4 的楼梯、深入锅炉房前往 Level 6，以及一扇深色木门通往 Level 9。',
  },
  L6: {
    title: 'Level 6 - "Lights Out"',
    source: 'backrooms-wiki / level-6',
    url: 'https://backrooms-wiki.wikidot.com/level-6',
    text:
      '完全黑暗。任何光源在本层不起作用。隔音室般的死寂，只有自己的脚步与幻听（窸窣、呼吸、耳语）。\n' +
      '"调查至今未发现任何实体，但很少有人离开这一层。"\n' +
      '出口（来源页面提到）："向足够深处探索可找到通往 Level 7 的楼梯下行。找到它最容易的办法，是听微弱的水浪声。"\n' +
      '——本作照做：面朝浪声方向一直走。',
  },
  L7: {
    title: 'Level 7 - "Thalassophobia"',
    source: 'backrooms-wiki / level-7',
    url: 'https://backrooms-wiki.wikidot.com/level-7',
    text:
      'Level 7 的入口是一间位于海面上方的房间，楼梯从 Level 6 通来；房门外是深不见底的海洋。\n' +
      'Wiki 当前页面记录了两种危险实体：Thing On Level 7 和 Tiny。离开方式包括海底洞穴通往 Level 8，以及海床石台上的木门通往 Level 9。\n' +
      '本作目前只接入 Level 8 与 Level 9，海底区域、两种实体和门的位置仍待制作。',
  },
  L8: {
    title: 'Level 8 - "Cave Systems"',
    source: 'backrooms-wiki / level-8',
    url: 'https://backrooms-wiki.wikidot.com/level-8',
    text:
      '潮湿的天然岩洞群，黑暗、回声、会掉落的顶石。Almond Water 可自然形成，稀有物"瓶装闪电"亦产于此。\n' +
      '出口（Wiki）："在 Level 8 随机掉穿地板"是进入 Level 9 的主要方式——\n' +
      '本作的切出点在洞穴大量长在地面上：踩上错位贴图就是"掉下去"。',
  },
  L9: {
    title: 'Level 9 - "The Suburbs"',
    source: 'backrooms-wiki / level-9',
    url: 'https://backrooms-wiki.wikidot.com/level-9',
    text:
      '永夜的郊区街道。"Level 6 的上头版"——对心智的侵蚀极强（"脑子里像电视雪花"）。\n' +
      '入口：从 Level 8 掉穿地板。\n' +
      '出口（来源页面提到）："跟着带箭头的路牌走 100~200 英里，会到达 Level 11——前提是你在跟着牌子走。"\n' +
      '——本作按里程比例缩放为 340 米：橙色的箭头牌永远出现在你北边的街上。',
  },
  L10: {
    title: 'Level 10 - "Bumper Crop"',
    source: 'backrooms-wiki / level-10',
    url: 'https://backrooms-wiki.wikidot.com/level-10',
    text:
      '阴天的麦田和大麦地，田块之间有树篱、土路、湖泊和农用建筑。湖水可饮用；田土一米以下有会突然涌出的虫子。\n' +
      '出口：沿土路走很久可能到 Level 11；找到麦田中的油菜花丛并走进去会到 Level 184；游进湖里可能通往水域层级。\n' +
      '本作目前只实现了通往 Level 11 的步行路线；Level 184 和水域出口尚未加入。',
  },
  L11: {
    title: 'Level 11 - "The City That Never Sleeps"',
    source: 'backrooms-wiki / level-11',
    url: 'https://backrooms-wiki.wikidot.com/level-11',
    text:
      '一座空城，住宅、办公室、商店和工厂等建筑按街区分布。约三分之一的建筑无法进入；可进入的建筑内部通常只有少量家具。\n' +
      '城市会自行生产电力、水和物资；许多物品只会在无人注视时从一处切出、在另一处出现。这里实体较少。\n' +
      '页面称 Level 11 是后室的非正式枢纽，但各种出口仍需按具体地点核对；本作尚未完成专属出口。',
  },
  L37: {
    title: 'Level 37 - "Sublimity"',
    source: 'backrooms-wiki / level-37',
    url: 'https://backrooms-wiki.wikidot.com/level-37',
    text:
      '白色瓷砖铺成相互连通的泳池和走廊，水温温和，水面一直有轻微波纹。水里含有泻盐和其他未知成分；浸泡有放松、缓解身体疼痛的作用。\n' +
      '声音会变闷、突然减弱。页面称本层没有实体或其他流浪者记录。\n' +
      '已知出口通往 Level 130、Level 43 和 Level 233；这些层级尚未加入本作，因此当前没有已实现的出口。',
  },
  L94: {
    title: 'Level 94 - "Motion"',
    source: 'backrooms-wiki / level-94（另见各镜像站）',
    url: 'https://backrooms-wiki.wikidot.com/level-94',
    text:
      '定格动画质感的小镇、草坡和漂浮城堡。镇中心的喷泉是杏仁水，白天安全；天黑后会出现动画、笑脸者、猎犬等实体。\n' +
      '进入方式：从 Level 601 脱身后抵达 The Hub，再进入随机出现、会慢慢合拢的地洞。\n' +
      '离开方式：通过动画之王的试炼，或找到通往 Level 7、Level 9 或 Level 53 的房屋。本作的地洞与 Level 7、9 路线已做简化，Level 53 和试炼尚未实装。',
  },
  HUB: {
    title: 'The Hub',
    source: 'backrooms-wiki / the-hub',
    url: 'https://backrooms-wiki.wikidot.com/the-hub',
    text:
      'The Hub 是昏暗的地下隧道网络，道路两旁有大型混凝土门，门上刻着无法辨认的符号，并没有楼层编号。\n' +
      '大多数门需要对应的 Level Key 才能打开。进入某个层级后，门和使用过的钥匙会消失。\n' +
      '本作目前没有做钥匙系统；Level 94 的地面入口也只做了简化版本。',
  },
  FUN: {
    title: 'Level Fun =)',
    source: 'backrooms-wiki / level-fun（已删档，据存档镜像）',
    url: 'https://backrooms-wiki.wikidot.com/archived:level-fun',
    text:
      '"本层是安全的 =)" "这里的所有人都想和你成为朋友 =)"——以上条目正是 Partygoer 学会伪造 wiki 之后写的。\n' +
      '派对厅、气球、彩带，蛋糕的原料不要问。Partygoer 会唱歌谣接近你；答应任何邀请都会永远留在派对上。\n' +
      '逃生通道真实存在：Level 4 方向。以及——他们跑不过你，单挑打不过一个成年男人（Entity 67 正文）。',
  },
  LEX: {
    title: 'Level ! - "Run For Your Life"',
    source: 'backrooms-wiki / level-exclaim',
    url: 'https://backrooms-wiki.wikidot.com/level-exclaim',
    text:
      '红色警报灯扫过的无限走廊。"跑。别回头。"\n' +
      '有零星的安全点（亮灯的凹室）——它们不进灯下。安全点是喘息，不是终点。',
  },
};

export const ENTITY_WIKI: WikiEntry[] = [
  {
    title: 'Entity 2 - "Windows"',
    source: 'backrooms-wiki / entity-2',
    url: 'https://backrooms-wiki.wikidot.com/entity-2',
    text: '活窗。它们用"窗外的景色"邀请你伸手。被涂黑的窗是安全的；没涂黑的不是窗，是嘴。',
  },
  {
    title: 'Entity 3 - "Smilers"',
    source: 'backrooms-wiki / entity-3',
    url: 'https://backrooms-wiki.wikidot.com/entity-3',
    text:
      '只在完全的黑暗中出现：一双眼睛和一个笑。会模仿亲友的声音引诱你关灯。\n' +
      '怕光。它们不会主动穿过光亮，也"没有实体可让你打"——武器无效，只有光源和驱笑剂。',
  },
  {
    title: 'Entity 5 - "Clumps"',
    source: 'backrooms-wiki / entity-5',
    url: 'https://backrooms-wiki.wikidot.com/entity-5',
    text: '一坨纠缠的人形体团，行动缓慢，只在人多的通道里出现。它们不追你，它们只是最终会挤到你这条路上。',
  },
  {
    title: 'Entity 6 - "Dullers"',
    source: 'backrooms-wiki / entity-6',
    url: 'https://backrooms-wiki.wikidot.com/entity-6',
    text:
      '瘦高的无面人形，温和，几乎不移动。它的存在本身让你不安：靠近时理智被无声抽走。\n' +
      '没有攻击记录。驱走它的唯一方法是让它自己觉得无聊。',
  },
  {
    title: 'Entity 7 - "Jerry"',
    source: 'backrooms-wiki / entity-7',
    url: 'https://backrooms-wiki.wikidot.com/entity-7',
    text:
      '"该死的丑鹦鹉。"\n' +
      '一只形似风信子金刚鹦哥的蓝鸟，主要活动在 Level 1/2/3。碰到它就会陷入短暂的恍惚，回过神来你已经向它行礼，随后成为"Jerry 信徒"（Level 274 的常驻人口）。\n' +
      '可用葵花籽或杏仁水驯服。跑得过它的一切（它是鸟，不是猎手）。被它逮住之前逃跑，据报告会导致你被 no-clip 进地里。',
  },
  {
    title: 'Entity 67 - "Partygoers" =)',
    source: 'backrooms-wiki / entity-67',
    url: 'https://backrooms-wiki.wikidot.com/entity-67',
    text:
      '明黄、红或绿的皮面人形，脸上刻着卡通式的笑容。高智力，会运营机械，会伪造 wiki 条目（"Level Fun"就是它们的诱饵）。\n' +
      '手臂末端是可以套住人头的开口齿环——被"贴住"的人会缓慢变成它们的一员。成群行动，善用网。\n' +
      '但原文承认：成年个体体能约等于成年人类：跑不远、冲刺会累倒、单挑可以被打退。别答应任何派对邀请。',
  },
  {
    title: '"Animations"（Level 94 夜行体）',
    source: 'backrooms-wiki / level-94',
    url: 'https://backrooms-wiki.wikidot.com/level-94',
    text: '入夜后才存在的卡通造物：大牙、利爪、橡胶管动作。它们猎"看起来不像动画"的东西——也就是你。街灯下安全。',
  },
];

export const OBJECT_WIKI: WikiEntry[] = [
  {
    title: 'Object 1 - "Almond Water"',
    source: 'backrooms-wiki / object-1',
    url: 'https://backrooms-wiki.wikidot.com/object-1',
    text: '杏仁水：后室最通用的"药"。补充水分、缓解精神侵蚀、抑制部分实体。味道像旧地毯上蒸发的杏仁糖。本层随机出现在地面/台面，捡起随取随饮。',
  },
  {
    title: 'Object 3 - "驱笑剂 (Gigglerbane)"',
    source: 'backrooms-wiki-cn / object-3（英文版修订中）',
    url: 'http://backrooms-wiki-cn.wikidot.com/object-3',
    text: '对付"笑"的喷雾：Smiler 与 Partygoer 均厌恶其气味，喷过之后短时间内它们会避开你。对无面者无效（它本来就不笑）。',
  },
  {
    title: 'Object 15 - "Fire Salt / 火盐"',
    source: 'backrooms-wiki-cn / object-15',
    url: 'http://backrooms-wiki-cn.wikidot.com/object-15',
    text:
      '橙红色晶体，比杏仁水与液态痛苦更稀有，附着在 Level 1/2/3/26 的石面与混凝土上。捏碎或摔碎即高温爆燃——可用于防身的物品。\n' +
      '警告：高活性，有概率在你口袋里直接炸。严禁带入可燃气体多的层。',
  },
  {
    title: 'Object 16 - "Royal Ration / 皇家口粮"',
    source: 'backrooms-wiki-cn / object-16',
    url: 'http://backrooms-wiki-cn.wikidot.com/object-16',
    text: '一种白色凝胶食品。一勺顶三顿正餐。"我吃过的最好吃的东西"——且吃过一瓶的人会狂热地想要下一瓶。化学检测排除成瘾药物成分（检测后样品经常失踪）。',
  },
  {
    title: 'Object 48 - "Liquid Pain / 液态痛苦"',
    source: 'backrooms-wiki / object-48',
    url: 'https://backrooms-wiki.wikidot.com/object-48',
    text:
      '半透明红色酸液。杏仁水的恶性变体：氢氰酸与氯化钾在"Liminal Echo"下的随机反应产物。\n' +
      '摄入后约 3 小时死亡（本作按对数缩放），全程烧心、咳血、剧痛。它在远处看起来很像杏仁水——所以看色，别看瓶。',
  },
  {
    title: 'Object 93 - "后室第一台便携式数字计算机！"',
    source: 'backrooms-wiki / object-93',
    url: 'https://backrooms-wiki.wikidot.com/object-93',
    text:
      'P.D.C.：后室改造公司（BRC）1971 年出品的掌上电脑。超硬外壳、孱弱电池、靠 Wi-Fi 接进云端（云端装着的就是这份 wiki）。\n' +
      '你手里这台正在读本层文档。RAM 不足是设计问题，别怪你。看完记得合盖——省电。',
  },
  {
    title: 'Object 100 - "Super Almond Water / 超级杏仁水"',
    source: 'backrooms-wiki-cn / object-100',
    url: 'http://backrooms-wiki-cn.wikidot.com/object-100',
    text: '浓缩杏仁水。理智几乎全量恢复，锚定感显著回冲。稀有——通常是别人不要喝完半瓶的那半。',
  },
];

export const LICENSE_NOTE =
  '以上文本为 backrooms-wiki（backrooms-wiki.wikidot.com 及其 CN 站）条目摘要，\n' +
  '按各页页脚要求以 CC BY-SA 3.0 署名引用；Entity 67 / Level Fun 原条目已删档，据 Backrooms Archives 与站内镜像转录。\n' +
  '游戏内一切机制以原文为准。';
