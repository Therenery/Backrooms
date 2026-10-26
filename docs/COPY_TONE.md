# 系统提示文案改造（COPY_TONE）

把系统反馈改成 Minecraft 式功能短句：只说结果，不写身体感受、心理活动、环境氛围和比喻。

## 规则

1. 单条系统提示 ≤ 8 个汉字（含数字、标点）。
2. 能用图标 / 音效 / 数字表达的，优先不用文字。
3. 只报结果，不写过程、感受、比喻，不用感叹号。
4. 禁用「仿佛 / 似乎 / 像是 / 大概 / 也许」。
5. 英文同长度、同直白（`Health +4` / `Empty` / `Got Plank ×2`）。
6. 禁用「不是……而是……」及变体。

豁免（保持原样）：NPC 对话（`human_dialog_*`、`jerry_talk_*`、商人台词）、便签 / 纸条、Wiki 条目、层级介绍、物品 `desc`、菜单 / 设置 / 制作名单 / 按键帮助、难度说明。

统计：`lang.gd` 共动 148 条（改写 109、删除 30、新增 9），另改 12 个脚本里的硬编码提示与氛围文本。

---

## 1. 交互标签

| key | 改前 | 改后（zh / en） |
| --- | --- | --- |
| interact_door_locked | 需要对应的层级钥匙 | 需要层级钥匙 / Needs Level Key |
| interact_door_wrongkey | 这把钥匙不对 | 钥匙不对 / Wrong key |
| interact_bed | 休息（恢复并记录重生点） | 休息 / Rest |
| interact_door_wood | 推开深色木门 | 推开木门 / Push the wooden door |
| interact_signs | 沿指示牌方向走 | 沿指示牌走 / Follow the signs |
| interact_window | 靠近窗户… | 查看窗户 / Check window |

## 2. 消耗反馈

| key | 改前 | 改后（zh / en） |
| --- | --- | --- |
| drank_almond | 杏仁水的味道让你镇定了下来。 | 理智 +30 / Sanity +30 |
| drank_super | 温热的能量流遍全身。你感觉前所未有的好。 | 理智 +100 / Sanity +100 |
| drank_water | （无） | 饱食 +6 / Food +6 |
| drank_lucky | （无） | 理智 +25 / Sanity +25 |
| drank_cashew | 味道像杏仁水……但有什么东西注意到了你。 | 引来实体 / Attracts entities |
| drank_pain | 烧灼般的剧痛吞没了你。 | 生命 -45 / Health -45 |
| ate_royal | 无比满足。伤口在愈合，思绪也清晰了。 | 饱食 +100 / Food +100 |
| ate_food | 稍微不那么饿了。 | 饱食 +35 / Food +35 |
| ate_berries | （无） | 理智 -5 / Sanity -5 |
| bandaged | 你包扎好了伤口。 | 生命 +20 / Health +20 |

## 3. 物品 / 工具 / 放置

| key | 改前 | 改后（zh / en） |
| --- | --- | --- |
| item_empty | 是空的 | 空的 / Empty |
| sprayer_loaded | 已装填：%s（%d 次） | 装填 %s ×%d / Loaded %s ×%d |
| sprayer_empty | 喷雾器空了 | 已空 / Empty |
| lighter_need | 需要打火机点燃 | 需要打火机 / Needs lighter |
| writer_no_wall | 面前没有可以贴的墙 | 没有可贴的墙 / No wall |
| wall_marked | 在墙上画了个 %s | 标记 %s / Marked %s |
| wall_mark_switch | 下一个记号：%s | 记号 %s / Mark %s |
| marker_dry | 这支马克笔没墨了 | 无墨 / Dry |
| ext_use | 嗤——干粉喷了出去 | 喷射 / Spray |
| ext_put_out | 火灭了 | 已灭火 / Fire out |
| ext_empty | 灭火器空了 | 灭火器空 / Empty |
| ext_wall_take | 从墙上取下灭火器 | （删除，拾取提示已由 HUD 负责） |
| use_wood | 木板还算干燥，边缘留着拆解时的撬痕。两片木料加两枚钉子能拼一张简易工作台。 | 工作台材料 / Workbench part |
| use_nails | 半盒铁钉，锈得不算厉害。配两块木料就能钉一张工作台。 | 工作台材料 / Workbench part |
| use_backos | BackOS 启动盘。它只是一套系统——得装进一台机器才能跑起来。 | 需装入电脑 / Needs a computer |
| use_wallet | 几张没用的卡，一点零钱。在这里换不到任何东西，可你还是把它塞回了口袋。 | 无用 / Useless |
| pack_worn | 你背上了双肩包。能多装九格东西了。 | 背包 +9格 / Backpack +9 slots |
| pack_already | 双肩包已经背在身后了。 | 已装备 / Already worn |
| place_table | 工作台摆好了。靠近它再打开物品栏就能用三乘三合成。 | 工作台已放置 / Workbench placed |
| place_no_room | 面前没有能放工作台的地方。 | 空间不足 / No room |
| key_taken | 钥匙入手冰凉，上面刻着看不懂的符号。 | 获得 钥匙 / Got key（代码当前未引用，保留） |

