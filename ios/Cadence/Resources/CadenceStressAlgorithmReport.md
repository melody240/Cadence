# Cadence 实时生理压力评估：算法实现与研究过程

> 我们将 Cadence 的压力评估算法与完整研究过程开源，供专业人士审阅、复现与共同完善。

## 导言：研究背景与算法开源动机

基于心率（HR）与心率变异性（HRV）的实时压力评估算法，直接测量的对象是人体自主神经系统（ANS）的唤醒水平及迷走神经张力，而非主观心理焦虑或情绪效价。以 Apple Watch 平台上具有代表性的 StressWatch 为参照，腕部穿戴设备在日常非受控环境中开展实时压力监测，需要同时解决三个互相制约的工程问题：腕部光电容积脉搏波（PPG）易受运动伪影干扰，watchOS 限制第三方应用干预后台 HRV 采样周期，且体力活动、进食、饮酒与积极情绪均会诱发类似交感兴奋的心血管反应。如何在分钟级时间尺度上维持响应灵敏度，同时抑制非心理因素造成的误报，构成了此类算法的核心难点。

StressWatch 采用的双轨策略提供了具象的工程参照。在 HRV 模式下，该应用不采用 Apple Health 默认的全局标准差（SDNN），而是直接读取手表记录的逐拍心跳间隔序列，计算对短期迷走神经波动更敏感的连续差值均方根（RMSSD），再结合用户过去 30 天的个人基线与静息心率判定负荷等级；在 PRO 版的实时压力模式下，则顺应 watchOS 的后台采样约束，以静息状态下的心率偏离为核心每 6 分钟更新一次评估，并配合活动状态与手腕移动检测剔除无效时段。

2026 年 9 月发布的 Apple Watch Series 12 与 Ultra 4 显著改善了传感侧条件。重新设计的光学传感模组将全天后台心率采样间隔压缩至 5 秒，静止状态下的 HRV 采集频次较前代提升最高 24 倍（第三方评测指向最高每 5 分钟一次）；iOS 27 与 watchOS 27 的 HealthKit 亦正式引入 `heartRateVariabilityRMSSD` 数据类型。但采样密度的提高并未消除生理指标与主观心理体验之间的分歧。涵盖 781 名大学生的 WARN-D 纵向生态瞬时评估（EMA）研究，以及 2025 年对比 Polar H10 胸带与 Garmin 压力分值的预注册实验室验证均表明，商业穿戴设备输出的生理压力分值与用户自评压力（PSS-14 或瞬时 EMA）在多数个体中仅呈极弱相关，甚至不具统计显著性。

基于上述实证与工程约束，Cadence 压力评估引擎并未依赖单一 HRV 线性映射或端到端黑盒分类器，而是在五个关键环节系统建模：前端执行逐拍脉搏伪影清洗与质量门控；引入步数、活动状态及按运动强度分层的恢复期机制分离代谢性心率升高；严格按来源与指标类型隔离 SDNN 与 RMSSD，经对数变换后构建个人稳健基线；在实时轨道中结合个体 HR–HRV 响应斜率、近期实测锚定与保峰滤波稳定轨迹；在提醒层采用双重确认滞后门控控制高频检测下的贝叶斯误报率，并衔接 0.1 Hz 慢呼吸生物反馈完成干预闭环。

## Cadence v5 算法实现规范与参数清单

Cadence v5 实时生理压力引擎完全在终端离线执行，核心实现位于 `PhysiologicalStressScorer.swift` 与 `StressMeasurement.swift`。本节完整披露线上运行版本的数学公式与全部超参数，便于同行独立核验与复现。

<!-- FIGURE:v5_mapping -->

### 0.1 双轨架构与统一标尺融合

Cadence v5 将低频高精度的 HRV 实测与高频连续的心率估算分轨处理，并映射至同一套 `1–100` 标度：

1. **HRV 实测轨（`PhysiologicalStressScorer`）**：优先经 `HKHeartbeatSeriesQuery` 读取 Apple Watch 逐拍心拍间隔，在满足信号覆盖率 `≥90%`、伪影率 `≤10%` 且活动占比 `≤10%` 的质控前提下计算 RMSSD。系统同时兼容 iOS 27 的 Recovery HRV（RMSSD）与旧款机型的 SDNN，但严格按「设备来源 × 指标类型 × 采集方式」三元组独立维护基线，杜绝将 SDNN 与 RMSSD 混入同一统计分布。
2. **6 分钟心率实时轨（`StressRealtimeEngine`）**：针对传统 Apple Watch 后台 HRV 采样间隔长达 2–4 小时的盲区，系统将全天划分为连续的 6 分钟时间槽，综合 28 日个人静息心率基线、基于历史配对数据估计的个体 HR–HRV 岭回归斜率以及近 75 分钟内最新实测 HRV 锚点，输出连续、低方差且与实测点一致的实时生理负荷曲线。

### 0.2 统一清醒基线与双因子非对称评分公式

若对清醒与睡眠时段分别建立独立基线，状态切换边界（入睡与苏醒阶段）往往因参照系突变产生虚假的高压跳变。为此，Cadence v5 统一采用过去 28 个完整自然日的清醒静息样本（排除睡眠区间）建立个人基准，并按本地小时中点去重（每小时至多保留 1 个代表点），以消除单日密集采样对分布中位数的权重偏倚：

$$a = \text{clamp}\!\left(\frac{\text{HR} - \text{medianHR}}{\max(6.0,\; 1.4826 \cdot \text{MAD}_{\text{HR}})},\; -3,\; 3\right)$$

$$b = \text{clamp}\!\left(\frac{\text{medianLnHRV} - \ln(\text{HRV})}{\max(0.25,\; 1.4826 \cdot \text{MAD}_{\ln\text{HRV}})},\; -3,\; 3\right)$$

式中，$a$ 表示当前静息心率相对个人中位值的稳健标准化偏离，$b$ 表示对数 HRV 的反向偏离。二者按 0.35 与 0.65 加权后施加非对称有界约束，得到综合生理偏离量 $u$：

$$raw = 0.35 \cdot a + 0.65 \cdot b$$

$$u = \text{clamp}\!\Big(raw,\; -0.85 + \min(0, \max(a, b)),\; +0.65 + \max(0, \min(a, b))\Big)$$

该有界约束用于抑制单通道伪升并保留副交感恢复动态。当进食或交谈仅引起心率小幅抬升而 HRV 维持正常时，`+0.65` 上界限制单一指标将综合分值推入高压区间；而在夜间或深度放松状态下副交感活性增强、HRV 显著升高时，`-0.85` 下界允许分值平滑回落至放松带。全天含睡眠时段均采用该统一标度评估，使深度睡眠自然落于 4%–15% 的低负荷恢复区；在统计「日均压力」及「高压/放松累计时长」时，系统则仅纳入清醒有效时段，防止夜间低负荷稀释日间真实压力暴露。

### 0.3 分段线性映射与 25 / 50 / 75 四档标度

综合偏离量 $u$ 经 10 个锚点分段线性插值转换为 `1–100` 整数压力分，阈值切分与 Garmin 及 StressWatch PRO 的 `25 / 50 / 75` 四档体系保持一致：

| 标准化偏离量 $u$ | 映射分值 | 对应生理状态与四档区间 |
| --- | --- | --- |
| `-3.0` | `1%` | 极深副交感恢复（放松 `<25%`） |
| `-2.0` | `6%` | 典型深睡恢复态（放松 `<25%`） |
| `-1.2` | `12%` | 浅睡 / REM 或深呼吸放松（放松 `<25%`） |
| `-0.5` | `20%` | 静坐舒缓态（放松 `<25%`） |
| `0.0` | `26%` | 个人清醒静息中位基准（日常 `25%–50%` 起点） |
| `+0.60` | `37%` | 常规认知专注或轻度交谈（日常 `25%–50%`） |
| `+1.15` | `50%` | 明显交感激活阈值（偏高 `50%–75%` 起点） |
| `+1.85` | `75%` | 强应激或高生理负荷（高压 `≥75%` 起点） |
| `+2.55` | `90%` | 持续过载预警门槛 |
| `+3.0` | `100%` | 生理唤醒上限 |

### 0.4 实时降噪、静息门控与生产参数全表

下表汇总 Cadence v5 线上版本实装的全部关键参数及其生理与统计依据：

| 模块 | 线上实装参数与阈值 | 工程与生理依据 |
| --- | --- | --- |
| 个人基线窗口 | 过去 `28` 个完整自然日；每小时中点留 1 点；清醒桶至少 `10–20` 样本且跨 `5–7` 天 | 消除单日采样密度偏差，同时控制冷启动收敛周期 |
| 离散度下限（Spread Floor） | `minHRScale = 6.0 bpm`；`minLnHRVScale = 0.25` | 避免静息波动极窄个体因 3–4 bpm 正常生理起伏被过度放大 |
| 6 分钟槽位心率聚合 | 窗内安静样本 `≥3` 个时取 40% 下四分位数，否则取中位数 | 抑制吞咽、深吸气及单拍光学上冲伪影引起的偏高估计 |
| 静息与活动门控 | 5 分钟步数 `<15`；10 分钟 `<35`；活动后 3 分钟冷却窗 `<10` 步；排除 `.active` 心率、体能训练及运动后 `30–60` 分钟 | 剔除短时起身走动与运动后代谢余温；被过滤时段显式标记为「活动中」并断开曲线 |
| 睡眠边界校验 | 仅当 `[t - 60s, t]` 与睡眠区间重叠时判定为睡眠态 | 防止晨起初期的体位性心率升高被误归入睡眠记录 |
| 个体 HR–HRV 响应斜率 | 28 日配对样本岭回归（正则项 `power = 8.0`），斜率钳位至 `[0, 0.85]` | 刻画个体心率-迷走神经偶联灵敏度，同时限制单通道心率噪声放大 |
| 近期实测 HRV 锚定 | 75 分钟内同状态实测 `u` 指数衰减融合：`w = 0.38 · exp(-age / 2700)` | 维持心率实时估算轨迹与稀疏 HRV 实测点之间的数值连续性 |
| 跨槽位保峰滤波 | 间隔 `≤18` 分钟的连续安静槽采用 3 槽加权 `[0.22, 0.56, 0.22]`；经静坐验证的短时高压峰（`≥50%` 且高出邻域 `≥18%`）切换为 `[0.10, 0.80, 0.10]` | 平滑随机抖动的同时保留真实急性尖峰，不跨越「活动中」断层插值 |
| 高压预警防误报阀门 | 需连续确认且分值 `≥90%`、静坐校验通过、非睡眠态、过期数据禁止触发 | 依据贝叶斯双重确认机制压低日均误报频次 |

