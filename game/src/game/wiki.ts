// 游戏内置 wiki 阅读器（Object 93 "后室第一台便携式数字计算机"）。
// 文本为 backrooms-wiki（Wikidot 主站/中文站）原文摘要，逐条标注来源页与许可。
// CC BY-SA 3.0 —— 按原站要求署名。原文怎么写的，游戏就怎么做；这里是"原文的窗口"。

export interface WikiEntry {
  title: string;
  source: string; // wikidot 页面 slug
  url: string;
  text: string;
}

export const LEVEL_WIKI: Record<string, WikiEntry> = {
  L0: {
    title: 'Level 0 - "The Lobby"',
    source: 'backrooms-wiki / level-0',
    url: 'http://backrooms-wiki.wikidot.com/level-0',
    text:
      '单调的黄色房间、潮湿的地毯、永不停歇的荧光灯蜂鸣，以及"闻起来像旧杏仁水"般的霉味。\n' +
      '生存难度 Class 0：安全、稳定、无实体（"偶尔有目击报告，但极罕见"）。\n' +
      '入口：无（"每个人最终都会出现在这里"）。出口：no-clip 穿墙或天花板进入 Level 1；\n' +
      '有裂缝的地面通往更深处。少数发红的异常墙会把人送进 Level !。\n' +
      '——灯下现实最结实；越暗的角落，贴图越容易翘起来。',
  },
  L1: {
    title: 'Level 1 - "The Habitable Zone"',
    source: 'backrooms-wiki / level-1',
    url: 'http://backrooms-wiki.wikidot.com/level-1',
    text:
      '"一片荒芜的停车结构，望不到头的混凝土。头顶管道随机传来金属敲击声，地面上有零散的液体。\n' +
      '……我曾指望那面闪烁的墙送我回家——没有。但有人在贴满笔记的房间里写道：去找那些看起来奇怪的墙。"\n' +
      '（现行重写版正文与第一人称记述。）\n' +
      '本层是"闪烁的墙 = 切出入口"这一设定在本作中的正典出处。',
  },
  L2: {
    title: 'Level 2 - "Pipe Dreams"',
    source: 'backrooms-wiki / level-2',
    url: 'http://backrooms-wiki.wikidot.com/level-2',
    text:
      '幽闭的管线迷宫，高温、黑暗、蒸汽。有 Clump（肿块）、Hound（猎犬）、Wretch（溃行者）、Smiler（笑脸者）出没。\n' +
      '出口：深入隧道可至 Level 3；"在 Level 2 找到一扇没有上锁的门"通往 Level 4（canon 原文，本作把门实现为贴在门面上的贴图错位）。',
  },
  L3: {
    title: 'Level 3 - "Electrical Station"',
    source: 'backrooms-wiki / level-3',
    url: 'http://backrooms-wiki.wikidot.com/level-3',
    text:
      '"最初的 4000 英里是电线横飞的漆黑隧道。"\n' +
      '周期性"紫化"（Purpification）：雾与底光整段发紫。\n' +
      '资源富集：杏仁水、苦痛汁液（液态痛苦）、火盐、皇家口粮均可在此捡到（canon），但 M.E.G. 仍视其为高危层。\n' +
      '出口：电梯/继续深入 → Level 4；偶尔退回 Level 2。',
  },
  L4: {
    title: 'Level 4 - "Abandoned Office"',
    source: 'backrooms-wiki / level-4',
    url: 'http://backrooms-wiki.wikidot.com/level-4',
    text:
      '一座几乎完全搬空的办公楼。杏仁水在全后室最高频出现于此（饮水机、售货机、喷泉）。\n' +
      '本层几乎无实体：仅见 Hound 与 Duller。部分窗户被涂黑——没涂黑的窗户不是窗，是 Entity 2 本身：陷阱，绝对不要碰。\n' +
      '出口：办公室式楼梯/电梯 → Level 5、Level 6，偶尔回 Level 3。"和一切后室出口一样，一旦失去视线，它们可能消失。"\n' +
      '（所以本作的切出点在 4 层活得更短、消失得更随机。）',
  },
  L5: {
    title: 'Level 5 - "Terror Hotel"',
    source: 'backrooms-wiki / level-5',
    url: 'http://backrooms-wiki.wikidot.com/level-5',
    text:
      '无限延伸的 1930 年代酒店，红木墙裙金箔壁纸，老式留声机随机放爵士。干净得反常——污渍出现几分钟后自行消失。\n' +
      '墙另一边传来远处的派对人声；有人被拍肩；画里的眼睛在看着你（本层 Duller 密度最高的正典依据）。\n' +
      '电梯可去 1–382 层：1–12 只换走廊，13 以上"死亡或消失"。\n' +
      '出口：锅炉房 → Level 6。',
  },
  L6: {
    title: 'Level 6 - "Lights Out"',
    source: 'backrooms-wiki / level-6',
    url: 'http://backrooms-wiki.wikidot.com/level-6',
    text:
      '完全黑暗。任何光源在本层不起作用。隔音室般的死寂，只有自己的脚步与幻听（窸窣、呼吸、耳语）。\n' +
      '"调查至今未发现任何实体，但很少有人离开这一层。"\n' +
      '出口（canon 原文）："向足够深处探索可找到通往 Level 7 的楼梯下行。找到它最容易的办法，是听微弱的水浪声。"\n' +
      '——本作照做：面朝浪声方向一直走。',
  },
  L7: {
    title: 'Level 7 - "Thalassophobia"',
    source: 'backrooms-wiki / level-7',
    url: 'http://backrooms-wiki.wikidot.com/level-7',
    text:
      '被淹没的无限大厅。危险不是实体，是黑暗的水、与水下比房间更大的轮廓。\n' +
      '深处干涸的隧道通往洞穴系统（Level 8）。本作水位压到胸口高度以保留涉水行走。',
  },
  L8: {
    title: 'Level 8 - "Cave Systems"',
    source: 'backrooms-wiki / level-8',
    url: 'http://backrooms-wiki.wikidot.com/level-8',
    text:
      '潮湿的天然岩洞群，黑暗、回声、会掉落的顶石。Almond Water 可自然形成，稀有物"瓶装闪电"亦产于此。\n' +
      '出口（canon）："在 Level 8 随机掉穿地板"是进入 Level 9 的主要方式——\n' +
      '本作的切出点在洞穴大量长在地面上：踩上错位贴图就是"掉下去"。',
  },
  L9: {
    title: 'Level 9 - "The Suburbs"',
    source: 'backrooms-wiki / level-9',
    url: 'http://backrooms-wiki.wikidot.com/level-9',
    text:
      '永夜的郊区街道。"Level 6 的上头版"——对心智的侵蚀极强（"脑子里像电视雪花"）。\n' +
      '入口：从 Level 8 掉穿地板。\n' +
      '出口（canon 原文）："跟着带箭头的路牌走 100~200 英里，会到达 Level 11——前提是你在跟着牌子走。"\n' +
      '——本作按里程比例缩放为 340 米：橙色的箭头牌永远出现在你北边的街上。',
  },
  L10: {
    title: 'Level 10 - "Bumper Crop"',
    source: 'backrooms-wiki / level-10',
    url: 'http://backrooms-wiki.wikidot.com/level-10',
    text:
      '无边的麦田与麦田间的土路。永远是阴天正午，偶有细雨与风。麦子安全可食，M.E.G. 因其无营养而停止采购。\n' +
      '"我抓了一把麦子看它腐烂——它一点都没有烂。"\n' +
      '出口（现行版）：找到混在麦浪里的油菜花丛，走进去 → Level 184（本作未实装 184，花丛附近偶有其他层的错贴）。',
  },
  L11: {
    title: 'Level 11 - "The City That Never Sleeps"',
    source: 'backrooms-wiki / level-11',
    url: 'http://backrooms-wiki.wikidot.com/level-11',
    text:
      '空荡的都市，Class 2：安全、低实体。楼体"与其说是建筑，不如说更像高耸的混凝土峭壁"，1/3 不可摧毁不可进入，窗户是不透的深色镜面。\n' +
      '城市自给自足：物资在无人注视时靠 no-clip 流动；商店永远有货（本层杏仁水最充足）。\n' +
      '"后室的非正式枢纽"——出入口多到无人能尽知：本层每一面 glitch 墙都通向任意层。',
  },
  L37: {
    title: 'Level 37 - "Sublimity"',
    source: 'backrooms-wiki / level-37',
    url: 'http://backrooms-wiki.wikidot.com/level-37',
    text:
      '"你感到一阵平静。" 无限相通的白色瓷砖泳池群，水恒常微澜。\n' +
      '水中检出 Epsom 盐（硫酸镁）与未知化合物：长时间浸泡本身在治愈你（本作：站水里理智回升）。\n' +
      '声音会被水"压扁"。完全无生命：没有任何实体与其他流浪者的记录。',
  },
  L94: {
    title: 'Level 94 - "Motion"',
    source: 'backrooms-wiki / level-94（另见各镜像站）',
    url: 'http://backrooms-wiki.wikidot.com/level-94',
    text:
      '定格动画风格的乡镇：起伏的绿丘、歪斜的小屋、水塔里装着杏仁水。一切都带"手工搭出来的"颗粒感。\n' +
      '入夜后音乐停止，"动画"（Animations）出现——长着大牙利爪的卡通形象，不为捕食、只为乐趣攻击一切"不像动画"的东西。\n' +
      '夜晚所有房子落锁；对门敲太多次，门会打开伸出一只手。',
  },
  L188: {
    title: 'Level 188 - "The Windows"',
    source: 'backrooms-wiki / level-188',
    url: 'http://backrooms-wiki.wikidot.com/level-188',
    text:
      '一栋有窗的房子。窗外是别的地方的景象——有些你认得。\n' +
      '"走进你认得的那扇窗景"即可离开本层（canon 式出口）：本作把窗景实现为贴在墙面上的错贴面。',
  },
  HUB: {
    title: 'The Hub',
    source: 'backrooms-wiki / the-hub',
    url: 'http://backrooms-wiki.wikidot.com/the-hub',
    text:
      '所有楼层的中转厅：一条无限延伸的明亮大厅，两侧是标着楼层号的门，通向几乎每一层。\n' +
      '安全区：灯永远亮着，理智在这里缓慢恢复。据称通往 Level 94 的入口是"Hub 地面随机出现的长方形洞口"，且洞口会在进入后缓缓合拢。\n' +
      '——本作唯一的"门"层：这里的门是正典，因为 Hub 的全部意义就是门。',
  },
  FUN: {
    title: 'Level Fun =)',
    source: 'backrooms-wiki / level-fun（已删档，据存档镜像）',
    url: 'http://backrooms-wiki.wikidot.com/archived:level-fun',
    text:
      '"本层是安全的 =)" "这里的所有人都想和你成为朋友 =)"——以上条目正是 Partygoer 学会伪造 wiki 之后写的。\n' +
      '派对厅、气球、彩带，蛋糕的原料不要问。Partygoer 会唱歌谣接近你；答应任何邀请都会永远留在派对上。\n' +
      '逃生通道真实存在：Level 4 方向。以及——他们跑不过你，单挑打不过一个成年男人（Entity 67 正文）。',
  },
  LEX: {
    title: 'Level ! - "Run For Your Life"',
    source: 'backrooms-wiki / level-exclaim',
    url: 'http://backrooms-wiki.wikidot.com/level-exclaim',
    text:
      '红色警报灯扫过的无限走廊。"跑。别回头。"\n' +
      '有零星的安全点（亮灯的凹室）——它们不进灯下。安全点是喘息，不是终点。',
  },
};