## 4. L0 家具查看文本（全部删除）

只保留交互标签；翻出来的物品由 HUD 拾取提示反馈，查看类家具不再出字。

| key | 改前 | 改后 |
| --- | --- | --- |
| l0_search_cooler | 饮水机早就断水了，接水盘里积着一层灰。 | （删除） |
| l0_search_shelf | 货架上只剩几件没用的杂物。 | （删除） |
| l0_search_crate | 木箱里散着几块木板和半盒钉子。 | （删除） |
| l0_search_box | 纸箱里是受潮的便签和一支笔。 | （删除） |
| l0_search_trash | 垃圾桶空得反常，只有几片碎布。 | （删除） |
| l0_look_wet_floor | 警示牌还立着，地板却早就干了。 | （删除） |
| l0_look_chair | 椅面塌了一块，坐上去大概会响。 | （删除） |
| l0_look_plant | 盆栽是塑料的，叶子上积了灰。 | （删除） |
| l0_search_desk | 抽屉卡死了，只摸出几张纸。 | （删除） |
| l0_look_office_chair | 转椅歪向一边，轮子早就不转了。 | （删除） |
| l0_search_cabinet | 文件柜里全是受潮的空白表格。 | （删除） |
| l0_take_ext | 灭火器还有压力。带上它。 | （删除） |
| l0_search_mop | 桶里的水早干了，拖把硬得像根棍子。 | （删除） |

## 5. 环境氛围 / 幻觉文本（全部删除）

音效与理智效果保留，只删文字条。

| key | 改前 | 改后 |
| --- | --- | --- |
| amb_scream | 远处传来一声长长的惨叫 | （删除） |
| amb_drag | 什么被在地上拖行的声音，由远及近，又消失了 | （删除） |
| amb_thump | 头顶传来沉重的敲击 | （删除） |
| amb_cry | 像是有人在墙后哭 | （删除） |
| amb_phone | 一部公用电话在远处响了两声就断了 | （删除） |
| halluc_whisper | 你听见有人叫你的名字 | （删除） |
| halluc_touch | 有什么拍了拍你的肩膀 | （删除） |
| halluc_stare | 画里的人像在看你 | （删除） |
| halluc_gramophone | 走廊深处飘来极其微弱的爵士乐声… | （删除） |
| halluc_laughter | 隔壁空房间里传出一阵轻蔑的冷笑… | （删除） |
| halluc_footsteps | 走廊的地毯上传来急促又悄无声息的脚步声… | （删除） |
| halluc_behind | 别回头。它就贴在你后颈上吸气。 | （删除） |
| halluc_eye | 走廊壁纸的裂缝里有一只眼睛眨了一下… | （删除） |
| halluc_elevator | 你听到了电梯齿轮疯狂摩擦的尖啸声… | （删除） |
| body_hurt | 伤口又在渗血 | 生命低 / Low health |
| body_tired | 喘不上气 | 体力低 / Low stamina |
| body_hungry | 胃里空得发疼 | 饥饿 / Hungry |
| windows_whisper | 窗户后面有什么在动 | 理智 -8 / Sanity -8 |