---

## 一、生理机制与测量边界：自主神经唤醒与主观心理压力的分离

基于心率与 HRV 推断心理压力，需先界定其背后的神经生理因果链。当大脑识别到潜在威胁、任务截止压力或高认知负荷时，前额叶皮层（尤其是腹内侧前额叶 vmPFC）与杏仁核完成认知评估，经由脑干自主神经中枢同步激活两条时间常数迥异的应激通路。

第一条为交感-肾上腺髓质系统与自主神经通路（SAM/ANS），响应尺度在毫秒至秒级。静息状态下，副交感神经（迷走神经）通过释放乙酰胆碱对窦房结维持持续抑制，并与呼吸周期偶联形成呼吸性窦性心律不齐（RSA），表现为吸气时心率加快、呼气时心率减慢。遭遇急性应激源时，迷走神经迅速撤回抑制（Vagal Withdrawal），蓝斑核同时释放去甲肾上腺素激活交感分支，致使心率上升、心肌收缩力增强，心跳节律由富有弹性转为高度规整，在观测端表现为心率抬升与 HRV 骤降。

第二条为下丘脑-垂体-肾上腺轴（HPA 轴），属于分钟至小时级的内分泌慢反应通路。下丘脑分泌促肾上腺皮质激素释放激素（CRH）后，垂体约在 5 分钟内释放促肾上腺皮质激素（ACTH），刺激肾上腺皮质合成皮质醇。但皮质醇分泌存在 5–20 分钟潜伏期，血浆浓度通常于应激启动后 10–30 分钟达峰，再经 2–3 分钟弥散进入唾液，使唾液皮质醇峰值普遍滞后 20–30 分钟。这种时间尺度与信号载体的差异表明，腕部光学传感器能够快速捕获 ANS 的瞬时唤醒，却无法直接观测 HPA 轴是否发生深度内分泌激活。

在神经内脏整合模型（Neurovisceral Integration Model）中，HRV 被区分为张力性基线（Tonic HRV）与时相性反应（Phasic HRV）。较高的静息基线 HRV 反映前额叶对自主神经系统具备更充裕的调控储备，个体面对高认知要求时能够优先调动执行控制功能（部分情境下甚至出现时相性 HRV 轻度上升），不易触发过度的防御应激；基线较低者则更易将常规负荷评估为威胁并产生显著的迷走抑制。健康的急性应激模式体现为高静息基线、明确的应激期抑制以及事件结束后的快速回弹；慢性应激、焦虑障碍、抑郁症及创伤后应激障碍（PTSD）则常伴随长期迷走张力受抑与恢复延迟，严重时进展至塞利（Selye）应激三阶段模型的衰竭期。

<!-- FIGURE:ans_hpa -->

上述通路机制决定了穿戴式监测必须面对一项核心实证事实：生理唤醒与主观心理压力并不一一对应。

首先，日常生活中多种非心理因素引起的心血管扰动幅度常高于轻中度心理焦虑。根据 Oura 用户观察性统计，饮酒当晚夜间 HRV 平均下降 22.9%，平均心率上升 9.4%，总睡眠时长缩短 7.7%（REM 睡眠减少 14.2%）；WHOOP 基于 30,000 名新用户、逾 1,160 万天自报日志的分析以及 PLOS Digital Health 发表的队列研究均证实，酒精对夜间心率升高与 HRV 抑制呈清晰的剂量依赖关系。高精制碳水化合物餐后的消化代谢负荷同样可使 Garmin 压力分值升至 60–75 的中高区间。体力活动的延迟效应更为显著：WHOOP 对 23,665 次自然生活跑步记录的同行评议分析显示，中高强度跑步结束后，受试者在静止状态下的心率（HR_motionless）可持续显著偏高 180–210 分钟，RMSSD 持续受抑至少 300 分钟（P < 0.05）。此外，心血管自主神经信号不具备情绪效价区分能力。Google 针对 Fitbit 连续皮肤电活动（cEDA）的研究发现，感恩节聚会与超级碗赛事期间用户的交感唤醒同样出现显著峰值；阿姆斯特丹自由大学（Vrije Universiteit Amsterdam）研究库收录的 Garmin 实证研究亦报告，Garmin 压力分值与中高强度积极情绪显著相关，却未与消极或低强度情绪建立显著关联。项目压力、咖啡因摄入、感染前驱期与积极兴奋在心血管输出端均呈现相似的高心率与低 HRV 组合特征。

其次，多项大样本纵向追踪与受控实验室研究已定量证实，商业穿戴设备的生理压力分值与主观压力量表之间存在显著分离：

| 实证研究与样本特征 | 穿戴设备与参照标准 | 核心定量发现 | 算法设计启示 |
| --- | --- | --- | --- |
| WARN-D 纵向研究（781 名大学生，85 天 EMA 期，每人最高 352 次自评） | Garmin Vívosmart 4（EMA 前后 30 分钟聚合） vs 每日 4 次主观瞬时压力自评 | 个体内标准化回归系数极微弱（β₁ = 0.026，95% CI `[0.019, 0.033]`；非标准化 β₁ = 0.49），随机斜率标准差达 1.29（相当比例个体呈负相关）；个体间关联 β₂ = 0.56 无统计显著性（95% CI `[-0.02, 1.14]`） | 生理压力分值与主观心理自评测量的构念存在显著分离，且个体异质性极强 |
| 2025 年预注册实验室验证（60 名受试者，静息与非言语心算任务交替） | Garmin Vívosmart 4 vs Polar H10 胸带 ECG 及 PSS-14 感知压力量表 | Garmin 分值高度追踪心率（组间 r = 0.84–0.85，组内 r = 0.74），对 RMSSD 追踪较弱（组内 r = -0.41），对 LF/HF 更弱（组内 r = 0.18）；与 PSS-14 无显著相关（基线 r = -0.17，p = 0.201）；仅心率显著预测实时主观压力（β = 0.067，p = 0.039；Garmin 分值呈边缘效应 p = 0.053） | 急性认知应激下心率变化往往较单一 HRV 更具即时预测力，且瞬时生理分值不等同于月度感知压力 |
| WHOOP 自然生活队列（1,778 人，8,928 次高压工作事件 vs 23,665 次跑步） | WHOOP 3.0/4.0（28 日分小时中位数昼夜归一化，5 分钟无运动 RMSSD） | 高压工作期间及结束后 30 分钟内静止心率显著升高（P < 0.05）；HRV 在工作期间仅呈下降趋势（P = 0.06），而在结束后 90–300 分钟出现显著延迟性受抑（P < 0.05） | 职场心理应激的 HRV 抑制具有跨小时长尾延迟，仅监测事件当刻易造成漏判 |
| 穿戴多模态联合唾液皮质醇研究（2026 arXiv 试点 n = 6；2022 PLOS ONE 孕妇队列 n = 29） | 腕部多模态生理信号 vs 唾液皮质醇（HPA 轴标志物） | 仅采用穿戴自主神经特征时，50% 的心理压力窗口与 42% 的心理恢复窗口被误判为静息，纳入皮质醇后混淆显著缩窄；孕妇队列加入皮质醇使 5 种分类器平均准确率提升 10.3%（AdaBoost 达 76.51%，最高 92.3%） | 单纯依赖 ANS 信号区分静坐心理压力与平静静息存在信噪比上限，需辅以情境或行为信息 |

综上实证，任何严谨的穿戴式压力监测系统都应将算法直接输出界定为「综合生理压力 / 自主神经负荷」，并通过运动剥离与低摩擦情境归因逐步缩小与心理压力的偏差，而不应宣称仅凭腕部光学传感器即可完成心理焦虑或情绪障碍诊断。

## 二、标杆分析：Apple Watch 传感约束与 StressWatch 双模算法

理解 StressWatch 的工程取舍，需结合 Apple Watch 的光学传感底层机制与 watchOS 权限沙箱。在 2026 年 9 月硬件换代之前，Apple Watch 与 Garmin、WHOOP 等专业运动穿戴设备在功耗分配上采取了不同策略：前者优先保障交互生态与全天续航，后者则将更高比例的电量分配给连续后台生理采样。

### Apple Watch 光学传感体系与 2026 年代际演进

综合苹果技术报告与 Empirical Health 工程团队的拆解，传统 Apple Watch（Series 11、Ultra 3 及更早机型）在底层并行调度三套心率测量算法：

1. **前台活动算法（Foreground）**：在心率应用或体能训练会话中运行，采用 525 nm 绿光 LED（血红蛋白在约 540 nm 与 570 nm 处存在强吸收峰，绿光穿透深度仅 1–2 mm，集中于浅层毛细血管，抗运动伪影性能明显优于红外光），约每 5 秒输出一次心率。公开技术评估显示，其静息状态下 ±5 bpm 内准确率约 98%，运动状态下约 87%。
2. **后台日常算法（Background）**：全天低功耗运行，切换至 850–940 nm 红外光 LED 以控制能耗，并结合加速度计剔除运动干扰。旧款机型在静止状态下约每 5 分钟采样一次，±5 bpm 内准确率约 89%，±10 bpm 内达 98%。
3. **心动图间隔算法（Tachogram）**：仅在用户保持静止时短暂开启约 1 分钟的 525 nm 绿光 PPG 测量，提取逐拍心跳间隔（NN 间隔）用于计算 HRV 及筛查不规则心律。正常窦性心律下 ±5 bpm 准确率达 99.6%，房颤状态下为 95%。