export const ENTITY_WIKI: WikiEntry[] = [
  {
    title: 'Entity 2 - "Windows"',
    source: 'backrooms-wiki / entity-2',
    url: 'http://backrooms-wiki.wikidot.com/entity-2',
    text: '活窗。它们用"窗外的景色"邀请你伸手。被涂黑的窗是安全的；没涂黑的不是窗，是嘴。',
  },
  {
    title: 'Entity 3 - "Smilers"',
    source: 'backrooms-wiki / entity-3',
    url: 'http://backrooms-wiki.wikidot.com/entity-3',
    text:
      '只在完全的黑暗中出现：一双眼睛和一个笑。会模仿亲友的声音引诱你关灯。\n' +
      '怕光。它们不会主动穿过光亮，也"没有实体可让你打"——武器无效，只有光源和驱笑剂。',
  },
  {
    title: 'Entity 5 - "Clumps"',
    source: 'backrooms-wiki / entity-5',
    url: 'http://backrooms-wiki.wikidot.com/entity-5',
    text: '一坨纠缠的人形体团，行动缓慢，只在人多的通道里出现。它们不追你，它们只是最终会挤到你这条路上。',
  },
  {
    title: 'Entity 6 - "Dullers"',
    source: 'backrooms-wiki / entity-6',
    url: 'http://backrooms-wiki.wikidot.com/entity-6',
    text:
      '瘦高的无面人形，温和，几乎不移动。它的存在本身让你不安：靠近时理智被无声抽走。\n' +
      '没有攻击记录。驱走它的唯一方法是让它自己觉得无聊。',
  },
  {
    title: 'Entity 7 - "Jerry"',
    source: 'backrooms-wiki / entity-7',
    url: 'http://backrooms-wiki.wikidot.com/entity-7',
    text:
      '"该死的丑鹦鹉。"\n' +
      '一只形似风信子金刚鹦哥的蓝鸟，主要活动在 Level 1/2/3。碰到它就会陷入短暂的恍惚，回过神来你已经向它行礼，随后成为"Jerry 信徒"（Level 274 的常驻人口）。\n' +
      '可用葵花籽或杏仁水驯服。跑得过它的一切（它是鸟，不是猎手）。被它逮住之前逃跑，据报告会导致你被 no-clip 进地里。',
  },
  {
    title: 'Entity 67 - "Partygoers" =)',
    source: 'backrooms-wiki / entity-67',
    url: 'http://backrooms-wiki.wikidot.com/entity-67',
    text:
      '明黄、红或绿的皮面人形，脸上刻着卡通式的笑容。高智力，会运营机械，会伪造 wiki 条目（"Level Fun"就是它们的诱饵）。\n' +
      '手臂末端是可以套住人头的开口齿环——被"贴住"的人会缓慢变成它们的一员。成群行动，善用网。\n' +
      '但原文承认：成年个体体能约等于成年人类：跑不远、冲刺会累倒、单挑可以被打退。别答应任何派对邀请。',
  },
  {
    title: '"Animations"（Level 94 夜行体）',
    source: 'backrooms-wiki / level-94',
    url: 'http://backrooms-wiki.wikidot.com/level-94',
    text: '入夜后才存在的卡通造物：大牙、利爪、橡胶管动作。它们猎"看起来不像动画"的东西——也就是你。街灯下安全。',
  },
];

export const OBJECT_WIKI: WikiEntry[] = [
  {
    title: 'Object 1 - "Almond Water"',
    source: 'backrooms-wiki / object-1',
    url: 'http://backrooms-wiki.wikidot.com/object-1',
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
      '橙红色晶体，比杏仁水与液态痛苦更稀有，附着在 Level 1/2/3/26 的石面与混凝土上。捏碎或摔碎即高温爆燃——正典防身武器。\n' +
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
    url: 'http://backrooms-wiki.wikidot.com/object-48',
    text:
      '半透明红色酸液。杏仁水的恶性变体：氢氰酸与氯化钾在"Liminal Echo"下的随机反应产物。\n' +
      '摄入后约 3 小时死亡（本作按对数缩放），全程烧心、咳血、剧痛。它在远处看起来很像杏仁水——所以看色，别看瓶。',
  },
  {
    title: 'Object 93 - "后室第一台便携式数字计算机！"',
    source: 'backrooms-wiki / object-93',
    url: 'http://backrooms-wiki.wikidot.com/object-93',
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