## 6. 实体 / 战斗

| key | 改前 | 改后（zh / en） |
| --- | --- | --- |
| party_host_eye | 蛋糕团块正中央的眼睛睁开了，里面是一张嘴。 | 眼睛睁开 / Eye open |
| party_host_drag | 彩色缎带从它嘴里伸出来，缠住你的手臂。 | 被抓住 / Grabbed |
| party_host_struggle | 缎带越收越紧，你被一点点拖向那张嘴。 | 被拖走 / Dragged |
| party_host_devour | 它把你拖进了嘴里。 | 被吞食 / Devoured |
| party_host_dead | 派对之主塌成一摊糖霜，缎带掉在地上。 | 首领已死 / Host dead |
| partygoer_grab | 鳗鱼状手臂缠住了你！被缠满 3 秒就没救了——快跑！ | 被抓住 / Grabbed |
| partygoer_convert | 缠满了。诅咒属超自然，无药可压——你成了派对的一部分。=) | 已被转化 / Converted |
| partygoer_arm_off | 一条鳗鱼状手臂被斩断了！它踉跄硬直——趁现在猛攻头脸！ | 手臂斩断 / Arm severed |
| partygoer_down | 派对客倒下了。原文写得明白：尸体必须彻底火化，否则它会再站起来。 | 倒下 需火化 / Down · cremate |
| partygoer_regen | 没人火化的尸体重新站了起来——这一次它只死一次。 | 尸体再生 / Corpse rises |
| partygoer_cremated | 尸体在火里蜷缩、爆裂，烧成了灰。它不会再起来了。 | 已火化 / Cremated |
| bonethief_locked | 有什么东西盯上你了。骨头开始发麻……八秒内别看它的眼睛。 | 被锁定 8秒 / Locked 8s |
| bonethief_digest | 骨窃得手。骨盗闭上嘴，皮肤转暗，开始消化——一次只能锁一个人，下次还得等。 | 骨被盗 / Bone taken |
| bonethief_lure | （无） | 骨盗诱饵 / Bone Thief lure |
| burster_burn | 杏仁水在它身上烧出大片溃烂，它尖叫着向后缩。 | 爆裂者灼伤 / Burster burned |
| faceling_point_door | 它抬手朝%s指了指：%s 米外有一扇出口门。 | 出口 %s %s米 / Exit %s %sm |
| faceling_point_tear | 它抬手朝%s指了指：%s 米外有一道切出口。 | 切出点 %s %s米 / Tear %s %sm |
| faceling_point_none | 它摊开手摇了摇头。这一层它也不知道该往哪走。 | 不知道 / No idea |
| faceling_point_angry | 它别过头去，不理你。 | 不理你 / Ignores you |
| smiler_beam | 那排牙齿在强光下眯了起来，往后缩了缩。 | 笑魇退缩 / Smiler recoils |
| smiler_vanish | 驱笑剂起效——那排牙齿从视野里融掉了。 | 笑魇消散 / Smiler gone |
| deathmoth_dust | 尘粉让你咳了起来。 | 咳嗽 / Cough |

## 7. 死亡 / 理智 / 重生

| key | 改前 | 改后（zh / en） |
| --- | --- | --- |
| msg_fell_out | 你越过了边界，被送了回来。 | 越界 已返回 / Returned |
| death_cause_entity | 被 %s 杀死了 | 被 %s 杀死 / Killed by %s |
| death_cause_sanity | 理智归零，你在这片黄色里消失了 | 理智归零 / Sanity zero |
| death_cause_starve | 饿死了 | 饿死 / Starved |
| death_cause_pain | 液态痛苦带走了你 | 液态痛苦 / Liquid Pain |
| sanity_low | 墙壁的嗡鸣开始扎根在脑子里… | 理智低 / Sanity low |
| sanity_verylow | 别睡了。别睡了。别睡了。 | 理智极低 / Sanity critical |
| msg_respawn_drop | 你从包里翻出了一件东西，落在了死的地方： | 掉落 / Dropped |
| death_lost | 损失：%s（掉在死亡地点，回去可以捡回） | 掉落 %s / Dropped %s |