对第三方开发者而言，传统 Apple Watch 长期存在三项刚性约束。第一是采样频次稀疏：苹果 2024 年 11 月技术报告指出，后台心动图默认每 4 小时采集一次，开启不规则心律通知后缩短至每 2 小时，仅当开启面向 22 岁以上确诊房颤患者的「房颤历史（AFib History）」后才提升至约每 15 分钟一次。第二是超短时单点噪声较大且系统默认输出 SDNN：O'Grady 等人在 39 名健康成人中开展的 14 天验证研究（共 316 次清晨静止呼吸测量，以 Polar H10 胸带配合 Kubios HRV 为参照，非临床 12 导联 ECG）显示，Apple Watch Series 9 / Ultra 2 平均低估 SDNN 达 8.31 ms（p = 0.025），平均绝对误差（MAE）达 20.46 ms，平均绝对百分比误差（MAPE）达 28.88%，未满足预设的 ±10 ms 等效界值；而同条件下的静息心率误差极低（均值差 -0.08 bpm，MAPE 5.91%）。健康数据接口平台 Terra 于 2025 年 12 月发布的 93 天跨设备报告进一步指出，Apple Watch（SDNN）出现 >200 ms 极端离群值的比例为 Oura（RMSSD）的 4 倍，标准差达 30.2 ms（均值 54.5 ms，范围 0.4–342.8 ms），其与心率的负相关性弱于 RMSSD 设备（Apple r = -0.377，Fitbit r = -0.505，Oura r = -0.577），且高心率区间变异系数（CV）升至 62%。第三是系统权限限制：watchOS 既不向后台第三方应用开放连续原始脉搏间隔流，也不允许修改系统 HRV 采样周期；若通过伪造体能训练会话获取高频心率，将显著增加功耗并污染用户的活动记录。

2026 年 9 月发布的 Apple Watch Series 12 与 Ultra 4（配合 iOS 27 / watchOS 27）在硬件侧带来了显著变化。新一代光电传感模组换装面积更大、能效更高的绿光 LED，将全天后台心率采样加密至每 5 秒一次（单日最高 17,280 条读数），静止状态下的 HRV 采集能力较前代提升最高 24 倍（多家专业评测实测最高达每 5 分钟一次、日均 288 条，苹果官方仅公布 24 倍增幅而未承诺固定间隔）。软件层面，HealthKit 新增独立的 `heartRateVariabilityRMSSD` 数据类型，系统「生命体征（Vitals）」亦将 HRV 拆分为面向日常恢复评估的 Recovery HRV 与面向长期趋势的 Overall HRV，对照 7 日睡眠个人范围并提供日间视图。不过截至 2026 年 11 月仍存两项不确定因素：苹果尚未明文规定上述高频 5 秒心率与 5 分钟 HRV 的全量 HealthKit 写入比例；官方支持文档亦未公布 Recovery HRV 的确切数学定义（将其对应为 RMSSD 系基于 iOS 27 新增接口的工程推断），且系统原生仍不提供生理压力评分，仅保留主观情绪记录 State of Mind。

### StressWatch 双模架构拆解

由 100 Bad Ideas 团队开发的 StressWatch 是在上述 Apple Watch 约束下极具代表性的第三方实现。在分析前须明确信息边界：StressWatch 属闭源商业软件，其官方文档与开发者公开访谈清晰说明了指标选型、30 天个人基线、双模式刷新周期与静息过滤规则，但未披露 PRO 版综合模型的源码及具体权重参数。综合公开文档与第三方实测拆解，其架构对照如下：

| 维度 | Apple Watch 原生（≤Series 11） | Apple Watch 原生（Series 12 / Ultra 4, 2026） | StressWatch：HRV 模式 | StressWatch：实时压力（PRO） |
| --- | --- | --- | --- | --- |
| 核心输入信号 | 约 1 分钟静止绿光心动图 | 5 秒高频绿光心率 + 高频静止心动图 | Apple Watch 原始逐拍心跳间隔 + 静息心率 | 后台心率序列 + 运动/活动状态 |
| HRV 数学指标 | 仅 SDNN（`heartRateVariabilitySDNN`） | SDNN + 新增 `heartRateVariabilityRMSSD`（Recovery HRV） | 自主计算 RMSSD（替代 Apple Health 默认 SDNN） | 以静息状态心率偏离为核心的自研评估模型 |
| 刷新与采样周期 | 默认 4 h；IRN 2 h；房颤历史 15 min | 心率每 5 秒；HRV 最高每 5 分钟 | 跟随手表系统采集（传统机型 2–5 h；开房颤历史约 15 min） | 应用内每 6 分钟更新（表盘组件受系统调度延迟数分钟至半小时） |
| 个性化基线 | 无原生压力评分 | 生命体征对照 7 日睡眠个人范围 | 至少过去 30 天个人 HRV 与静息心率基线（外部解析指为 30 日均值） | 结合个人静息心率基线与历史趋势动态比对 |
| 活动与伪影过滤 | 仅在静止时触发心动图 | 静止采样 + 全天高密度心率 | 自动排除体能训练记录时段 | 剔除运动、频繁移动、高速移动及未戴稳/低电量等 7 类无效状态 |
| 输出形式 | 毫秒数值 + 主观 State of Mind | 毫秒数值 + Recovery HRV + Readiness 评分 | 4 级离散状态（优秀 / 正常 / 注意压力 / 压力过载） | 同 4 级离散状态与可视化隐喻 |

StressWatch 的工程有效性主要源于三项务实决策。其一，以自算 RMSSD 取代系统默认 SDNN。自 iOS 13 与 watchOS 6 起，Apple Watch 已将单次心动图的逐拍间隔通过 `HKHeartbeatSeriesSample`（配合 `HKHeartbeatSeriesQuery`）写入 HealthKit，使第三方应用（如 HRV4Training）能够直接基于原始序列计算 RMSSD。在仅约 1 分钟的超短窗口内，SDNN 受低频成分截断影响明显，而聚焦相邻间隔一阶差分的 RMSSD 具备更高的短期迷走神经灵敏度。其二，以 6 分钟心率驱动轨道弥补系统 HRV 采样盲区。这一折中路线在信号测量学上具备充分依据：腕部静息心率的测量误差（MAPE 5.91%）远低于超短时 HRV（MAPE 28.88%），且如前所述，急性认知任务中心率变化对实时主观压力的敏感度往往优于高噪声单一 HRV。其三，强制要求至少 30 天历史数据建立个人基线，并将结果映射为 4 级离散语义状态以降低精细数值引发的监控焦虑；同时针对 watchOS 表盘组件受 WidgetKit 日均约 40–70 次刷新预算限制（约 15–60 分钟调度周期）的现状，对频繁移动与高速运动时段采取严格拒判策略，避免输出失真读数。

与此同时，其局限性亦反映出当前第三方腕部方案的共性瓶颈。首先，公开文档尚未说明其 30 天个人基线是否实施昼夜分桶归一化；若直接以包含夜间高 HRV 样本的全天均值评估生理性偏低的午后读数，易产生系统性的午后高压误报。其次，6 分钟心率轨道虽提高了时间分辨率，但心率对咖啡因、轻度脱水、环境高温及体位变化高度敏感，缺乏辅助传感或低摩擦情境标注时难以剥离非心理扰动。最后，在其「数据—解释—洞察—干预」的产品分层中，早期版本偏重状态告警而缺少结构化即时调节闭环，高频「压力过载」提示可能诱发次生紧张。

## 三、底层信号处理与特征工程：腕部 PPG 与抗伪影 HRV 指标体系

从光电二极管采集的原始脉搏光强到可用于生理压力推断的特征序列，前端信号质量直接决定系统性能上限。一旦逐拍脉搏间期（IBI）混入 1% 以上的漏检或误检，后端的基线统计或机器学习分类均会出现显著偏差。

### ECG 的 HRV 与 PPG 的 PRV：外周血管动力学失真与定拍点选择

算法建模须严格区分心电图提取的 HRV 与腕部光学传感提取的脉率变异性（PRV）。心脏电激动（R 波）传导至腕部外周毛细血管存在脉搏到达时间（PAT = PEP + PTT，即射血前期与动脉脉搏波传导时间之和）。仅当测量窗口内 PAT 保持恒定时，PRV 才近似等价于 HRV；实际生理过程中，呼吸胸腔压变化、血压波动及交感缩血管效应均会逐拍扰动 PAT，使外周血管动力学抖动叠加于脉搏间期之上，导致 PRV 在多数场景下系统性高估短期 HRV，并在体力活动与部分心理应激任务中偏离 ECG 参照。

在脉搏波形定拍环节，基准特征点（Fiducial Point）的选取直接影响定时精度。Peralta 等人（2019）在体位倾斜实验中系统对比了五种 PPG 特征点，结果表明收缩期波峰（Apex）与波谷（Foot）因波峰平缓且易受动脉反射波叠加，相对误差最大并与 ECG HRV 存在显著差异；而切线交点（Intersecting Tangent Point, n_T）、中幅值点（n_M）与一阶导数最大斜率点（n_A）对反射波最不敏感，可获得最低的 PRV 误差。在滤波预处理阶段，2025 年一项预印本信号研究指出，PPG 中除运动伪影（MA）外还包含随个体、活动及心理状态变化的非运动噪声，固定截止频率带通滤波会引入可观的 IBI 与 RMSSD 偏差，宜采用状态自适应参数化滤波。面向日常动态干扰，工程界常结合三轴加速度计参考信号，采用可变步长最小均方（AS-LMS）或递推最小二乘（RLS）自适应噪声抵消，或应用 TROIKA、SpaMA 等频谱追踪框架，并在逐拍分割后叠加信号质量指数（SQI）门控。此外，光学传感的物理边界亦须纳入质控规则：Sensors（2025）一项 25 名受试者的研究报告，深色纹身皮肤处腕部光学传感器的静息心率平均误差率高达 22.9%，而无纹身皮肤全场景低于 5%；低温末梢血管收缩、佩戴松动与深肤色均会明显降低信噪比。

### 逐拍伪影校正与缺失数据分流处理

即使在静止高质量采集条件下，脉搏序列仍难免出现异位搏动（早搏）、漏检（相邻两拍合并为双倍周期）与误检（噪声尖峰将单拍分割为两段短周期）。目前学界与工程界广泛采用的标杆方案为 Lipponen 与 Tarvainen（2019）为 Kubios HRV 设计的局部自适应心跳分类校正算法：

1. **双差分残差构建**：分别计算相邻周期差分 $\text{dRRs}(j) = \text{RR}(j) - \text{RR}(j-1)$ 与相对 11 拍局部中位数的偏差 $\text{mRRs}(j) = \text{RR}(j) - \text{median}(\text{RR}[j-5 \dots j+5])$；当 $\text{mRRs}(j) < 0$ 时乘以系数 2，使漏检与多检在幅值空间对称。
2. **局部自适应阈值计算**：以当前拍为中心取 91 拍滑动窗（$j-45 \dots j+45$），基于四分位差（QD）构建动态阈值 $\text{Th1}(j) = 5.2 \cdot \text{QD}(|\text{dRRs}|)$ 与 $\text{Th2}(j) = 5.2 \cdot \text{QD}(|\text{mRRs}|)$（系数 5.2 覆盖正态分布下 99.95% 的正常心拍），并据此完成归一化得到 $\text{dRR}(j)$ 与 $\text{mRR}(j)$。
3. **二维决策子空间分类校正**：利用子空间 $S1$（线性边界系数 c₁ = 0.13、c₂ = 0.17）识别早搏特有的短-长代偿模式，利用子空间 $S2$ 联合中值检验区分漏检（$|\text{RR}(j)/2 - \text{medRR}(j)| < \text{Th2}$）与多检（$|\text{RR}(j) + \text{RR}(j+1) - \text{medRR}(j)| < \text{Th2}$）并执行对应修复。在 MIT-BIH 心律失常数据库验证中，该算法取得了 96.96% 的真实早搏检出灵敏度（房早 98.27%、室早 96.23%）、99.94% 的正常心拍特异度与 100% 的模拟漏检/多检灵敏度；校正后，漏检、多检及大偏移早搏造成的 HRV 平均误差控制在 2% 以内，即便对极小偏移早搏（q = 2），最大参数误差亦低于 8%（RMSSD 误差 4.6%）。

面对穿戴序列中更常见的心拍缺失（Missing Beats），清洗策略需严格依据缺失形态分流。针对低信噪比引发的零星离散缺失（Scattered），插值显著优于直接剔除（p < 0.05）：平均心率、SDNN 与低频功率（LF）适用非线性插值（NL），在 15% 缺失率下 SDNN 相对误差仅 0.77%，显著低于直接异常值剔除（OR）的 3.61%（缺失率超过 15% 时 OR 与线性插值即丧失体位区分能力）；RMSSD 在缺失率 ≤25% 时以线性插值（L）最优（15% 缺失率误差 2.68%），但缺失率 ≥25% 时插值会过度平滑真实波动，须切换为不填补的异常值剔除（OR）。在真实 Apple Watch 不完整数据的 10% 相对误差评估中，SDNN 与 RMSSD 的有效覆盖率分别达到 80% 与 60%。相反，对于手腕动作导致的连续突发缺失（Burst），计算时域指标（SDNN、RMSSD）与庞加莱散点图时，直接异常值剔除（OR）显著优于插值（p < 0.05）；仅在必须执行 FFT 频谱估计时采用插值（HF 宜线性、LF 宜非线性），或改用专为非均匀采样设计的 Lomb-Scargle 周期图（LSP），避免重采样引入的频谱伪影。

### 核心 HRV 数学指标体系与超短时（UST）有效性边界

实时监测要求特征在 30 秒至 5 分钟的超短时（UST，<5 分钟）或短时窗口内稳定收敛。各类指标在生理指向、最低有效窗长与工程失效边界上差异显著：

| 指标类别 | 代表指标与公式 | 生理指向性 | 最低有效窗长（ECG / PPG） | 工程优势与失效边界 |
| --- | --- | --- | --- | --- |
| 时域指标 | $\text{RMSSD} = \sqrt{\frac{1}{N-1}\sum_{i=1}^{N-1}(\text{NN}_{i+1}-\text{NN}_i)^2}$ | 短期迷走/副交感神经调制（等效庞加莱 SD1） | ECG: 10–60 s；PPG: 30 s；PWV 14 s 相关性 r_s = 0.84（均值偏差 -2.90 ± 37.82%） | 收敛最快、天然滤除慢基线漂移；对单拍漏检极度敏感，须严密去伪影 |
| 时域指标 | $\text{SDNN} = \sqrt{\frac{1}{N-1}\sum_{i=1}^{N}(\text{NN}_i-\overline{\text{NN}})^2}$ | 交感 + 副交感 + 昼夜节律总方差 | ECG: 60–120 s（10 s / 1 min 与 5 min 相关性不足）；PPG: 240 s | 强依赖窗长（1 分钟 SDNN 不可套用 24 小时临床界值）；Apple Health 历史默认指标 |
| 时域指标 | pNN50：相邻 NN 间隔差值 >50 ms 的占比 | 副交感神经活性 | ECG: 20–60 s；PPG: 60 s（常规 2 min） | 高龄或高压群体易出现归零地板效应，分辨力不及 RMSSD |
| 几何应激指数 | Baevsky 压力指数 $\text{BSI} = \frac{\text{AMo50}}{2 \times \text{Mo} \times \text{MxDMn}}$（Kubios 取 $\sqrt{\text{BSI}}$） | 交感紧张度与心拍分布集中度（Wellhero 参考带 50–150，2025 研究建议分龄） | 通常需 ≥1–5 min 构建 50 ms 直方图 | Mo 与 MxDMn 必须以秒为单位；单个离群拍即大幅拉宽 MxDMn 导致分值骤降 |
| 复合指数 | Kubios PNS Index（Mean NN、RMSSD、归一化 SD1）与 SNS Index（Mean HR、Baevsky SI 等） | 分别独立量化副交感与交感活性偏离 | 1–5 min | 规避单一比值的数学非唯一性，生理可解释性更强 |
| 频域指标 | HF（0.15–0.40 Hz）、LF（0.04–0.15 Hz）与 LF/HF 比值 | HF 约 90% 为迷走神经；LF 含 ≥50% 迷走、≤25% 交感及压力反射 | HF 绝对功率: 20–60 s（r = 0.90 准则需 180 s）；LF 与 LF/HF: 90–300 s | LF/HF 不等同于交感-迷走平衡；呼吸频率 <9 次/分（0.15 Hz）时 RSA 移入 LF 频段 |
| 非线性与稳定性 | 庞加莱 SD1/SD2、样本熵（SampEn）、DFA α₁/α₂、心率碎片化、HRV-CV | 系统复杂度、压力反射（α₁）、跨日稳态（HRV-CV） | SD1/SD2: 90 s；DFA α₁: 120 s；SampEn / DFA α₂: 180 s（均在 r = 0.90 下） | 可识别高龄/冠心病患者的非迷走「心率碎片化」假高 HRV；WHOOP 经验表明 HRV-CV <10% 为良好稳态、30–40%+ 提示累积负荷 |

为定量检验超短时窗口截断效应与单拍漏检对核心指标的破坏程度，基于 300 组包含 VLF/LF/HF 多频段生理振荡的合成静息心跳序列（以 300 秒为基准）及 60 秒高压心动图（平均间隔 705 ms、标准差约 20 ms）单拍漏检实验开展数值仿真，结果如下所示：

<!-- FIGURE:ust_artifact -->

仿真结果在机制层面揭示了三项关键约束。第一，超短时窗口存在明显的频谱截断偏差。RMSSD 的一阶差分在频域等效于高通滤波，可自动抑制缓慢的昼夜漂移与极低频（VLF）成分，仅保留高频呼吸性迷走调制，因此在 30–60 秒窗口内即高度收敛（与 Baek 等人 467 人 PPG 实证得出的 RMSSD 需 30 秒、SDNN 需 240 秒的结论一致）。相对地，SDNN 度量窗口内总方差，窗长缩短会截断低频振荡周期并导致系统性低估：10 秒窗口产生 -16.02% 偏差，30 秒窗口产生 -9.45% 偏差。这也是 StressWatch、WHOOP、Oura 及 2026 年新版 Apple Watch 均将 RMSSD 作为短期压力与恢复核心指标的数学根源。

第二，单拍漏检会经由极差项与平方项产生剧烈的非线性畸变。Baevsky 压力指数的分母包含极差项 $\text{MxDMn} = \text{Max}(\text{NN}) - \text{Min}(\text{NN})$。在高压状态下，心跳节律高度规整，仿真中 MxDMn 仅 0.088 s，BSI 高达 415.9（√SI = 20.39）。当光学传感器漏检 1 拍、使相邻两拍合并为约 1,410 ms 的异常周期时，MxDMn 瞬间扩大逾 8 倍至 0.732 s，导致 BSI 骤降 88.1% 至 49.4（落入极度放松区间）；同期 RMSSD 与 SDNN 受平方放大影响虚高逾 280%（分别升至 110.3 ms 与 78.0 ms），从而将强应激状态彻底误判为深度恢复。由此可见，在未通过逐拍伪影校正之前，单次骤升的高 HRV 读数不具备可信度。

第三，须审慎审视 LF/HF 代表「交感-迷走平衡」的传统假设以及高 HRV 的病理假象。生理学家 George Billman（2013）基于选择性药理阻断证据与数学推演系统指出，低频段（LF）功率中副交感神经贡献至少占 50%，交感神经至多占 25%，其余 25% 来自压力反射等其他机制（可近似表示为 $\text{LF} = 0.5\,\text{PNS} + 0.25\,\text{SNS} + 0.25\,\text{other}$）；高频段（HF）则约 90% 由副交感驱动、10% 受交感调制（$\text{HF} = 0.9\,\text{PNS} + 0.1\,\text{SNS}$）。这一构成引发严重的数学非唯一性：副交感翻倍（PNS = 2, SNS = 1）与交感减半（PNS = 1, SNS = 0.5）均对应相同的 LF/HF = 0.66；两分支同步翻倍或减半时 LF/HF 维持 0.75 不变；而当两分支同时衰减至基线的 1/100 时，公式反而算出高达 25.75 的虚假交感亢进峰值。此外，受试者进行慢速深呼吸（频率低于每分钟 9 次即 0.15 Hz）时，纯迷走驱动的呼吸性窦性心律不齐直接落入 LF 频段，人为推高 LF/HF。另一方面，Costa 等人提出的心率碎片化（Heart Rate Fragmentation）现象表明，高龄或冠心病个体常出现非迷走来源的急促心拍加减速反转及心律失常，同样会制造偏高的 RMSSD 与 SDNN。因此，稳健的压力评估引擎应弃用单一 LF/HF 判据，转而联合 RMSSD、静息心率、分离式自主神经偏离及平滑性校验。

## 四、主流商业穿戴平台与学术核心算法范式比较