## 8. 命令 / 多人

| key | 改前 | 改后（zh / en） |
| --- | --- | --- |
| cmd_unknown | 未知命令：%s。输入 /help 查看帮助。 | 未知命令 %s / Unknown command: %s |
| cmd_no_perm | 只有主机可以这么做 | 仅主机可用 / Host only |
| cmd_summon_ok | 已在眼前生成 %s | 已生成 %s / Summoned %s |
| mp_lan_opened | 已开放，端口 %d。其他玩家可直连你的 IP。 | 已开放 %d / Open on %d |
| mp_kicked | 你已被移出房间 | 被移出 / Kicked |
| mp_reconnecting | 连接中断，正在重连 (%d/%d)… | 重连 %d/%d / Reconnecting %d/%d |
| mp_reconnect_failed | 重连失败，已返回菜单 | 重连失败 / Reconnect failed |

## 9. 目标 / 教程 / 合成

| key | 改前 | 改后（zh / en） |
| --- | --- | --- |
| goal_default | 找墙上闪动的暗块，或者一扇通往上层的门。 | 找闪动暗块或门 / Find the flicker or a door |
| goal_near_tear | 切出点就在附近——直接走进去。 | 走进切出点 / Walk into the tear |
| goal_L0 | 找到墙上闪动的暗块，走进去。这里没有门。 | 找闪动暗块 / Find the flicker |
| goal_L1 | 沿走廊找切出点。阿尔法基地里有水和补给。 | 沿走廊找切出点 / Find the tear |
| goal_L2 | 管道在响。贴着墙走，留意闪动的暗块。 | 贴墙找闪动暗块 / Hug the walls, find the flicker |
| goal_L3 | 别在开阔处久留。切出点偏爱没有灯的角落。 | 找暗处切出点 / Find a tear in the dark |
| goal_L5 | 走廊会重复。留意哪一段和你记忆里的不一样。 | 留意重复走廊 / Watch the repeating halls |
| goal_L6 | 朝海浪声一直走，走够远就能切出去。 | 朝海浪声走 / Follow the waves |
| goal_L9 | 沿着路牌指的方向走。 | 沿路牌走 / Follow the road signs |
| goal_L10 | 沿着土路走，别离开路面。 | 沿土路走 / Follow the dirt road |
| goal_L11 | 这是枢纽。找一扇写着层级编号的门。 | 找编号门 / Find a numbered door |
| goal_L26 | 派对在等你。出口在场地边缘。 | 出口在边缘 / Exit at the edge |
| goal_HUB | 每扇门通向一层。看清楚编号再走进去。 | 按编号选门 / Pick a door by number |
| tuto_stage1 | 先走几步，动动鼠标环顾四周。 | 移动并环顾 / Move and look |
| tuto_stage2 | 准星对准地上的物品，按 [%s] 拾取。 | 对准物品按 [%s] / Aim, press [%s] |
| tuto_stage2b | 按 [%s] 打开背包，看看捡到了什么。 | 按 [%s] 开背包 / Press [%s] for bag |
| tuto_stage3 | 找墙上明灭闪烁的暗块——那就是切出点。左上角的目标行会指路。 | 找闪动暗块 / Find the flicker |
| tuto_stage3b | 暗块就在附近，走进去。 | 走进暗块 / Walk in |
| tuto_skip | F1 跳过引导 | F1 跳过 / F1 skip |
| tuto_done | 会走、会捡、会切层了。剩下的路自己走。 | 引导完成 / Tutorial done |
| recipe_hint | 材料够了，可以合成「%s」了（%s） | 可合成 %s / Craft %s（不再拼接材料名） |
| recipe_need_table | 需要合成台 | （删除：提示不再追加「需工作台」后缀，工作台要求由配方面板显示） |

## 10. 其他系统提示