完成前端清洗与特征提取后，如何将生理特征映射为可解释的实时负荷状态，在产业界与学术界形成了不同技术路径。下表汇总截至 2026 年底主流商业穿戴设备的传感配置、基线方法与监管认证现状：

| 平台/产品 | 核心输入传感器与信号 | HRV 指标 | 更新频率 | 基线构建与校准 | 运动/活动处理策略 | 输出标度与方向 | 独立验证与医疗认证状态（截至 2026.12） |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **StressWatch**（Apple Watch 第三方） | 光学心率、原始心跳间隔、活动状态 | RMSSD（HRV 模式）；心率主导（实时模式） | HRV 随手表（≤S11 为 2–5 h / 房颤 15 min；S12 最高 5 min）；实时 6 min | ≥30 天个人基线（外部解析指为 30 日均值） | 排除运动、频繁移动、高速移动及未戴稳/低电量等 7 类无效态 | 4 级离散语义（优秀 / 正常 / 注意 / 过载） | 无公开发表临床验证；无 FDA/CE 压力认证 |
| **Metrya**（Apple Watch 第三方，2026） | HealthKit HRV（SDNN/RMSSD 严格隔离）+ 邻近心率 | 严格分轨读取 SDNN 或 RMSSD（互不混算） | 随手表被动采样（>3 小时标记陈旧 Stale） | 28 日昼夜 4 时段分桶（晨/午/晚/夜）对数中位数，10–14 天学习期 | 排除运动期及运动后 45 分钟；具备置信度与滞后预警 | 0–100（正常基线定标于 35 而非 50；高分 = 高负荷） | 厂商博客公开数学规范；无临床验证与医疗认证 |
| **Garmin / Firstbeat** | 腕部 PPG + 呼吸/摄氧量反演 + 运动状态 | RMSSD、HF、LF、RSA 振幅 + 决策树 | 3 分钟滚动均值 | 个人基线（夜间 HRV Status 需约 3 周建立） | 仅非活动期输出；API 标注负值状态码（`-2` 运动、`-4` 运动后恢复） | 0–100（0–25 静息，26–50 低，51–75 中，76–100 高）+ Body Battery | 无官方压力算法发表验证；独立研究显示强追踪心率、与主观压力重叠低；无医疗认证 |
| **WHOOP**（Stress Monitor & HRV-CV） | 腕/臂部 PPG（HR + HRV）+ 三轴加速度计 | 夜间深睡 RMSSD + 2025/2026 新增 HRV-CV 稳态层 | 实时估算（实验室以心算、冷加压及血压袖带校准） | 滚动 14 日个人基线 | 运动感知过滤，区分力量训练低心率高压与有氧运动 | 0–3 连续标度（>2 高唤醒；顶层标为压力或兴奋） | 夜间 HR/HRV 具第三方 ECG 验证（MAPE 约 8.17%），压力算法本身无公开验证；2025 FDA 仅限 ECG |
| **Oura Ring**（Daytime Stress） | 指部 PPG（HR + HRV）+ 运动传感 + 指端皮肤温度 | RMSSD（夜间每 5 分钟） | 清醒静止状态下每 15 分钟 | 5–7 日初始化，每日自适应重校准 | 运动期暂停；自动标注 Post-activity stress（运动后压力） | 4 个离散区（Restored / Relaxed / Engaged / Stressed）+ 14 日 Resilience | 仅宣称内部对标、无公开压力算法验证；声明无法区分心理与生理压力源 |
| **Google / Fitbit**（Body Responses & Resilience） | HR + HRV + 皮温 + 连续皮肤电 cEDA（Sense 2 / Pixel Watch 2+）+ 睡眠/运动 | 夜间 RMSSD | 每日 Resilience 评级；突发交感唤醒约 10 分钟推送 Body Response | 1 个月建立个体 ML 基线；Resilience 结合前日与前周数据 | 自动推断运动并屏蔽提醒 | 2026 年 5 月 19 日弃用 1–100 分（原高分 = 低压力），改为 Optimal / Balanced / Low | 经模拟面试与心算训练，无公开同行评议验证与医疗认证 |
| **Apple Watch 原生（Series 12 / Ultra 4）** | 5 秒光学心率 + 最高 5 分钟静止心动图 + 睡眠/呼吸 | SDNN + 新增 RMSSD（Recovery HRV） | 不输出压力分值 | 夜间 Vitals 对比 7 日个人范围 | 仅静止采集 HRV | 无生理压力分，提供主观 State of Mind 与 PHQ-9/GAD-7 自评 | 据 Welltory 2026 年 12 月盘点，持有 12 项 FDA 医疗器械备案，压力监测为 0 项 |

依据 Welltory 截至 2026 年 12 月的行业梳理，全球尚无主流消费级穿戴压力评分算法发表过针对分值本身的独立同行评议临床验证，亦未取得 FDA 或 CE 压力追踪医疗器械认证。在此背景下，梳理学术界与工程界沉淀的四类主要建模范式，有助于明确不同方案的适用条件与边界。

### 范式一：昼夜分桶对数鲁棒标准化

早期参考实现（例如 Fitrockr 公开文档中的线性反比公式）直接采用群体静态区间映射：对 20–200 ms 的 SDNN 定义 $\text{Stress} = 101 - (\text{SDNN} - 20)\times 99 / 180$，RMSSD 与 SDNN 共存时按 60%/40% 加权。该方式在跨个体应用时存在明显偏差：健康 55 岁用户若常态 HRV 稳定在 30 ms，将被持续判定为高负荷；而常态 90 ms 的 25 岁用户骤降至 50 ms 时已处于显著应激，却难以触发警示。

面向 Apple Watch 稀疏采样的现代统计学实践（以 2026 年 Metrya 公开规范及 WHOOP 自然生活归一化流程为代表）普遍包含四个步骤：

1. **自然对数变换**：HRV 原始毫秒分布显著右偏，对数变换 $\ln(\text{HRV})$ 可改善正态性，确保低基线与高基线个体在同等比例下降时获得一致的偏离权重。
2. **昼夜时相分桶基线**：鉴于自主神经活性具有显著昼夜节律（夜间偏高、午后生理性偏低），按时段（如晨/午/晚/夜 4 桶或分小时桶）维护过去 28 天的滑动中位数基线，并严格隔离 SDNN 与 RMSSD 数据源。
3. **带下限约束的稳健标准化**：以四分位距（IQR）或中位数绝对偏差（MAD）替代易受离群值支配的标准差，并设置最小离散度下限（Spread Floor），避免静息方差极小的个体因正常生理微动触发误报。
4. **非对称定标与时效衰减**：将个人常态中位基线定标于 0–100 区间中的 35 分而非 50 分（Cadence v5 将清醒静息中位定标于 26 分），避免常态读数呈现偏高观感；对超过 3 小时的读数标记为陈旧（Stale），且在 10–14 天冷启动期内避免输出不可靠结论。

### 范式二：非代谢性附加 HRV 下降模型（AddHRVr）

多数商业设备处理体力活动时仅采取运动期屏蔽策略，导致轻度走动、站立汇报或短距活动期间出现大量监测空白。源自 Myrtek「附加心率」理论、由 Verkuil 等人（2016）与 Brown 等人（2020）系统化的非代谢性附加 HRV 下降模型（AddHRVr）提供了定量解耦思路。

该框架为个体建立加速度（代谢负荷）与 HRV 之间的个性化逆回归模型，用以预测当前活动水平对应的代谢预期 HRV。当实测 HRV 持续低于预测值至少 2 个标准误（2 SE）且持续不少于 7.5 分钟（连续 15 个 30 秒窗口）时，判定发生非代谢性心理压力或担忧事件。7.5 分钟的持续时长依据「持续激活假说（Prolonged Activation Hypothesis）」设定——瞬时反应属正常生理适应，唯有持续性迷走受抑才会累积稳态负荷（Allostasis）。Brown 等人（2020）系统比较了 6 种个性化标定协议（实验室阶梯运动、每小时前 10 分钟、连续 3 小时各取 10 分钟、四分位运动分箱、24 小时自然生活全量数据、跨日 n → n+1 泛化），结果表明无需依赖实验室标定，直接利用自然生活 24 小时数据拟合个体逆回归模型效果最优（日均检出 11.4 次事件，实验室标定仅检出 3.6 次），次优方案为连续 3 小时各取 10 分钟；论文同时报告该框架与受试者自评压力及担忧发作的时间匹配度最高可达 85.7%。

### 范式三：多模态生理模型与正交传感器融合

为弥补单一心血管通道的混杂局限，主流硬件厂商沿三条传感融合方向展开探索。Garmin 搭载的 Firstbeat 引擎依托数千次实验室测试与逾 10 万次现场评估构建生理数字模型，通过分析 24 小时逐拍 RR 间期（技术综述称其以 5 Hz 重采样并经 0.03–1.2 Hz 带通滤波，联合 RMSSD、HF、LF 与 RSA 振幅输入决策树），反演估算呼吸速率与摄氧量（VO₂），从而在生理逻辑上分离「高激活 + 高代谢摄氧需求（体力活动）」与「高激活 + 相对偏低摄氧需求 + 低于静息基准 HRV（生理压力）」，并积分形成 Body Battery 身体电量。Oura Ring 依托指端小动脉解剖位置优势，引入指部皮肤温度下降作为交感驱动外周血管收缩的辅助证据，并在运动结束后自动标注 Post-activity stress。Google / Fitbit 在 Sense 2 与 Pixel Watch 2+ 中引入全天连续皮肤电活动（cEDA），利用汗腺仅受交感胆碱能纤维支配的特性，联合心率、HRV 与皮温训练经模拟面试及心算标定的机器学习模型。然而，独立验证研究表明腕部 Fitbit EDA 相对胸带参比设备 EQ02 存在较大方差（偏差 -3.31 至 1.53 µS，一致性界限宽达 -12.92 至 10.29 µS），且同样无法分辨情绪效价；这也促使 Google 于 2026 年 5 月 19 日下线 1–100 压力管理分值，转向定性 Resilience 评级并强调配合情绪日志解读。

### 范式四：连续时间点过程状态空间滤波

传统 60 秒至 5 分钟滑动窗口 HRV 估计始终面临时间分辨率与估计方差的固有权衡。Barbieri 等人（2005）提出、Wickramasuriya 与 Faghih（2020）拓展至多模态唤醒追踪的点过程自适应状态空间滤波（Point-Process State-Space Filtering）从随机过程层面突破了窗口约束。该方法不对心跳序列做等间隔重采样，而是将其建模为连续时间点过程，以历史依赖逆高斯分布（HDIG）定义条件强度函数（CIF），使当前 RR 间期均值取决于过去最多 q = 8 拍历史与潜在交感唤醒状态 x_k；鉴于交感激活缩短心拍周期，状态耦合系数 $\eta$ 严格取负值（在 $\{-10^{-6}, \dots, -10^{-1}\}$ 网格中经最大似然优选）。系统在期望最大化（EM）框架内运行类卡尔曼贝叶斯前向滤波（预测先验状态并以牛顿法完成非线性观测更新，存在皮肤电通道时可同步融合伯努利 SCR 发生概率及连续幅值）与后向平滑，并利用时间重标度定理的 KS 检验评估拟合优度。该概率框架不仅能输出低延迟连续唤醒轨迹与后验方差，而且天然兼容数据缺失（缺失时仅执行状态预测并自动展宽置信区间）。

<!-- FIGURE:paradigm_matrix -->

## 五、机器学习与深度学习在实时压力识别中的进展与泛化挑战

随着 WESAD、SWELL-KW、UBFC-Phys 与 Nurse-Stress 等公开基准数据集的建立，机器学习与深度学习在实验室压力分类任务上取得了较高指标。但在向真实穿戴环境部署前，有必要客观审视实验室性能与自然生活泛化能力之间的落差及其方法学成因。

### 公开数据集与混合架构基准

在应用最广泛的实验室数据集 WESAD（15 名受试者，RespiBAN 700 Hz 胸带与 Empatica E4 手环 64 Hz BVP / 4 Hz EDA 与皮温 / 32 Hz 加速度，包含中性、TSST 压力、娱乐三类状态）上，严格留一受试者交叉验证（LOSO）呈现出清晰的模态与模型特征。Schmidt 等人（ICMI 2018）的原始基准显示，在压力 vs 非压力二分类中，仅依靠腕部 BVP 提取的 HR/HRV 特征，线性判别分析（LDA）即达 85.83% 准确率（F1 = 83.08%，随机森林 84.18%），略高于胸带单 ECG（LDA 85.44%，F1 = 81.31%）并优于腕部单 EDA（AdaBoost 79.71%，F1 = 75.34%）；多模态融合后准确率升至 93.12%（LDA，F1 = 91.47%）。然而，纳入娱乐状态的三分类任务最高仅约 79.57%–80%，进一步印证单纯生理信号难以有效分离积极兴奋与心理压力。

2026 年的架构演进表明，「领域手工特征 + 深度表征」的混合范式整体优于纯黑盒端到端网络。2026 年 10 月发表于 PLOS ONE 的可解释 CNN-LSTM-Transformer 多模态模型（中层融合 ECG、EDA 与呼吸）在 WESAD 严格 LOSO 下主评测达 94.8% 准确率（F1 = 93.9%，AUC = 0.97，对比分析峰值达 97.3%、AUC = 0.992）。消融实验显示，单模态 ECG、EDA、呼吸准确率分别为 80.2%、76.1% 与 71.5%；移除手工生理特征分支导致准确率下降 2.8%（F1 下降 0.03），将 CNN-LSTM 替换为纯 1D-CNN 则导致准确率下降 3.1%；Grad-CAM 与注意力权重可视化证实模型主要聚焦于 ECG R 波峰与时相性 EDA 变化。同年 Sensors 报道的一项混合特征研究针对降采样至 20 Hz 的胸带 EDA，将 20 维手工交感特征与 32 维有监督卷积自编码器潜变量拼接为 52 维输入，在 WESAD LOSO 上仅用轻量 KNN（k = 7）即实现 98.62% 准确率（灵敏度 97.58%，特异度 98.92%），而纯无监督自编码器仅约 54.2%–55%。其他基准方面，模拟知识办公打断与时间压力的 SWELL-KW（25 名受试者，每人约 3 小时）单库 HRV 模型准确率达 88.64%（F1 = 82.75%），结合 ANOVA 特征筛选的 1D-CNN 进一步提升了多分类性能；56 人的 UBFC-Phys 社交压力库上，基于视频提取的远程 PRV 特征亦取得了 85.48% 的分类准确率。

### 自然生活泛化衰减与四类方法学问题

脱离静坐且提前 3 小时禁绝咖啡因、烟草与酒精的受控实验室后，分类器性能普遍显著回落。经典的 cStress 研究（Hovsepian 等，2015，AutoSense 胸带 ECG 与呼吸 SVM 模型）在实验室获得 93% 准确率（召回率 88.6%，误报率 4.65%，AUC = 0.96），但部署至真实生活环境（1,060 条瞬时自评、逾 1,000 小时数据）并叠加贝叶斯网络补偿生理应激与主观记忆滞后后，中位准确率降至 72%（F1 = 0.71，AUC 降至 0.60）。跨数据集迁移实验进一步揭示了域偏移脆弱性：在 WESAD 上接近饱和（AUROC = 0.99）的模型，迁移至新冠疫情期间医院轮班采集的 Nurse-Stress 真实职场数据集（约 1,250 小时）及运动压力数据集时，合并 AUROC 分别跌至 0.60（95% CI `0.52–0.68`）与 0.59（95% CI `0.51–0.67`），复杂深度变体未表现出对简单基线的优势。2024 年 JMIR 针对 19 项学生穿戴 AI 压力监测研究的系统综述与 Meta 分析亦指出，尽管合并准确率为 0.856（95% CI `0.70–0.93`），但平均灵敏度仅 0.755、特异度 0.744、F1 分数 0.759，尚不足以脱离标准量表独立用于临床评估。

实验室指标与真实场景之间的显著落差，主要源于四类方法学与系统约束：

1. **窗口重叠导致的数据泄漏**：部分报告 95%–99.9% 准确率的研究采用高重叠滑窗切分生理序列并随机划分训练/测试集，使相邻窗口共享大部分原始心拍，导致评估指标混入时间自相关记忆。一项严格执行无重叠切窗、遵循 1:10 特征样本比（仅选用 MeanRR、RMSSD、HF 三项核心特征）并采用嵌套留一组交叉验证（Nested LOGO CV）的研究显示，随机森林在区分「压力 vs 节律深呼吸放松」时 F1 达 89.2%（跨数据集 86.3%），但在更贴近日常办公的「压力 vs 中性静息」任务中，主数据集准确率仅 60.8%（F1 = 56.2%），独立二次数据集准确率仅 70.3%（F1 = 65.8%），49.1% 的真实压力样本发生漏检。
2. **类别不平衡掩盖漏报风险**：日常监测中非压力时段显著多于高压时段。在一项面向 WESAD 腕部数据（基线 452 窗 vs 压力 239 窗，约 2:1）的端侧 TinyML int8 量化神经网络（5 → 20 → 10 → 2）评测中，关闭类别自动加权时模型总体准确率达 77.0%，但压力召回率仅 38.5%（漏报逾六成真实高压）；启用类别自动加权后，总体准确率基本维持不变（76.3%），压力召回率则提高 48.0 个百分点至 86.5%。因此，性能评测应以混淆矩阵、压力召回率与精确率-召回率曲线为核心依据，避免单独依赖总体准确率。
3. **跨个体分布漂移与小样本个性化**：在上述 WESAD 15 人腕部评测中，群体 LOSO 模型在不同受试者间波动剧烈（跨折范围 54.4%–98.3%，留出子集低至 52.6%）；而按每类前 70% 时间片校准、后 30% 评测（类内时间切分以避免类别缺失）执行个性化微调后，所有受试者表现均持平或改善，对偏离群体均值的个体提升尤为显著（S10 +47.4 pp，S14 +33.3 pp）。为降低新用户冷启动标注负担，当前研究普遍采用三阶段域适应与人机协同（Human-in-the-Loop）策略：离线预训练通用 1D-CNN 骨干；采集新用户无标签 PPG/EDA，经梯度反转域判别器执行无监督特征对齐；借助低打扰确认提示（如询问过去 5 分钟主观压力状态）收集少量真值并结合元学习持续校准。
4. **端侧功耗、推理延迟与隐私权衡**：据工程测算，持续开启绿光 PPG 监测心率约消耗 3–10 mW，持续运行红光与近红外监测血氧消耗 10–50 mW；在优化后的低功耗智能指环原型（PMC 2025）中，通过极低占空比 LED 驱动与模拟前端设计，整机实时采传平均电流降至 0.59 mA（蓝牙传输 201 µA、LED 驱动 179 µA、四通道 100 Hz PPG 读出 157 µA）。可见持续将高频原始波形经蓝牙回传手机并不具备能耗优势。在资源受限的 Cortex-M 微控制器（RAM 数 KB 至 256 KB、Flash <1–2 MB、功耗 <3 mW）上部署剪枝及 int8 量化模型（如 STM32WB55 运行 TimePPG-Small 延迟 21.3 ms、单次推理能耗 0.735 mJ，接近单次 BLE 传输的 0.52 mJ），或引入按信号复杂度动态调度本地与手机协同推理的混合框架（如 CHRIS 较单端方案降低表端能耗最高 2.03 倍，允许 7.16 BPM MAE 时降幅达 3.03 倍），可在满足实时性与续航的同时将敏感生理数据留存于终端本地。

## 六、工程部署规范：高频预警贝叶斯控制与五层解耦架构

将生理规律、硬件传感边界与建模结论转化为可长期运行的生产系统，首要解决高频实时提醒中的基率效应（Base-Rate Fallacy），进而按分层架构组织全链路实现。

### 高频检测的贝叶斯基率效应与双重确认滞后门控

假设用户每日清醒佩戴 16 小时（960 分钟），系统按每 6 分钟评估一次（单日 160 次检测），且个体全天处于显著心理高压状态的时间占比（先验基率 Prevalence）为 5%–15%（约 48–144 分钟）。在此条件下，即便底层分类器达到穿戴领域较高的 85% 灵敏度与 90% 特异度，若单次超过阈值即触发推送，在 10% 先验基率下其阳性预测值（PPV）为：