| key | 改前 | 改后（zh / en） |
| --- | --- | --- |
| sewer_down | 你顺着梯子爬进了下水道 | 进入下水道 / Into the sewer |
| sewer_up | 你爬回了地面 | 回到地面 / Back up |
| warp_tele | 视野一折，你掉进了别的位置 | 传送 / Warped |
| squirt_msg | 噗嗤——水花四溅 | 喷水 / Squirt |
| axe_hit | 你抡起消防斧劈中了 %s | 命中 %s / Hit %s |
| radio_close | 收音机：噼啪声炸成一片——切出点就在这附近！ | 切出点 近 / Tear near |
| radio_mid | 收音机：不起眼的杂音在渐渐变强… | 信号 中 / Signal mid |
| radio_far | 收音机：只有平静的静电 | 无信号 / No signal |
| blackout_start | 嗡的一声——整层的灯都灭了 | 断电 / Lights out |
| blackout_end | 灯光闪烁几下，重新亮了起来 | 来电 / Lights on |
| tar_pit | （硬编码）⚠️ 陷入致命焦油坑！(Hands of Tar) 温度高达 95°C！ | 陷入焦油 / Tar pit |
| time_night | （硬编码）🎞 天黑了。放映开始。 | 夜晚 / Night |
| time_day | （硬编码）☀ 天亮了。 | 白天 / Day |
| travel_l7_stairs | （硬编码）🌊 顺着楼梯深入黑暗……海浪声淹没了一切。 | 进入 L7 / Enter L7 |
| trip_wire | （硬编码）你被一根电线绊倒了……坠入了某个充满食物香气的地方！ / ……你在黑暗中被脚下的细电线绊了一下。 | 绊倒 / Tripped |
| l3999_wish | 你摸了摸那扇发着暖光的门。心愿生效了 | 心愿生效 / Wish granted |
| jerry_believer | 那些话在你脑子里生了根。你成了杰瑞的信徒。 | 成为信徒 / Follower |
| jerry_believer_extend | 你又凑近听了一遍。信念更坚定了。 | 信念加深 / Devotion up |
| jerry_come_to | 你回过神来 | 恢复清醒 / Clear-headed |
| trade_thanks | 成交愉快。 | 成交 / Deal |
| door_glyphs | （门上的符号无法辨认） | 符号不清 / Unreadable |
| shelf_restocked | 货架在你转身时悄悄补满了 | 货架已补满 / Shelf restocked |
| hole_closing | 地洞正在缓慢合拢 | 地洞关闭 / Hole closed |
| safe_here | 灯光下是安全的。它们不敢进来。 | 灯光安全 / Safe in light |
| faded_away | 你淡出了这一刻。 | 淡出 / Faded |
| hud_travel_waves | 🌊 海浪声越来越近了… | 🌊 海浪声近 / 🌊 Waves near |
| pc_disk_full | 磁盘已满，写不进去 / Disk full — write rejected | 磁盘已满 / Disk full |
| pc_no_net | 无法连接外部网络（后室的 Wi-Fi 只会去它想去的地方） / No uplink (Backrooms Wi-Fi goes where it wants) | （删除，代码无引用） |
| cmd_no_item | 没有这个物品：%s / No such item: %s | 无此物品 %s / No item: %s |
| cmd_no_level | 没有这个层级：%s / No such level: %s | 无此层级 %s / No level: %s |
| cmd_tp_no_target | 没找到目标：%s / No such target: %s | 无目标 %s / No target: %s |

## 11. 脚本内硬编码