$$\text{PPV}_{\text{single}} = \frac{\text{Sens} \cdot p}{\text{Sens} \cdot p + (1 - \text{Spec})(1 - p)} = \frac{0.85 \times 0.10}{0.85 \times 0.10 + 0.10 \times 0.90} \approx 48.6\%$$

即超过半数告警属于假阳性，日均误报达 14.4 次，短期内极易诱发警报疲劳甚至次生健康焦虑。

<!-- FIGURE:bayesian_ppv -->

借鉴 Metrya 滞后告警与 Verkuil 持续激活准则，引入双重确认滞后门控（Dual-Confirmation Hysteresis）可有效抑制该效应：仅当连续两个评估窗口均确认高压，或单次高置信度 HRV 骤降同步获得邻近静息心率抬升的跨通道印证时，方触发提醒。由于真实心理应激在数分钟至数十分钟内具有时间延续性（相邻双窗留存概率近似 $\text{Sens}^2$），而瞬时体位调整或手腕微动引起的偶发误报在相邻窗口间近似独立（联合假阳性概率降至 $(1-\text{Spec})^2$），同一分类器（85% 灵敏度 / 90% 特异度，10% 先验基率）的 PPV 可由 48.6% 提升至 88.9%，日均误报下降 90% 至 1.44 次；若进一步结合活动门控与个体校准使性能达到 90% 灵敏度与 95% 特异度，双重确认下的 PPV 可达 97.3%，日均误报降至 0.36 次。

### 跨代硬件兼容的五层解耦工程架构

为同时兼容存量低频手表与 2026 年 Apple Watch Series 12 / Ultra 4 等高频新终端，Cadence 将实时压力引擎划分为五层解耦架构逐步落地：

<!-- FIGURE:v5_pipeline -->

1. **第一层（前端信号防御与质量门控）**：自研固件端采用切线交点（n_T）或一阶导数最大斜率点（n_A）定位脉搏周期，并部署自适应带通滤波与加速度计参考降噪；依托 Apple HealthKit 的终端优先经 `HKHeartbeatSeriesQuery` 提取原始心拍序列，执行 Lipponen–Tarvainen 局部自适应早搏/漏检分类，再按缺失形态（离散插值与突发直接剔除）清洗后计算 RMSSD。每个评估窗口须绑定 0–1 信号质量指数（SQI），低于阈值一律拒判。
2. **第二层（动态运动恢复期与非代谢活动解耦）**：摒弃对所有运动统一屏蔽 45 分钟的粗粒度规则。参照 WHOOP 23,665 次跑步的剂量响应规律，依据运动心率储备负荷动态设定恢复标签期：轻度活动后可较快恢复评估，中高强度训练后 180–300 分钟内持续存在的心率抬升与 RMSSD 受抑应显式标注为体能恢复期负荷，避免与心理压力混淆。在具备连续加速度权限的设备上，可并行维护基于过去 24 小时或连续 3 小时自然数据拟合的个体化 AddHRVr 逆回归残差，覆盖静坐与轻度活动间隙。
3. **第三层（跨代硬件平滑适配与多源基线隔离）**：面向 iOS 27 / watchOS 27 单日最高 17,280 条心率与 288 条 HRV 的高频场景，数据访问层应全面采用增量锚定查询（Anchored Queries）与统计聚合接口，同时保留针对 HealthKit 未全量写入情形的稀疏降级路径。系统须严格隔离旧机型的 `SDNN` 与新机型的 `heartRateVariabilityRMSSD`，按「指标类型 × 设备来源 × 昼夜时段」维护 28–30 天滑动对数中位数与带下限约束的稳健离散度；在分钟级快轨之外叠加跨日稳态慢轨（如滚动 HRV-CV），用于识别持续数日的慢性职业倦怠或感染前兆。
4. **第四层（多特征融合、类别加权与多级预警阀门）**：在端侧算力预算内融合心率偏离、短时 RMSSD、个人基线 Z 值及可用正交模态（外周皮温下降、cEDA 尖峰）；离线模型训练须启用类别自动加权以保障高压召回率，在线推理优先引入状态平滑抑制输出抖动。主动推送均须通过双重确认滞后、最小冷却期、夜间免打扰与单日上限四重约束，禁止低置信度或超过 3 小时的陈旧读数触发提醒。
5. **第五层（效价归因、克制表达与生物反馈闭环）**：界面展示应避免临床诊断式措辞与高精度焦虑化评分，客观呈现生理状态分级、相对个人基准的偏离幅度与数据时效性。当系统确认高置信度高压事件时，可通过单步微交互引导用户补充情境与效价标签（如专注工作、咖啡因/酒精、积极兴奋、焦虑疲惫），既辅助自我觉察，也为小样本个性化校准沉淀高质量标注。针对确认的负面心理压力，无缝衔接经生理学验证的 0.1 Hz（约每分钟 6 次）节律慢呼吸生物反馈——该共振频率可最大化压力反射敏感度与呼吸性窦性心律不齐，通常在 2–3 分钟内即可诱发可观测的 RMSSD 回升，使实时监测形成完整的自主神经调节闭环。

---

## 七、参考文献（91 篇）