| 文件:位置 | 改前 | 改后 |
| --- | --- | --- |
| `core/net.gd` 服务器满提示 | 服务器已满，请稍后再试 / Server is full, try again later | 服务器已满 / Server full |
| `entities/entity.gd` 骨盗诱饵 | 黑暗中传来一个熟悉的声音，在叫你的名字…… / A familiar voice calls your name from the dark... | `L.t("bonethief_lure")` → 骨盗诱饵 / Bone Thief lure |
| `entities/entity.gd` 无面者指路 | 「实体名」+ 出口 / 切出点 / 不知道 / 不理你 | 去掉「实体名」前缀，只留结果 |
| `world/gen/level_indoor.gd` L7 楼梯 | 🌊 顺着楼梯深入黑暗……海浪声淹没了一切。 / Down the stairs into the dark... the waves drown out everything. | `L.t("travel_l7_stairs")` → 进入 L7 / Enter L7 |
| `world/gen/level_indoor.gd` 绊线（两处） | 你被一根电线绊倒了……坠入了某个充满食物香气的地方！ / ……你在黑暗中被脚下的细电线绊了一下。 | `L.t("trip_wire")` → 绊倒 / Tripped |
| `world/gen/level_runtime.gd` 焦油坑 | ⚠️ 陷入致命焦油坑！(Hands of Tar) 温度高达 95°C！ | `L.t("tar_pit")` → 陷入焦油 / Tar pit |
| `world/gen/level_runtime.gd` 昼夜 | 🎞 天黑了。放映开始。 / ☀ 天亮了。 | `L.t("time_night")` / `L.t("time_day")` → 夜晚 / 白天 |
| `world/l6_audio.gd` 幻觉低语 | 4 条中文 + 4 条英文低语文本 | 删除文字，只留声音与理智压力 |
| `world/gen/level_runtime.gd` + `world/level.gd` 环境声响 | `BARKS` 表 + `_tick_ambient_bark()`（11 个层级轮播氛围句） | 整表与调度删除 |
| `props/vending.gd` 售货机 | 杏仁水 +1 | 删除（`player.give()` 已发 HUD 拾取提示） |
| `world/props.gd` + `props/ext_mount.gd` 墙上灭火器 | 从墙上取下灭火器 | 删除重复提示，交互标签仍为「取走灭火器」 |
| `world/props.gd` 通道道具补给 | 先给杏仁水 ×2，再弹「Object 1 · 杏仁水 +2」 | 删除多余 `Game.msg`，只留 HUD 拾取提示 |
| `world/props.gd` 窗户惊吓 | `Game.msg("!")` | 删除；生命条下降与「理智 -8」即反馈 |
| `main.gd` 配方提示 | 「可合成 %s」后拼接材料名并追加「（需工作台）」 | 只显示「可合成 %s」 |
| `world/chunk/chunk_streamer.gd` L0 家具 | 13 个 `inspect_key` 赋值 | 全部移除，由交互标签 + HUD 拾取提示承担 |

## 12. 重复反馈与 bug 修复

- `player.give()` 已统一发 HUD 拾取提示；L0 容器、售货机、墙上灭火器、通道道具原先又补一条 `Game.msg`，现在只保留一条。
- 喝水提示改为按物品 id 查表：普通水 / 幸运豆奶不再误显示「超级杏仁水」；未知 id 不出字，只播声音。
- 进食提示同样按 id 查表，补上 `warpberries`（理智 -5）；未知 id 不出字。
- 无面者指路不再加「实体名」前缀，避免把提示拉长。
- 窗户惊吓原先额外弹一条「!」，现在只保留生命条变化与理智提示。
- 配方提示不再拼接材料名和工作台后缀；工作台要求由配方面板承担。

## 13. 未改动（豁免）

- NPC / 商人 / 杰瑞对话：`human_dialog_*`、`jerry_talk_*`、`greeting_*`、`trade_*` 台词。
- 便签、纸条、Wiki、层级介绍、物品 `desc_zh` / `desc_en`。
- 菜单、设置、制作名单、按键帮助、多人说明、难度与模式说明。
- 电脑系统的静态说明与帮助文字（`pc_disk_note`、`pc_tablet_hint`、`ui_pc_*`、`ui_pc_about_desc`）。
- 命令用法、帮助和位置查询等工具输出（`cmd_help*`、`cmd_*_usage`、`cmd_pos`、`cmd_tp_ok`）：保留参数和完整路径，不做文学化，也不压到 8 字。
- 已经足够短的界面词（如「写好了」「（空白）」）与交互标签本身。
- 预存在但当前无代码引用的 `door_glyphs`、`faded_away`、`safe_here` 也按新规则改写；`ext_wall_take`、`pc_no_net`、`recipe_need_table` 已删除。

## 14. 验证

```
Godot_v4.7.2-stable_mono_win64_console.exe --headless --path . --script tools/smoke_levels.gd
...
errors: 0
SMOKE OK
```