1. Apple Watch uses three different algorithms for heart rate — https://www.empirical.health/blog/apple-watch-hr-monitor-algorithms/
2. I bought the expensive Apple Watch app 'StressWatch Pro'｜Kazuhiko — https://note.com/kazuhiko0317/n/n3ec9f71ae83f?hl=en
3. StressWatch 官方 FAQ — https://docs.ideation.love/stresswatch/zh_cn/principle/frequently-asked-questions.html
4. How Wearable Stress Scores Are Calculated (Sahha) — https://sahha.ai/blog/how-wearable-stress-scores-are-calculated/
5. Stress Monitoring Devices Compared (Welltory) — https://welltory.com/blog/stress-monitoring-devices-compared
6. How different wearables measure HRV: SDNN vs RMSSD — https://www.empirical.health/blog/how-wearables-measure-hrv/
7. Five-Second Heart Rate: What Changes for HealthKit Apps — https://blakecrosley.com/blog/five-second-heart-rate-healthkit
8. How Often Does Apple Watch Measure HRV? - Wellhero — https://wellhero.co/how-often-does-apple-watch-measure-hrv/
9. Apple Watch Series 12, iOS 27 and RMSSD in HealthKit - Momentum — https://www.themomentum.ai/blog/apple-watch-series-12-ios-27-rmssd-healthkit
10. Apple Watch Recovery HRV vs HRV: What Changed — https://www.cortisolscore.com/blog/apple-watch-recovery-hrv
11. A robust algorithm for heart rate variability time series artefact correction (Lipponen & Tarvainen, 2019) — https://www.fitnesshrv.com/references/Lipponen_new_kubios_method_2019.pdf
12. Optimal fiducial points for pulse rate variability analysis (Peralta et al., 2019) — https://diec.unizar.es/~laguna/personal/publicaciones/Peralta2019PhysiolMeas.pdf
13. Prolonged Non-metabolic Heart Rate Variability Reduction as a Physiological Marker of Psychological Stress in Daily Life — https://pmc.ncbi.nlm.nih.gov/articles/PMC5054058/
14. Assessing New Methods to Optimally Detect Episodes of Non-metabolic Heart Rate Variability Reduction - Frontiers — https://www.frontiersin.org/journals/neuroscience/articles/10.3389/fnins.2020.564123/pdf
15. PMC10237460 — https://pmc.ncbi.nlm.nih.gov/articles/PMC10237460/
16. MDPI Sensors 2021, 21(12), 3998 — https://www.mdpi.com/1424-8220/21/12/3998
17. Stress and Heart Rate Variability: A Meta-Analysis and Review of the Literature (PubMed) — https://pubmed.ncbi.nlm.nih.gov/29486547/
18. Stress and Heart Rate Variability: A Meta-Analysis and Review of the Literature (PMC) — https://pmc.ncbi.nlm.nih.gov/articles/PMC5900369/
19. Firstbeat Stress and Recovery White Paper — https://www.firstbeat.com/wp-content/uploads/2015/10/Stress-and-recovery_white-paper_20145.pdf
20. Stress and Heart Rate Variability: A Meta-Analysis and Review of the Literature (ResearchGate) — https://www.researchgate.net/publication/323455008_Stress_and_Heart_Rate_Variability_A_Meta-Analysis_and_Review_of_the_Literature
21. Relationship between heart rate variability and differential patterns — https://pmc.ncbi.nlm.nih.gov/articles/PMC12889120/
22. Heart Rate Variability (HRV), Cortisol, and Trait Anxiety in Mid-Life — https://epublications.marquette.edu/cgi/viewcontent.cgi?article=1693&context=theses_open
23. Differentiating Physical and Psychological Stress Using Wearable Sensors — https://arxiv.org/html/2604.12671v1
24. Prenatal stress assessment using heart rate variability and salivary cortisol (PLOS ONE) — https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0274298
25. Oura Data Reveals the True Impact of Alcohol on Sleep — https://ouraring.com/blog/how-does-alcohol-impact-oura-members/
26. What Alcohol Really Does to Your Body, and Why Many WHOOP Members Are Drinking Less — https://www.whoop.com/us/en/thelocker/research-alcohol-effect-on-your-body/
27. Real-world effects of alcohol on heart rate, sleep, and physical activity (PLOS Digital Health) — https://journals.plos.org/digitalhealth/article?id=10.1371/journal.pdig.0001284
28. Garmin Stress Score Explained: What the 0–100 Number… - Century — https://joincentury.app/blog/2026-11-26-garmin-stress-score-explained
29. Associations Between Ecological Momentary Assessment and Passive Sensor Data in a Large Student Sample (ResearchGate) — https://www.researchgate.net/publication/394166812_Associations_between_ecological_momentary_assessment_and_passive_sensor_data_in_a_large_student_sample
30. Associations between ecological momentary assessment and passive sensor data (Leiden University) — https://scholarlypublications.universiteitleiden.nl/download/1887/4291363/1?col=81522199280002711
31. PMC12647429 — https://pmc.ncbi.nlm.nih.gov/articles/PMC12647429/
32. Apple WatchのHRVでストレスはわかる？ - Moodji — https://www.moodji.net/ja/apple-watch/hrv-stress/
33. Discover Oura's Daytime Stress Feature - The Pulse Blog — https://ouraring.com/blog/daytime-stress-feature/
34. 腕時計は、緑の光で脈を数えている｜未来のFuture - note — https://note.com/miraino_future8/n/n45af779aeb35
35. How Fitness Trackers Work: PPG, Accelerometer & Sensors Explained — https://www.jointcorp.com/how-fitness-trackers-work-ppg-accelerometer-sensors-explained/
36. Apple Watchの心拍変動（HRV）：何が読み取れ、何が読み取れないか — https://wbck.tokyo/archives/6044
37. Track your AFib History with Apple Watch - Apple Support (HK) — https://support.apple.com/en-hk/108375
38. Apple Watch Heart Rate & HRV Measurement Frequency - Reddit — https://www.reddit.com/r/AppleWatch/comments/1wzw05s/apple_watch_heart_rate_hrv_measurement_frequency/
39. How HRV Actually Works - Terra Research — https://tryterra.co/research/how-hrv-actually-works
40. 400万用户的Stress Watch 是一个bad idea ？？ · AI炼金术 (Podwise) — https://podwise.ai/episodes/3594755
41. 400万用户的Stress Watch 是一个bad idea ？？对话100 Bad Ideas工作室创始人Alex - AI炼金术 (Apple Podcasts) — https://podcasts.apple.com/nl/podcast/400%E4%B8%87%E7%94%A8%E6%88%B7%E7%9A%84-stress-watch-%E6%98%AF%E4%B8%80%E4%B8%AA-bad-idea-%E5%AF%B9%E8%AF%9D100-bad-ideas%E5%B7%A5%E4%BD%9C%E5%AE%A4%E5%88%9B%E5%A7%8B%E4%BA%BAalex/id1671502201?i=1000703004980
42. 少数派 StressWatch 相关文章 — https://sspai.com/post/83009
43. HKHeartbeatSeriesQuery | Apple Developer Documentation — https://developer.apple.com/documentation/healthkit/hkheartbeatseriesquery
44. Improved HRV analysis using iOS13, Watch OS6 and RR intervals available in Health (HRV4Training) — https://www.hrv4training.com/blog2/apple-watch-update-improved-hrv-analysis-using-ios13-watch-os6-and-rr-intervals-available-in-health
45. StressWatch の HRV は、なぜ Apple Health の数値と異なるのですか — https://docs.ideation.love/stresswatch/jp/principle/why-are-different-from-apple-health.html
46. 压力刷新模式 - StressWatch 测量的什么压力？基础原理是什么？ — https://docs.ideation.love/stresswatch/zh_cn/guide/update-mode.html
47. 从StressWatch 聊起：我们该如何看待HRV 和压力监测硬件？ - 少数派 — https://sspai.com/post/84456
48. HRV Stress Score for Apple Watch: Your Baseline, Not Everyone's (Metrya) — https://metrya.app/blog/hrv-stress-apple-watch/
49. Pulse Rate Variability vs HRV: When PPG Agrees with ECG | ChatPPG — https://chatppg.com/blog/pulse-rate-variability-vs-hrv
50. Heart Rate Variability (HRV) and Pulse Rate Variability (PRV) (Frontiers in Physiology) — https://www.frontiersin.org/journals/physiology/articles/10.3389/fphys.2020.00779/pdf
51. Estimation of heart rate variability from finger photoplethysmography during rest, mild exercise and mild mental stress — https://www.researchgate.net/publication/357212085_Estimation_of_heart_rate_variability_from_finger_photoplethysmography_during_rest_mild_exercise_and_mild_mental_stress
52. Heart Rate Variability (HRV) and Pulse Rate Variability (PRV) (PMC7390908) — https://pmc.ncbi.nlm.nih.gov/articles/PMC7390908/
53. Beyond Motion Artifacts: Optimizing PPG Preprocessing for Accurate HRV — https://arxiv.org/html/2510.06158v1
54. A Novel Approach for Motion Artifact Reduction in PPG Signals Based on AS-LMS Adaptive Filter — https://www.researchgate.net/publication/260543029_A_Novel_Approach_for_Motion_Artifact_Reduction_in_PPG_Signals_Based_on_AS-LMS_Adaptive_Filter
55. A robust algorithm for heart rate variability time series artefact correction using novel beat classification (ResearchGate) — https://www.researchgate.net/publication/334529575_A_robust_algorithm_for_heart_rate_variability_time_series_artefact_correction_using_novel_beat_classification
56. PMC9371086 — https://pmc.ncbi.nlm.nih.gov/articles/PMC9371086/
57. Using the Lomb-Scargle Periodogram for HRV analysis (ADInstruments) — https://www.adinstruments.com/blog/using-lomb-scargle-periodogram-hrv-analysis
58. Lomb-scargle periodogram applied to heart rate variability study (Semantic Scholar) — https://www.semanticscholar.org/paper/Lomb-scargle-periodogram-applied-to-heart-rate-Fonseca-Netto/973a1057a9d438e668aeba8a7350442fc6a65fa7
59. Spectral Analysis of Heart Rate Without Resampling — https://cinc.org/authors_kit/papers/latex/example2/example2.pdf
60. An Overview of Heart Rate Variability Metrics and Norms - Frontiers — https://www.frontiersin.org/journals/public-health/articles/10.3389/fpubh.2017.00258/full
61. PMC11588943 — https://pmc.ncbi.nlm.nih.gov/articles/PMC11588943/
62. Baevsky Stress Index - Wellhero — https://wellhero.co/baevsky-stress-index/
63. The LF/HF ratio does not accurately measure cardiac sympatho-vagal balance (Billman, 2013) — https://www.frontiersin.org/journals/physiology/articles/10.3389/fphys.2013.00026/pdf
64. Stress Measurement with Apple Watch and Google Watch - Fitrockr — https://www.fitrockr.com/help-center/stress-measurement-with-apple-watch-and-google-watch/
65. Daytime Stress - Oura Member Care — https://support.ouraring.com/hc/articles/21205822135315-Daytime-Stress
66. Garmin Stress Level - the5krunner — https://the5krunner.com/garmin-features/health/stress-level/
67. Prolonged Non-metabolic Heart Rate Variability Reduction (ResearchGate) — https://www.researchgate.net/publication/301933988_Prolonged_Non-metabolic_Heart_Rate_Variability_Reduction_as_a_Physiological_Marker_of_Psychological_Stress_in_Daily_Life
68. A mixed filter algorithm for sympathetic arousal tracking from skin conductance and heart rate — https://pmc.ncbi.nlm.nih.gov/articles/PMC7179889/
69. Analysis of Heartbeat Dynamics by Point Process Adaptive Filtering (Barbieri et al., 2005) — https://www.researchgate.net/publication/7368565_Analysis_of_Heartbeat_Dynamics_by_Point_Process_Adaptive_Filtering
70. WESAD - Wearable Stress and Affect Detection - ChatPPG — https://chatppg.com/research/datasets/wesad
71. Best wearable datasets for stress and emotion detection - ChatPPG — https://chatppg.com/research/topics/ppg-stress-workload-datasets
72. A multimodal sensor dataset for continuous stress detection of nurses in a hospital (Nurse-Stress) — https://pubmed.ncbi.nlm.nih.gov/35650267/
73. The SWELL knowledge work dataset for stress and user modeling (TNO) — https://repository.tno.nl/SingleDoc?docId=42707
74. Schmidt et al. (ICMI 2018) WESAD paper — https://ubi29.informatik.uni-siegen.de/usi/pdf/ubi_icmi2018.pdf
75. An interpretable multimodal deep learning model for physiological stress detection (PLOS ONE) — https://journals.plos.org/plosone/article/file?type=printable&id=10.1371/journal.pone.0360314
76. Hybrid Feature Learning for Wearable Stress Detection - MDPI — https://www.mdpi.com/1424-8220/26/11/3451
77. SWELL-Knowledge Worker Dataset — http://cs.ru.nl/~skoldijk/SWELL-KW/Dataset.html
78. Multi-Class Stress Detection Through Heart Rate Variability: A Deep Neural Network Based Study — https://cms.simula.no/sites/default/files/2024-01/Multi-Class_Stress_Detection_Through_Heart_Rate_Variability_A_Deep_Neural_Network_Based_Study.pdf
79. Developing Standards for a Model Reference Dataset for Multimodal Human Stress Identification — https://www.researchgate.net/publication/394103063_Developing_Standards_for_a_Model_Reference_Dataset_for_Multimodal_Human_Stress_Identification
80. cStress: Towards a Gold Standard for Continuous Stress Assessment (PubMed) — https://pubmed.ncbi.nlm.nih.gov/26543926/
81. cStress: Towards a Gold Standard for Continuous Stress Assessment (PMC) — https://pmc.ncbi.nlm.nih.gov/articles/PMC4631393/
82. Personalised vs. Population-Level Baselines for Stress Detection in Wearables — https://oro.open.ac.uk/112554/9/SAGEXP%20Wearables.pdf
83. Stress Detection from Multimodal Wearable Sensor Data (arXiv) — https://arxiv.org/html/2508.10468v1
84. Strategies for Reliable Stress Recognition: A Machine Learning Perspective — https://pmc.ncbi.nlm.nih.gov/articles/PMC11126126/
85. An Adaptive System for Wearable Devices to Detect Stress Using Domain Adaptation — https://arxiv.org/html/2407.15252v1
86. PPG Continuous SpO2 Monitoring Wearables - ChatPPG — https://chatppg.com/blog/ppg-continuous-spo2-monitoring-wearables
87. PPG Heart Rate Sensor Explained: Optical Modules, Multi-LED - ChatPPG — https://chatppg.com/blog/ppg-heart-rate-sensor-explained
88. Development of a Rotation-Robust PPG Sensor for a Smart Ring (PMC12567997) — https://pmc.ncbi.nlm.nih.gov/articles/PMC12567997/
89. Deployment of TinyML-Based Stress Classification Using Computational Constrained Health Wearable — https://www.researchgate.net/publication/388938205_Deployment_of_TinyML-Based_Stress_Classification_Using_Computational_Constrained_Health_Wearable
90. A Review of TinyML for Human Activity Recognition on Edge Devices - MDPI — https://www.mdpi.com/2504-4990/8/9/271
91. Exploring the Impact of Wearable Devices on Perceived Stress (University of Twente) — https://essay.utwente.nl/essays/100047
