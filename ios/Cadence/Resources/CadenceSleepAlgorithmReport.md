# Cadence 睡眠与恢复算法：实现规范与研究报告

> 我们将 Cadence 的算法开源，以帮助共同研究完善。本文档系统记录 Cadence 睡眠质量、睡眠银行、今日电量（准备度）、夜间体征归因与端侧打鼾评估的理论依据、数学模型、客户端现行参数及工程限制，全部内容离线内置，供专业研究者与开发者独立审阅、复现与改进。

## 导言

面向消费级可穿戴设备设计睡眠与自主神经恢复算法，首要约束来自数据源的异构性与代际分层。在当前 Apple 生态中，硬件采集能力存在明显断层：2026 年 9 月发布的 Apple Watch Series 12 与 Ultra 4 配合 iOS 27，后台光学心率采样最高可达每 5 秒一次、静息 HRV 采样最高每 5 分钟一次，并在 HealthKit 中新增 `heartRateVariabilityRMSSD` 标识符（尽管高频采样流写入 HealthKit 的保留比例及系统原生 Recovery HRV 的内部定义尚未公开）；与此同时，大量存量 Series 11 / Ultra 3 及更早机型仍沿用默认每 4 小时一次（开启不规则心律通知为每 2 小时、房颤历史为每 15 分钟）的稀疏 `SDNN` 机制。

若忽视上述平台差异，将 `SDNN` 与 `RMSSD` 混入同一基线、直接以日间结算的 `restingHeartRate` 替代夜间恢复心率，或尝试基于手表稀疏血氧估算临床氧减指数（ODI），均会破坏个人基线的统计一致性并引入系统性偏差。

本文档公开 Cadence 在 iPhone 与 Apple Watch 端侧的算法设计与工程取舍，涵盖六个部分：客户端现行实装与研究蓝图的逐项对照、Apple 平台 HealthKit 数据边界、睡眠质量与不对称睡眠债建模、基于分层 HRV 与多体征归因的今日准备度模型、距离无关的端侧打鼾声学评估架构，以及冷启动贝叶斯收缩、信号清洗与无临床多导睡眠监测（PSG）条件下的独立验证方案。

<!-- FIGURE:cadence_architecture -->

## 客户端现行实现与研究蓝图对照

为便于研究者区分“研究设计的完整架构”与“客户端当前执行的代码”，下表将 Cadence 现行生产实现（`SleepRecoveryScorer.swift`、`HealthModels.swift` 与 `HealthKitService.swift`）和本文研究蓝图逐项对照。所有生理信号处理与评分计算均在设备端离线执行，原始健康数据不经由云端传输。

| 模块 | 研究设计蓝图 | 客户端现行实现（`SleepRecoveryScorer.swift`） | 状态 |
| --- | --- | --- | --- |
| **睡眠质量（0–100）** | 六维非线性加权（时长 32% / 效率与潜伏期 14% / 连续性 14% / 年龄自适应结构 16% / 夜间心血管 14% / 入睡规律 10%）与 r < 0.82 时长软门控 | 五维高区分度加权：时长 38%（非对称高斯衰减 `diff / 1.45`）、双模式入睡效率与觉醒连续性 18%、经 Apple Watch 特性校准的深睡/REM 结构 18%、夜间心率下探 12%、圆周作息规律 9% 与 30 分钟平滑最低心率时机 5%；睡眠缺口超过 `0.35 h` 时施加封顶约束；缺失通道按有效权重比例重归一化 | 已实装 |
| **睡眠银行（Sleep Bank）** | 14 天指数衰减状态机（τ = 7.0 天，γ ≈ 0.8669），欠债系数 1.0、还债效率 0.65、盈余系数 0.50（区间 −12 h 至 +2 h） | 近 7 晚线性递减滑动窗口（第 0 晚权重 1.0 递减至第 6 晚 0.4，满 7 晚自然滑出，区间 −10 h 至 +4 h）；20 分钟至 3 小时日间小睡按 `0.80` 折算抵扣（单日上限 `1.5 h`）；依据当日活动消耗动态上调当晚建议需求（步进 `0.05 h`，上限 `+0.75 h`） | 已实装 |
| **今日电量（Daily Readiness）** | 三级隔离 HRV（iOS 27 原生 RMSSD → `HKHeartbeatSeries` 逐拍重构 RMSSD → 独立 SDNN）+ 60 天 MAD/EWMA7 + 夜间第 10 百分位心率 + 腕温与呼吸率 + EWMA-ACWR（12%）+ 周期/饮酒/发烧多体征归因 | 严格分离 `lnRMSSD` 与 `lnSDNN` 个人基线库；经验贝叶斯冷启动（1–3 晚校准、4–14 晚收敛、15 晚起切换个人基线）；五维融合：HRV 28%（0.65 当夜 + 0.35 七日 EWMA，0.25 SD 死区）、睡眠与睡眠银行 27%、夜间心率 20%、EWMA-ACWR 13%、夜间体征稳定性 12%；内置黄体期腕温 `−0.35 °C` 偏移校正与多体征异常护栏 | 已实装 |
| **信号清洗与多源去重** | 7 点 Hampel 滤波抑制 PPG 伪影 + 来源优先级扫描线去重 + 主睡眠与午睡切分 + 可配置跨日分界 | 已实装 7 点 Hampel 滤波、四级可信度扫描线去重（`appleWatchNative > wearableStaged > automaticUnspecified > manualOrInBedOnly`）、主睡眠与小睡分离、60 秒微觉醒桥接、`nightCutoffHour = 18` 跨日归属及单夜起止裁剪校准 | 已实装 |
| **端侧打鼾与呼吸评估** | iPhone 两阶段低功耗声学级联（`vDSP` 门控 + `SoundAnalysis` / 蒸馏 MobileNetV3）+ 呼吸锚定比 `SnoreIndex` + 伴侣声纹分离与 ΔHR 联动 | 当前版本保持零额外录音功耗，仅基于 Apple Watch 夜间血氧、呼吸频率与心率波形提供体征参考；第四章公开完整床头声学检测与 `SnoreIndex` 方案，作为后续研究演进规范 | 研究路线 |

### 现行客户端核心参数规范

- **睡眠质量分级**：`≥85` 很好、`72–84` 不错、`58–71` 一般、`<58` 偏弱。
- **今日电量分级**：`≥85` 精力充沛、`72–84` 状态不错、`58–71` 略显疲惫、`<58` 需要休息。常态中性基线锚定在 `75` 分，以抑制“无明显异常即接近满分”的分布压缩现象。
- **动态就寝窗口推算**：结合近 14 晚惯常醒来时刻、个人基础睡眠目标、当日活动加时与近 7 晚睡眠欠债；存在欠债时每日仅建议提前 `20–45` 分钟，避免单夜大幅提前引发入睡潜伏期延长或节律紊乱。
- **分段图心率曲线拟合**：睡眠分段图叠加的夜间心率采用 Fritsch-Carlson 单调三次 Hermite 样条（确保局部极值处不产生过冲振荡），交互标尺与浮窗读数共用同一解析求值函数。

---

## 一、Apple 生态与 HealthKit 数据边界

算法假设必须严格受限于终端传感器的物理与系统边界。下表整理截至 2026 年底 iOS 与 HealthKit 可读取的九类夜间数据、硬件覆盖条件、采样机制及其工程限制。

| 数据维度 | HealthKit 标识符 | 硬件与系统要求 | 采样频率与生成条件 | 平台限制与算法应对 |
| --- | --- | --- | --- | --- |
| **睡眠分期** | `HKCategoryValueSleepAnalysis`（`inBed`, `awake`, `asleepCore`, `asleepDeep`, `asleepREM`） | Series 4+ / SE / Ultra（watchOS 9+；watchOS 11+ 支持午睡识别） | 三轴加速度计每 30 秒判定一个 Epoch | 2024–2025 模型更新后，Apple 内部校验集四分期中位 κ 升至 0.68（临床留出集为 0.66），清醒期识别准确率由 70% 提升至 79%；手表**仅记录两段睡眠之间的 `awake`**，不直接输出睡前入睡潜伏期。 |
| **夜间心率** | `HKQuantityTypeIdentifier.heartRate` | 全系 Apple Watch | Series 11 / Ultra 3 及更早机型静止时每 5 分钟非重叠窗口写入 1 次（红外 PPG）；Series 12 / Ultra 4 后台最高每 5 秒 1 次 | Series 12 / Ultra 4 每日最高可达 17,280 条样本，且可能以 `count > 1` 聚合形式写入，须采用 `HKAnchoredObjectQuery` 增量同步并按需展开子样本。 |
| **静息心率** | `HKQuantityTypeIdentifier.restingHeartRate` | 全系 Apple Watch | 日间清醒静息状态周期估算，当日结束写入 1 条汇总值 | **不可直接作为晨起恢复指标**；夜间静息心率须从睡眠时间窗内的原始 `heartRate` 序列实时计算第 10 百分位数。 |
| **心率变异性** | `heartRateVariabilitySDNN`、`HKHeartbeatSeriesSample`、iOS 27 `heartRateVariabilityRMSSD` | 全系支持 SDNN 与心跳序列；Series 12 / Ultra 4 配合 iOS 27 支持高密度 RMSSD | 旧款默认每 4 小时、开启不规则心律通知每 2 小时、开启房颤历史每 15 分钟（单次 ≤1 分钟且 ≥10 连续心搏）；S12 / U4 最高每 5 分钟 | `SDNN` 与 `RMSSD` 属不同时域统计量，不存在恒定换算系数，严禁混入同一基线；旧款设备可通过 `HKHeartbeatSeriesQuery` 提取逐拍间期自行重构 RMSSD。 |
| **夜间腕温** | `appleSleepingWristTemperature` | Series 8+ / Ultra 全系 / SE 3 | 睡眠时双温度探头每 5 秒采样，须开启睡眠专注且单夜睡满 ≥4 小时，约 5 晚建立基线 | 仅反映相对个人常态的腕部皮肤温度偏差，**非核心体温或医疗体温计**；更换 Apple Watch 后基线自动重置。 |
| **呼吸率** | `respiratoryRate` | Series 4+（watchOS 8+） | 睡眠追踪开启期间由加速度计周期推算 | 健康成人夜间静息多位于 12–18 次/分，夜际稳定性高于心率，连续多晚抬升对早期感染与过度负荷具有预警意义。 |
| **呼吸紊乱** | `appleSleepingBreathingDisturbances` | Series 9+ / Ultra 2+ / SE 3（watchOS 11+ / iOS 18+） | 三轴加速度计驱动，连续输出每小时事件数；30 天非滚动窗口内 ≥10 晚偏高触发通知 | 对重度阻塞性睡眠呼吸暂停（OSA，AHI ≥30）灵敏度 89.1%、总体特异度 98.5%，但对中度 OSA（AHI 15–<30）灵敏度仅 43.4%，且无法识别单纯打鼾与轻度 OSA。 |
| **血氧饱和度** | `oxygenSaturation` | Series 6+ / Ultra（不含 SE 3 及 2024 年 1 月 18 日后部分美版 LW/A、LS/A 机型） | 静止或睡眠中后台偶发 15 秒采样 | 静息均值误差 <1 个百分点，但单次测量 95% 一致性界限宽达 ±3–4 个百分点，采样频次远低于临床 ODI 所需的 ≥1 Hz 连续监测。 |
| **环境噪音** | `environmentalAudioExposure` | Series 4+ | 后台周期性环境声压级（dB）抽样 | 采样稀疏且缺少频谱事件分类能力，仅可作卧室底噪参考，**无法替代 iPhone 床头麦克风进行打鼾检测**。 |

## 二、睡眠质量评分与睡眠债（Sleep Bank）模型

### 既有方案分析与睡眠医学共识基准

现有主流穿戴产品的睡眠评估呈现出清晰的设计分化。Apple 原生 Sleep Score（watchOS 26 引入、watchOS 26.2 调整分档为 Very Low 0–40、Low 41–60、OK 61–80、High 81–95、Very High 96–100）仅纳入睡眠时长（50 分）、过去 13 晚入睡一致性（30 分）与夜间中断（20 分），结构简洁透明，但刻意剥离睡眠分期与心血管下探，导致饮酒或深夜进食等高代谢负荷夜晚仍可能获得偏高评分。AutoSleep 以目标达成度为核心构建四环评分与 7 天加权 Sleep Bank，并引入夜间心率下探，但其评分分布对用户手动设定的目标时长较为敏感。Oura 将睡眠拆分为七项指标，并将心血管恢复独立归入 Readiness Score；WHOOP 则弱化单夜综合分，侧重依据基础需求、当日应变与累积欠债计算动态睡眠需求（Sleep Need）。

Cadence 研究模型整合上述思路，构建六维 0–100 分评估框架，核心生理阈值严格溯源于两项权威共识：美国睡眠医学学会与睡眠研究学会联合共识（Watson et al., 2015）提出，健康成年人常规睡眠应维持每晚 ≥7 小时，长期不足 7 小时与代谢异常、高血压、心血管疾病、免疫功能下降及认知失误增加显著相关，而长期超过 9 小时在非年轻成人、非补觉及非疾病状态下健康收益尚不明确；美国国家睡眠基金会（NSF）睡眠质量共识（Ohayon et al., 2017）进一步给出量化界标：睡眠效率 ≥85%（≤74% 为差）、入睡潜伏期 ≤30 分钟（≥46 分钟为差）、入睡后觉醒时间 WASO ≤20 分钟（≥41 分钟为差）、持续超过 5 分钟的觉醒次数 ≤1 次（≥4 次为差）、成人慢波深睡 N3 占比 16%–20%（≤5% 为差）及 REM 占比 21%–30%（≥41% 亦属异常偏高）。

### 六维特征工程与腕部传感器适配

受限于腕部加速度计与光学 PPG 的观测能力，六项特征需在临床 PSG 定义的基础上进行工程适配：

**1. 睡眠时长与动态目标基准 $T_{\text{need}}$**  
对多源去重后的 `asleepCore`、`asleepDeep` 与 `asleepREM`（兼容 `asleepUnspecified`）求和得到总睡眠时长（TST）。区别于静态固定目标，无惩罚上限随前一日累积睡眠债动态上浮，避免处于欠债偿还期的恢复性延长睡眠被误判为过度睡眠。

**2. 睡眠效率（SE）与入睡潜伏期（SOL）**  
标准定义为 $\text{SE} = \text{TST} / \text{TIB}$，其中卧床总时长 $\text{TIB} = \text{SOL} + \text{TST} + \text{WASO} + \text{醒后卧床时间}$。鉴于 Apple Watch 仅在相邻睡眠段之间记录 `awake`，无法自动测定闭眼尝试入睡的起始点，系统采取三级降级锚点策略：优先采用用户主动标记的关灯时刻；其次回退至 HealthKit `inBed` 起点或睡眠专注开启且手机静置熄屏时刻；若三者均缺失，则将 SOL 权重合并至睡眠内效率 $\text{SE}_{\text{intra}} = \text{TST}/(\text{TST} + \text{WASO})$，避免构造无依据的潜伏期估计值。此外，极短入睡潜伏期（SOL < 5 分钟）在临床上常提示严重睡眠剥夺或病理性嗜睡，因此对该区间施加温和扣分。

**3. 睡眠连续性与片段化觉醒**  
仅统计 WASO 累计分钟数难以区分单次短醒与反复中断。结合 Ohayon 等（2017）对持续 >5 分钟觉醒次数的独立界标以及 Apple Watch 当前 79% 的清醒期识别率，模型按 65% WASO 时长与 35% 长觉醒次数（$N_{\text{awk}>5\text{m}}$）合成连续性子分。

**4. 年龄自适应睡眠结构**  
Ohayon 等（2004）覆盖全生命周期的 Meta 分析证实，健康成人的慢波深睡（SWS/N3）与 REM 占比均随年龄增长呈下降趋势，至 60–70 岁后趋于平稳。若对中老年个体沿用青年群体 20% 的深睡基准，将产生系统性低估。因此最优目标按年龄平滑修正：$\text{Deep}_{\text{opt}}(\text{age}) = \max(0.11,\ 0.21 - 0.002 \cdot \max(0, \text{age} - 20))$，$\text{REM}_{\text{opt}}(\text{age}) = \max(0.18,\ 0.23 - 0.0008 \cdot \max(0, \text{age} - 20))$，并对超过 30% 的过高 REM 占比实施右尾惩罚。鉴于 Apple 校验白皮书指出最常见的阶段混淆是将深睡归入核心睡眠，结构维度总权重约束在 12%–20%，以控制分期噪声对总分的传导。

**5. 夜间心血管下探（HR Dip）与最低心率时机（HR Nadir Timing）**  
动态血压与心率监测队列研究表明，夜间心率较日间降幅不足 10%（非杓型，Non-dipping）与心血管事件风险增加 2.4 倍独立相关，Verdecchia 等亦报道夜间心率降幅每减少 10%，全因死亡风险约上升 30%。工程上以过去 7 天日间清醒静坐（低体动且排除运动后 2 小时）的心率中位数 $\text{HR}_{\text{day,sed}}$ 为参照，定义夜间心率下探率：

$$
\text{HR}_{\text{dip}} = \frac{\text{HR}_{\text{day,sed}} - \text{HR}_{\text{sleep,mean}}}{\text{HR}_{\text{day,sed}}} \times 100\%
$$

降幅达到 12% 以上进入满分平台。为刻画夜间自主神经恢复的时相特征，模型同时引入最低心率出现进度 $f_{\text{nadir}}$（即 Oura 所称“吊床曲线” / Recovery Index 理念）：生理恢复充分的夜晚，心率通常在前半夜深睡阶段（$f_{\text{nadir}} \in [0.20, 0.55]$）降至谷值并维持稳定，后半夜伴随晨间皮质醇节律温和回升；若最低点延迟至睡眠后段（$f_{\text{nadir}} > 0.55$，尤其 >0.75），多反映睡前饮酒、晚间进食或剧烈运动引起的交感活性滞后。计算谷值时刻前须对夜间心率执行 30 分钟滑动中位数平滑，以滤除孤立 PPG 伪影。

**6. 圆周入睡规律性**  
由于入睡时刻常跨越午夜（例如 23:40 与 00:15），直接求算术均值会导致跨日截断错误。模型将过去 14 晚入睡时刻映射至单位圆相位角，计算圆周均值（Circular Mean）并求取当夜角偏离 $\Delta t_{\text{bed}}$（分钟），±20 分钟以内为无惩罚区，超出后呈指数衰减。

### 非线性评分函数、权重区间与 14 天不对称睡眠债

纯线性加权模型存在明显的“短睡高分偏差”：当实际睡眠仅 5.5 小时但入睡迅速且觉醒较少时，线性加权仍可能给出 80 分以上结果，与短睡导致认知与代谢受损的临床证据相悖。因此，模型在六维子分加权之后引入**睡眠时长软门控系数 $G(\text{TST}/T_{\text{need}})$**，当实际睡眠不足需求 82% 时平滑收紧总分上限。

记前一日睡眠债 $D_{\text{prev}} = \max(0, -B_{t-1})$，补觉宽容上限 $T_{\text{hi}} = T_{\text{need}} + 0.75 + \min(1.5,\ 0.4\, D_{\text{prev}})$，各归一化子分（取值范围 $[0, 100]$）与综合睡眠分定义如下：

$$
S_{\text{dur}}(\text{TST}) = \begin{cases} 100 \cdot \exp\big(-0.22 \cdot (T_{\text{need}} - 0.25 - \text{TST})^{1.55}\big), & \text{TST} < T_{\text{need}} - 0.25 \\ 100, & T_{\text{need}} - 0.25 \le \text{TST} \le T_{\text{hi}} \\ \max\Big(45,\ 100 \cdot \exp\big(-0.09 \cdot (\text{TST} - T_{\text{hi}})^{1.45}\big)\Big), & \text{TST} > T_{\text{hi}} \end{cases}
$$

$$
S_{\text{eff\_sol}} = 0.70 \cdot \frac{100}{1 + \exp\big(-24\,(\text{SE} - 0.79)\big)} + 0.30 \cdot \begin{cases} 80 + 4\,\text{SOL}, & \text{SOL} < 5 \\ 100, & 5 \le \text{SOL} \le 20 \\ 100 \cdot \exp\big(-0.025\,(\text{SOL} - 20)^{1.15}\big), & \text{SOL} > 20 \end{cases}
$$

$$
S_{\text{cont}} = 65\,\exp\big(-0.024\,\max(0, \text{WASO} - 10)\big) + 35\,\exp\big(-0.30\,\max(0, N_{\text{awk}>5\text{m}} - 1)\big)
$$

$$
S_{\text{arch}} = 0.50 \cdot S_{\text{deep}} + 0.50 \cdot S_{\text{rem}}, \quad S_{\text{deep}} = \begin{cases} 100\,\min\big(1, (p_{\text{deep}}/\text{Deep}_{\text{opt}})^{0.85}\big), & p_{\text{deep}} \le 0.35 \\ \max\big(70, 100 - 100(p_{\text{deep}} - 0.35)\big), & p_{\text{deep}} > 0.35 \end{cases}
$$

$$
S_{\text{rem}} = \begin{cases} 100\,(p_{\text{rem}}/\text{REM}_{\text{opt}})^{0.90}, & p_{\text{rem}} < \text{REM}_{\text{opt}} \\ 100, & \text{REM}_{\text{opt}} \le p_{\text{rem}} \le 0.30 \\ \max\big(50, 100 - 250(p_{\text{rem}} - 0.30)\big), & p_{\text{rem}} > 0.30 \end{cases}
$$

$$
S_{\text{cv}} = 0.60 \cdot \begin{cases} 100, & \text{HR}_{\text{dip}} \ge 12 \\ 25 + 75\,(\text{HR}_{\text{dip}}/12)^{1.15}, & 0 \le \text{HR}_{\text{dip}} < 12 \\ \max(0, 25 + 3\,\text{HR}_{\text{dip}}), & \text{HR}_{\text{dip}} < 0 \end{cases} + 0.40 \cdot \begin{cases} 85 + 75\,f_{\text{nadir}}, & f_{\text{nadir}} < 0.20 \\ 100, & 0.20 \le f_{\text{nadir}} \le 0.55 \\ \max\big(20, 100 - 160(f_{\text{nadir}} - 0.55)\big), & f_{\text{nadir}} > 0.55 \end{cases}
$$

$$
S_{\text{reg}} = 100 \cdot \exp\big(-0.008\,\max(0, |\Delta t_{\text{bed}}| - 20)^{1.15}\big)
$$

$$
\text{SleepScore} = \text{clip}\!\left(\Big(\sum_{k} w_k S_k\Big) \cdot G\!\left(\frac{\text{TST}}{T_{\text{need}}}\right),\ 0,\ 100\right), \quad G(r) = \begin{cases} 1.0, & r \ge 0.82 \\ 0.55 + 0.45\,(r / 0.82)^{1.5}, & r < 0.82 \end{cases}
$$

初始权重与约束调优区间设定为：时长 $w_{\text{dur}} = 0.32$（0.30–0.38）、效率与潜伏期 $w_{\text{eff\_sol}} = 0.14$（0.12–0.18）、连续性与觉醒 $w_{\text{cont}} = 0.14$（0.12–0.16）、睡眠结构 $w_{\text{arch}} = 0.16$（0.12–0.20）、夜间心血管 $w_{\text{cv}} = 0.14$（0.10–0.18）、入睡规律 $w_{\text{reg}} = 0.10$（0.08–0.15）。

在**睡眠债（Sleep Bank）建模**上，基于 Borbély（1982）两过程睡眠调节模型扩展的警觉度动力学研究表明，既往睡眠不足对认知功能的影响遵循指数衰减规律，时间常数 $\tau_{LA} = 7.0 \pm 2.6$ 天；Kitamura 等（2016）的 PSG 延长睡眠实验进一步发现，偿还 1 小时潜在睡眠债（PSD）平均需要约 4 个恢复夜，且个体最优睡眠时长（OSD）对应多日自由延长睡眠后的渐近稳态。据此构建 **14 天效应不对称指数衰减状态机**（$B_t < 0$ 表示欠债，$B_t > 0$ 表示短期信用缓冲）：取日衰减因子 $\gamma = \exp(-1/7.0) \approx 0.8669$，有效睡眠计入日间午睡折算 $\text{TST}_{\text{eff},t} = \text{TST}_t + 0.85\,\min(\text{Nap}_t, 2.0)$，令 $\Delta_t = \text{TST}_{\text{eff},t} - T_{\text{need},t}$：

$$
B_t = \text{clip}\!\left(\begin{cases} \gamma\, B_{t-1} + \Delta_t, & \Delta_t < 0 \quad \text{（欠债 1:1 累积）} \\ \gamma\, B_{t-1} + 0.65\, \Delta_t, & \Delta_t \ge 0 \text{ 且 } B_{t-1} < 0 \quad \text{（不对称还债效率 0.65）} \\ \gamma^{1.5}\, B_{t-1} + 0.50\, \Delta_t, & \Delta_t \ge 0 \text{ 且 } B_{t-1} \ge 0 \quad \text{（睡眠信用快衰减、打折蓄存）} \end{cases},\ -12.0,\ +2.0\right)
$$

−12.0 小时下限用于约束长期失眠场景下的累积发散，+2.0 小时上限则反映“预存睡眠（Banking Sleep）”仅具备有限短期缓冲作用的生理特征。

**动态睡眠需求 $T_{\text{need},t}$** 采用基线叠加运动负荷补偿的表达：$T_{\text{need},t} = \text{clip}(\hat{T}_{\text{base}} + \beta_{\text{strain}}\cdot \max(0, \text{Load}_{t-1} - \text{Load}_{\text{chronic}}),\ 6.5,\ 9.5)$。冷启动初期 $\hat{T}_{\text{base}}$ 参照 CDC / AASM 年龄推荐取成人 7.75 小时（65 岁以上 7.5 小时，青少年 8.5 小时）。运行满 28 天后每月最多微调 ±0.25 小时；为防止模型向慢性睡眠不足习惯漂移（大量受试者会对慢性缺觉产生主观适应），校准仅依据两项锚点信号：一是休息日无闹钟自然醒时长是否连续两周超过工作日 45 分钟以上（若是，则提示存在潜在睡眠债，应缓慢上调 $\hat{T}_{\text{base}}$）；二是晨起主观嗜睡量表表现良好夜晚所对应的 TST 中位数。

<!-- FIGURE:sleep_duration_gate -->

<!-- FIGURE:sleep_bank_14d -->

仿真检验验证了模型在典型混淆场景中的区分能力：在“总时长 7.2 小时但睡前饮酒”的模拟夜晚中，尽管时长子分达 96.7，但夜间心率下探不足 3.5% 且最低点延后至 85% 进度（心血管子分 46.7）、后半夜易醒（连续性 52.4）与 REM 抑制（结构 62.4）共同将综合分收紧至 70.7，避免了纯时长评分的虚高偏差；在连续两周“工作日 6 小时、周末 9.5 小时补觉”的作息模拟中，第 14 天末仍留存 −3.99 小时隐性睡眠债，与“周末集中补觉难以一次性消除慢性警觉度赤字”的实证研究一致。

### 睡眠质量与睡眠债参考实现（Python）

```python
import math
from dataclasses import dataclass
from typing import Optional, Dict, Tuple, List

@dataclass
class NightSleepMetrics:
    tst_h: float                  # 主睡眠总时长 (小时)
    tib_h: float                  # 卧床总时长 (小时)
    sol_min: Optional[float]      # 入睡潜伏期 (分钟，无可靠锚点时为 None)
    waso_min: float               # 入睡后累计清醒时间 (分钟)
    awakenings_gt5m: int          # 持续 >5 分钟的觉醒次数
    deep_pct: float               # 深睡占比 [0, 1]
    rem_pct: float                # REM 占比 [0, 1]
    sleep_mean_hr: float          # 夜间平均心率 (bpm)
    day_sedentary_hr: float       # 近 7 日白天静坐心率中位数 (bpm)
    hr_nadir_frac: float          # 30min平滑后最低心率出现时刻占睡眠进度比例 [0, 1]
    bedtime_dev_min: float        # 相对近 14 晚圆周均值入睡时间的偏离 (分钟)
    nap_h: float = 0.0            # 当日午睡总时长 (小时)

def circular_bedtime_deviation_min(bedtime_minutes: List[float], current_min: float) -> float:
    """使用圆周统计均值解决跨午夜入睡时间平均问题（输入为距当日 00:00 分钟数，范围 [0, 1440)）。"""
    angles = [2.0 * math.pi * (m % 1440.0) / 1440.0 for m in bedtime_minutes]
    mean_angle = math.atan2(sum(math.sin(a) for a in angles), sum(math.cos(a) for a in angles))
    cur_angle = 2.0 * math.pi * (current_min % 1440.0) / 1440.0
    diff = (cur_angle - mean_angle + math.pi) % (2.0 * math.pi) - math.pi
    return abs(diff) * 1440.0 / (2.0 * math.pi)

def compute_sleep_quality_score(
    m: NightSleepMetrics,
    age: int = 35,
    target_need_h: float = 7.75,
    prev_sleep_bank_h: float = 0.0,
) -> Tuple[float, Dict[str, float]]:
    # 1. 时长子分（含欠债补觉上限放宽）
    prev_debt = max(0.0, -prev_sleep_bank_h)
    upper_opt = target_need_h + 0.75 + min(1.5, 0.4 * prev_debt)
    if m.tst_h < target_need_h - 0.25:
        deficit = (target_need_h - 0.25) - m.tst_h
        s_dur = 100.0 * math.exp(-0.22 * (deficit ** 1.55))
    elif m.tst_h <= upper_opt:
        s_dur = 100.0
    else:
        excess = m.tst_h - upper_opt
        s_dur = max(45.0, 100.0 * math.exp(-0.09 * (excess ** 1.45)))

    # 2. 睡眠效率与入睡潜伏期（无 SOL 锚点时自动降级权重）
    se = m.tst_h / max(m.tib_h, m.tst_h + 1e-6)
    s_eff = 100.0 / (1.0 + math.exp(-24.0 * (se - 0.79)))
    if m.sol_min is not None:
        if m.sol_min < 5.0:
            s_sol = 80.0 + 4.0 * m.sol_min
        elif m.sol_min <= 20.0:
            s_sol = 100.0
        else:
            s_sol = 100.0 * math.exp(-0.025 * ((m.sol_min - 20.0) ** 1.15))
        s_eff_sol = 0.70 * s_eff + 0.30 * s_sol
    else:
        s_eff_sol = s_eff

    # 3. 连续性与碎片化觉醒
    s_waso = 100.0 * math.exp(-0.024 * max(0.0, m.waso_min - 10.0))
    s_awk = 100.0 * math.exp(-0.30 * max(0.0, m.awakenings_gt5m - 1.0))
    s_cont = 0.65 * s_waso + 0.35 * s_awk

    # 4. 年龄自适应睡眠结构
    deep_opt = max(0.11, 0.21 - 0.002 * max(0, age - 20))
    rem_opt = max(0.18, 0.23 - 0.0008 * max(0, age - 20))
    if m.deep_pct <= 0.35:
        s_deep = 100.0 * min(1.0, (m.deep_pct / deep_opt) ** 0.85)
    else:
        s_deep = max(70.0, 100.0 - 100.0 * (m.deep_pct - 0.35))
    if m.rem_pct < rem_opt:
        s_rem = 100.0 * (m.rem_pct / rem_opt) ** 0.90
    elif m.rem_pct <= 0.30:
        s_rem = 100.0
    else:
        s_rem = max(50.0, 100.0 - 250.0 * (m.rem_pct - 0.30))
    s_arch = 0.50 * s_deep + 0.50 * s_rem

    # 5. 夜间心血管下探与最低点时机
    hr_dip_pct = (m.day_sedentary_hr - m.sleep_mean_hr) / max(m.day_sedentary_hr, 40.0) * 100.0
    if hr_dip_pct >= 12.0:
        s_dip = 100.0
    elif hr_dip_pct >= 0.0:
        s_dip = 25.0 + 75.0 * ((hr_dip_pct / 12.0) ** 1.15)
    else:
        s_dip = max(0.0, 25.0 + 3.0 * hr_dip_pct)

    if 0.20 <= m.hr_nadir_frac <= 0.55:
        s_nadir = 100.0
    elif m.hr_nadir_frac < 0.20:
        s_nadir = 85.0 + 75.0 * m.hr_nadir_frac
    else:
        s_nadir = max(20.0, 100.0 - 160.0 * (m.hr_nadir_frac - 0.55))
    s_cv = 0.60 * s_dip + 0.40 * s_nadir

    # 6. 入睡规律性
    s_reg = 100.0 * math.exp(-0.008 * (max(0.0, abs(m.bedtime_dev_min) - 20.0) ** 1.15))

    # 权重汇总与时长软门控
    weights = {"dur": 0.32, "eff_sol": 0.14, "cont": 0.14, "arch": 0.16, "cv": 0.14, "reg": 0.10}
    subs = {"dur": s_dur, "eff_sol": s_eff_sol, "cont": s_cont, "arch": s_arch, "cv": s_cv, "reg": s_reg}
    raw_score = sum(weights[k] * subs[k] for k in weights)

    ratio = m.tst_h / max(target_need_h, 4.0)
    gate = 1.0 if ratio >= 0.82 else (0.55 + 0.45 * ((ratio / 0.82) ** 1.5))
    final_score = max(0.0, min(100.0, raw_score * gate))
    return round(final_score, 1), {k: round(v, 1) for k, v in subs.items()}

def update_sleep_bank(
    prev_bank_h: float,
    tst_h: float,
    nap_h: float,
    target_need_h: float = 7.75,
    tau_days: float = 7.0,
    repay_eff: float = 0.65,
) -> float:
    """更新 14 天效应不对称指数衰减睡眠债/盈余（负值=欠债，正值=信用盈余）。"""
    decay = math.exp(-1.0 / tau_days)
    eff_sleep = tst_h + 0.85 * min(nap_h, 2.0)
    delta = eff_sleep - target_need_h
    if delta < 0.0:
        bank = prev_bank_h * decay + delta
    elif prev_bank_h < 0.0:
        bank = prev_bank_h * decay + repay_eff * delta
    else:
        bank = prev_bank_h * (decay ** 1.5) + 0.50 * delta
    return round(max(-12.0, min(2.0, bank)), 2)
```

## 三、今日状态与准备度（Daily Readiness）模型

### 分层隔离 HRV 提取与夜间窗口聚合

准备度评估旨在量化自主神经系统（ANS）与心肺储备对当日负荷的承受能力，其生理指向独立于单夜睡眠评分。运动生理学文献（Plews et al., 2012–2014; Buchheit, 2014; Altini）一致推荐采用 **RMSSD** 监测副交感迷走神经恢复，因其主要反映高频呼吸性窦性心律不齐、对呼吸频率变化不敏感；而 Apple Watch 长期默认记录的 **SDNN** 同时受交感与副交感低频成分影响，二者在统计定义上不可互换，不存在线性换算系数。穿戴设备效度研究亦提示，Apple Watch 1 分钟 PPG 采样窗口平均存在约 5 处漏拍间隙（2018 年 *Sensors* 对照 Polar H7 时域相关性 >0.9），2024 年针对 Series 9 / Ultra 2 的校验显示其读数较 Polar H10 存在约 8.31 ms 的系统性低估偏置。

为兼容不同硬件代际并避免跨指标基线污染，系统建立**三级隔离 HRV 提取管线**，在持久化层强制标注 `hrv_metric_type`，禁止不同口径共用个人基线：

- **第一优先层（iOS 27 与 Series 12 / Ultra 4）**：检测到当前设备实际写入 `HKQuantityTypeIdentifier.heartRateVariabilityRMSSD`（最高 5 分钟密度）时，直接读取并独立聚合该原生 RMSSD 序列。
- **第二优先层（全系 Apple Watch 逐拍重构 RMSSD）**：每当系统后台计算 HRV 或用户完成正念“呼吸”会话时，HealthKit 同步写入原始逐拍样本 `HKHeartbeatSeriesSample`。通过 `HKHeartbeatSeriesQuery` 迭代每个心搏的 `timeSinceSeriesStart` 与 `precededByGap` 标志，遇 `precededByGap == True` 立即断开相邻差值，并滤除超出 300–2000 ms（30–200 bpm）的非生理间期及相邻变异 >20% 的异位搏动；当有效连续 RR 差值对 $M \ge 15$ 时，按 $\text{RMSSD}_j = \sqrt{\frac{1}{M}\sum_{i=1}^{M}(\text{RR}_{i+1} - \text{RR}_i)^2}$ 现场计算 RMSSD。
- **第三兜底层（纯 SDNN 独立序列）**：无关联逐拍序列的历史或第三方 `SDNN` 样本，路由至完全独立的 SDNN 基线库。

需要明确的是，尽管开启“房颤历史（AFib History）”可将旧款手表的后台 HRV 采样加密至每 15 分钟一次，但 Apple 合规文档限定该功能仅面向 22 岁以上经临床确诊房颤者，且开启后将关闭不规则心律通知，因此客户端不得以提升采样密度为由诱导健康用户启用该选项。

**夜间采样窗口筛选与自然对数变换**：睡眠自主神经研究（Tobaldini et al., 2013; Cellini et al.）表明，慢波深睡（N3）期间副交感张力占主导且节律平稳，REM 期交感活性突增且波动剧烈，而日间样本受直立体位、咖啡因及昼夜节律调制显著（大规模人群数据显示傍晚 RMSSD 较清晨低 15%–35%），故**严禁采用全天均值**。未启用晨起主动测量时（若用户习惯醒后卧位执行 1 分钟“呼吸”测量，则归入独立晨测通道），夜间自动样本按密度分流：高密度夜晚（$N \ge 8$ 条）剔除入睡前 10% 交感回落过渡段与全部 `awake` 样本，在自然对数域执行分期与时间双加权（`asleepDeep` 1.5、`asleepCore` 1.0、`asleepREM` 0.4，并向后半夜稳定期温和倾斜）；旧款手表常见的稀疏夜晚（2–7 条）若仅限定 Deep 易出现缺失，应在剔除 `awake` 后优先选用 Deep / Core 样本，不足 2 条时保留全部睡眠期样本，取 $x_t = \ln(\text{HRV}_t)$ 中位数。自然对数变换可有效校正 HRV 的强右偏分布与异方差性，是后续 Z 分数建模的前提条件。

### 个人滚动基线与自主神经非单调响应

人群横截面研究表明，个体间基线变异远超个体内逐日波动：在 92,457 名穿戴用户的队列中，性别、年龄、BMI 与睡眠时长合计仅解释不足 10% 的静息心率方差；在 820 万人的 HRV 队列中，同龄同性健康人群的四分位带宽高达中位数的 0.7–1.5 倍。因此准备度评分必须锚定于个体内滚动基线的标准化偏离。

参考 Oura（近期窗口对照约 60 天长期基线）及 Plews / Buchheit 运动监控框架（7 天滚动均值可有效滤除 15%–30% 的单日随机噪声，每周具备 3–4 个有效夜即具统计稳健性），系统维护过去 60 个有效夜晚的慢性均值 $\mu_{60}$、稳健标准差 $\sigma_{60} = 1.4826 \cdot \text{MAD}$ 与 7 天急性指数加权均值 $\text{EWMA}_{7,t} = 0.25\,x_t + 0.75\,\text{EWMA}_{7,t-1}$，并以 ±0.5 SD 界定最小有效变化带（SWC）：

$$
Z_{\text{hrv,eff}} = 0.60 \cdot \frac{\text{EWMA}_{7,t} - \mu_{60}}{\max(\sigma_{60},\ 0.08)} + 0.40 \cdot \frac{x_t - \mu_{60}}{\max(\sigma_{60},\ 0.08)}
$$

模型针对自主神经的两项非单调特征设置边界约束：其一，极端高值（$Z_{\text{hrv,eff}} > +2.2$）有时对应副交感过度饱和代偿而非超常恢复，对超额部分实施 0.3 倍折返衰减；其二，7 天变异系数 $\text{CV}_7 = (\text{SD}_7 / \text{Mean}_7) \times 100\%$ 与训练适应度高度相关（耐力加量首周较低的 $\text{lnRMSSD}_{\text{CV}}$ 与更优成绩提升显著负相关，$r = -0.74$），但临床实践中既存在急性应激下的 $\text{CV}_7$ 剧烈扩张，也存在功能性过度伸展期的 $\text{CV}_7$ 反常萎缩。算法默认对 $\text{CV}_7$ 超出个人基线 +1.5 SD 施加扣分，并在归因层独立标记“均值异常偏高伴波动骤缩”的潜在过度负荷状态。

其余三项夜间生理指标同样建立在个人基线之上：夜间静息心率取 Hampel 滤波后当夜睡眠期 `heartRate` 的**第 10 百分位数**（规避 HealthKit 日间 `restingHeartRate` 延迟，并较单一极小值更抗噪），对比 60 天基线计算 $Z_{\text{rhr}}$（持续升高 3–5 bpm 常关联饮酒、脱水或早期炎症反应）；腕温偏差 $\Delta T_t$ 以 −0.40 至 +0.30 °C 为中性带，超过 +0.30 °C 呈指数衰减（抬升 ≥0.5 °C 常见于疾病前驱或黄体期），负向偏移多受环境低温或佩戴偏松影响，仅施加温和惩罚；呼吸率对照 28 天基线取单侧正向 $Z_{\text{rr}}$，偏低不扣分，超出 +0.75 SD 启动扣分。

### ACWR 负荷争议权衡与多体征场景归因

纳入训练负荷时须审慎对待急慢性负荷比（ACWR）的方法学争议。Gabbett（2016）基于团队项目提出 0.8–1.3 低风险区间与 >1.5 高风险阈值，Williams 等（2017）进而提出以 EWMA（7 天急性 $\lambda_a = 0.25$，28 天慢性 $\lambda_c = 2/29 \approx 0.069$）取代等权滑动平均。然而 Impellizzeri 等（2020, 2021）的系统评述指出，ACWR 存在分子分母数学耦合缺陷，对个体损伤的预测区分度极弱（c-statistic 仅 0.57，与单一急性负荷 0.54 接近），不应作为独立停训判据。因此本模型以每日心率储备加权冲量（TRIMP，无训练日采用归一化主动活动能量替代）计算 **EWMA-ACWR**，但将其权重限制在 **10%–12%**，仅用于提示负荷陡增上下文（>1.35 平滑扣分，<0.80 仅轻度扣分以避免误伤赛前减量期）。

六项归一化子分按初始权重合成：HRV **0.30**（0.25–0.35）、当夜睡眠质量 **0.22**（0.18–0.25）、夜间 RHR **0.20**（0.18–0.25）、EWMA-ACWR **0.12**（0.08–0.15）、腕温偏差 **0.10**（0.08–0.12）、呼吸率 **0.06**（0.05–0.08）；当硬件不支持某通道时对剩余权重执行等比归一化。综合分映射为五级状态：85–100 极佳、70–84 良好、55–69 适中、40–54 偏低、0–39 警示恢复。

为降低生理周期、急性饮酒与感染前驱三类常见混淆场景的误判率，融合层内嵌了基于多体征协同模式的差异化归因规则：

| 混淆场景 | 多体征协同特征（相对个人基线） | 算法校正与约束机制 | 用户端归因表述 |
| --- | --- | --- | --- |
| **女性黄体期（排卵后至经前）** | 经期记录或排卵推定处于黄体期，孕酮水平引发持续约 12–14 天的双相生理偏移：腕温升高约 0.2–0.5 °C、RHR 升高约 2–5 bpm（个别队列上限近 8 bpm）、HRV 下降约 7%–12%、呼吸率轻度抬升，于经期首日回落。 | 执行**周期相位基线再中心化**（Phase-Aware Recentering）：扣除个体历史黄体期偏移均值（冷启动默认腕温 +0.35 °C、RHR +0.6 SD、HRV −0.45 SD），消除常规黄体期假阳性告警；若叠加真实高热（如 +0.9 °C）仍可穿透触发警示。若用户标记使用激素避孕，则停用自动校正（外源激素会平抑周期振幅）。 | 处于黄体期，各项指标已按个人周期基线校正；轻度体温与心率抬升属正常生理波动。 |
| **急性饮酒或深夜代谢负荷** | Pietilä 等（2018，n = 4,098）证实酒精呈剂量依赖抑制夜间 HRV 恢复度 9.3–39.2 个百分点，常伴夜间 RHR 骤升 ≥1.5 SD、最低心率延迟至后半夜（$f_{\text{nadir}} > 0.70$）、REM 受抑、腕温轻升 +0.2–0.5 °C，但呼吸率多维持正常且 24–48 小时内迅速回弹。 | 保留常规扣分以如实反映夜间心血管与代谢负荷；若仅持续单夜、校正腕温未超 +0.6 °C 且呼吸率平稳，不触发疑似感染级强制封顶。 | 夜间交感活性回落偏晚，常见于饮酒、深夜进食或晚间高强度训练，建议当日适当减量并补充水分。 |
| **发热 / 感染前驱期** | 参照 Apple Vitals “至少两项越界”准则与 TemPredict（Smarr et al., 2020）研究：周期校正后**有效腕温 ≥ +0.5 °C**，且同步伴随 RHR ≥ +1.5 SD、HRV ≤ −1.5 SD 或呼吸率 ≥ +1.5 SD 中的至少 1–2 项（常早于自觉症状 1–3 天显现）。 | 触发**系统性生理异常护栏**：有效腕温 ≥ +0.6 °C 且总越界项 ≥ 2 时，总分乘以 0.65 压入恢复区间；任意 ≥ 3 项越界乘以 0.72，防止充足睡眠时长或低运动负荷掩盖早期感染风险。 | 多项夜间体征同步偏离个人基线（腕温非医疗体温计），如感不适建议实测体温并优先休息；连续 2–3 晚越界时提升警示等级。 |

<!-- FIGURE:readiness_attribution -->

### 今日准备度与 HRV 提取参考实现（Python）

```python
import math
import statistics
from typing import List, Tuple, Optional, Dict

def extract_rmssd_from_heartbeat_series(
    beats: List[Tuple[float, bool]]
) -> Optional[float]:
    """
    从 HKHeartbeatSeriesQuery 产出的 (time_since_start_sec, preceded_by_gap) 列表重构 RMSSD (ms)。
    严格断开漏拍间隙与非生理/异位搏动间期。
    """
    rr_pairs_sq_diff: List[float] = []
    prev_rr: Optional[float] = None
    prev_t: Optional[float] = None

    for t_sec, preceded_by_gap in beats:
        if prev_t is None or preceded_by_gap:
            prev_t = t_sec
            prev_rr = None
            continue
        rr_ms = (t_sec - prev_t) * 1000.0
        prev_t = t_sec
        if not (300.0 <= rr_ms <= 2000.0):
            prev_rr = None
            continue
        if prev_rr is not None:
            if abs(rr_ms - prev_rr) / prev_rr <= 0.20:
                rr_pairs_sq_diff.append((rr_ms - prev_rr) ** 2)
            else:
                prev_rr = None
                continue
        prev_rr = rr_ms

    if len(rr_pairs_sq_diff) < 15:
        return None
    return math.sqrt(sum(rr_pairs_sq_diff) / len(rr_pairs_sq_diff))

def aggregate_overnight_ln_hrv(
    samples: List[Tuple[float, str, float]]
) -> Optional[float]:
    """
    聚合单夜 HRV 样本，输入为 (hrv_ms, sleep_stage, sleep_progress_0_to_1)。
    返回当夜代表性的 ln(HRV)。
    """
    valid = [(math.log(max(v, 1.0)), st, prog) for v, st, prog in samples if st != "awake" and v > 2.0]
    if not valid:
        return None

    # 稀疏样本模式 (旧款 Watch 2-7 个点)：优先取 NREM 后算中位数
    if len(valid) < 8:
        nrem = [x for x, st, _ in valid if st in ("deep", "core")]
        pool = nrem if len(nrem) >= 2 else [x for x, _, _ in valid]
        return statistics.median(pool)

    # 高密度模式 (S12/U4 或高频采样)：剔除入睡前 10% 过渡期，按分期与后半夜加权
    stage_w = {"deep": 1.5, "core": 1.0, "rem": 0.4}
    num, den = 0.0, 0.0
    for ln_v, st, prog in valid:
        if prog < 0.10:
            continue
        w = stage_w.get(st, 0.8) * (0.85 + 0.30 * prog)
        num += w * ln_v
        den += w
    return (num / den) if den > 0 else statistics.median([x for x, _, _ in valid])

def compute_ewma_acwr(daily_loads: List[float]) -> float:
    """Williams et al. (2017) EWMA-ACWR: 急性 7 天 (lambda=0.25), 慢性 28 天 (lambda=2/29)。"""
    if not daily_loads:
        return 1.0
    la, lc = 2.0 / (7.0 + 1.0), 2.0 / (28.0 + 1.0)
    acute = chronic = max(daily_loads[0], 1e-3)
    for load in daily_loads[1:]:
        acute = load * la + (1.0 - la) * acute
        chronic = load * lc + (1.0 - lc) * chronic
    return acute / max(chronic, 1.0)

def compute_daily_readiness(
    z_hrv_7d: float,
    z_hrv_1d: float,
    z_hrv_cv: float,
    z_rhr: float,
    wrist_temp_dev_c: Optional[float],
    z_rr: Optional[float],
    sleep_score: float,
    acwr: float,
    is_luteal_natural: bool = False,
    personal_luteal_offsets: Tuple[float, float, float] = (0.35, 0.60, -0.45),
) -> Dict[str, object]:
    """
    计算 0-100 准备度得分、1-5 级状态与差异化归因标签。
    personal_luteal_offsets = (temp_c_offset, rhr_z_offset, hrv_z_offset)
    """
    t_off, rhr_off, hrv_off = personal_luteal_offsets if is_luteal_natural else (0.0, 0.0, 0.0)
    adj_z_rhr = z_rhr - rhr_off
    adj_z_hrv_1d = z_hrv_1d - hrv_off
    adj_z_hrv_7d = z_hrv_7d - hrv_off

    # 1. HRV 子分（含上尾副交感饱和折返与 CV 波动惩罚）
    z_eff = 0.60 * adj_z_hrv_7d + 0.40 * adj_z_hrv_1d
    if z_eff > 2.2:
        z_eff = 2.2 - 0.30 * (z_eff - 2.2)
    s_hrv = 100.0 / (1.0 + math.exp(-0.95 * (z_eff + 1.30))) - max(0.0, (z_hrv_cv - 1.5) * 4.0)
    s_hrv = max(5.0, min(100.0, s_hrv))

    # 2. 夜间静息心率子分
    s_rhr = 100.0 / (1.0 + math.exp(-1.00 * (-adj_z_rhr + 1.35)))

    # 3. 腕温与呼吸率子分
    eff_temp = (wrist_temp_dev_c - t_off) if wrist_temp_dev_c is not None else 0.0
    if -0.40 <= eff_temp <= 0.30:
        s_temp = 100.0
    elif eff_temp > 0.30:
        s_temp = max(10.0, 100.0 * math.exp(-2.2 * ((eff_temp - 0.30) ** 1.4)))
    else:
        s_temp = max(60.0, 100.0 - 40.0 * abs(eff_temp + 0.40))

    eff_z_rr = z_rr if z_rr is not None else 0.0
    s_rr = 100.0 if eff_z_rr <= 0.75 else max(15.0, 100.0 * math.exp(-0.45 * ((eff_z_rr - 0.75) ** 1.3)))

    # 4. ACWR 训练负荷子分
    if 0.80 <= acwr <= 1.30:
        s_load = 95.0
    elif acwr < 0.80:
        s_load = max(65.0, 95.0 - 35.0 * (0.80 - acwr))
    else:
        s_load = max(25.0, 95.0 * math.exp(-1.35 * ((acwr - 1.30) ** 1.3)))

    # 5. 动态重加权汇总（兼容缺失腕温或呼吸率硬件）
    weights = {"hrv": 0.30, "rhr": 0.20, "sleep": 0.22, "temp": 0.10, "rr": 0.06, "load": 0.12}
    if wrist_temp_dev_c is None:
        weights["temp"] = 0.0
    if z_rr is None:
        weights["rr"] = 0.0
    w_sum = sum(weights.values())
    raw = (
        weights["hrv"] * s_hrv + weights["rhr"] * s_rhr + weights["sleep"] * sleep_score
        + weights["temp"] * s_temp + weights["rr"] * s_rr + weights["load"] * s_load
    ) / w_sum

    # 6. 多生命体征系统性警示护栏与差异化归因
    outliers = (
        int(wrist_temp_dev_c is not None and eff_temp >= 0.50)
        + int(adj_z_rhr >= 1.50)
        + int(adj_z_hrv_1d <= -1.50)
        + int(z_rr is not None and eff_z_rr >= 1.50)
    )
    cap_mult, attribution = 1.0, "baseline_normal"
    if wrist_temp_dev_c is not None and eff_temp >= 0.60 and outliers >= 2:
        cap_mult, attribution = 0.65, "systemic_illness_watch"
    elif outliers >= 3:
        cap_mult, attribution = 0.72, "severe_autonomic_stress"
    elif outliers == 2 and adj_z_rhr >= 1.50 and adj_z_hrv_1d <= -1.50:
        attribution = "acute_sympathetic_load_or_alcohol"
    elif z_eff > 2.2 and z_hrv_cv < -1.2:
        attribution = "possible_parasympathetic_saturation"
    elif is_luteal_natural:
        attribution = "luteal_phase_adjusted"

    final = round(max(5.0, min(100.0, raw * cap_mult)), 1)
    tier = 5 if final >= 85 else (4 if final >= 70 else (3 if final >= 55 else (2 if final >= 40 else 1)))
    return {
        "score": final, "tier_1_to_5": tier, "outliers": outliers, "attribution": attribution,
        "sub_scores": {"hrv": round(s_hrv, 1), "rhr": round(s_rhr, 1), "temp": round(s_temp, 1),
                       "rr": round(s_rr, 1), "sleep": round(sleep_score, 1), "load": round(s_load, 1)}
    }
```

## 四、端侧打鼾强度评估与跨模态融合（研究路线）

### 端侧声音事件检测（SED）方案对比与两阶段级联架构

由于 Apple Watch 麦克风功耗与后台调度限制无法支持整夜连续录音，其环境噪音采样亦缺乏频谱分辨能力，端侧打鼾评估须依托 iPhone 床头麦克风在本地完成推理（音频不上传云端）。卧室声学环境普遍存在空调稳态噪声、织物摩擦、梦话、咳嗽、喘息（Gasp）及伴侣鼾声等干扰，四类主流端侧方案的权衡如下表所示：

| 技术路线 | 代表模型与计算开销 | 卧室复杂噪声区分能力 | 适用定位与局限 |
| --- | --- | --- | --- |
| **传统声学特征 + 浅层分类器** | 20 阶 MFCC、过零率、频谱质心/滚降、调制粗糙度配合 RF / SVM / 1D-CNN；极低 CPU 开销 | 安静实验室语料上准确率可达 90%–99.7%，但在真实家庭空调稳态噪、织物摩擦与非平稳梦话场景下误报率较高。 | 计算轻量且具物理可解释性，适合作为前端能量门控与粗糙度代理特征，不宜单独承担主分类任务。 |
| **iOS 原生 `SoundAnalysis`** | `SNClassifierIdentifier.version1`（系统内置 303 类多标签 CoreML 模型，覆盖 `snoring`, `breathing`, `gasp`, `cough`, `speech` 等）；零包体增量，窗口 0.5–15 秒可配 | 多标签独立置信度设计可同步检出背景噪声与打鼾，区分人声、咳嗽与打鼾开箱可用；但对轻度鼻鼾或特殊喉音缺少定制微调空间。 | **MVP 阶段首选方案**；同时支持提取系统 Audio Feature Print 训练极轻量下游分类头。 |
| **YAMNet（MobileNetV1）** | 3.7M 参数，521 类 AudioSet，16 kHz 单声道，64 维 Mel 谱（125–7500 Hz），0.96 秒窗 / 0.48 秒步长 | 通用环境音覆盖全面，但 MobileNetV1 结构偏旧，在低信噪比远场条件下较易混淆重呼吸与轻度打鼾。 | 工程迁移成熟，但单位算力精度已被新一代知识蒸馏架构超越。 |
| **EfficientAT（蒸馏 MobileNetV3）/ BC-ResNet** | `mn04_as`（0.983M 参数，0.11G MACs，AudioSet mAP 43.2）、`dymn04_as`（1.97M，0.12G MACs，mAP 45.0）、`mn10_as_mels_64`（4.88M，0.27G MACs，mAP 46.1）；极轻量 `BC-ResNet-8`（321k，89M MACs） | 经 Transformer 教师模型蒸馏后具备强时频判别力，量化微调后可在 Apple Neural Engine（ANE）实现毫秒级低功耗推理。 | **进阶版本最优路线**：兼顾识别精度、可调灵敏度以及针对喘息与伴侣干扰的定制微调能力。 |

训练语料方面，临床声学基准以 **Munich-Passau Snore Sound Corpus（MPSSC）**（Janott et al., 2018）为代表，收录 843 条经药物诱导睡眠内镜标注上气道振动部位（VOTE：软腭、口咽、舌根、会厌）的孤立打鼾样本（基线 SVM 平均召回率 55.8%）。鉴于 MPSSC 样本规模有限且背景信噪比较高，工程微调须将其与 AudioSet（`Snoring` / `Breathing` / `Gasp` / `Speech` 子集）、ESC-50（2,000 条 5 秒环境音）以及家庭卧室难负样本（空调、风扇、被褥摩擦、户外交通与房间脉冲响应混响增强）混合训练，输出四路多标签概率 `(p_snore, p_breath, p_gasp, p_noise)`。

为保证整夜 8 小时持续运行不触发机身温控降频，推理管线采用**两阶段低功耗级联设计**。**第一阶段（Accelerate / `vDSP` 能量门控）** 对 16 kHz 单声道 PCM 按 25 ms 帧长、10 ms 帧移计算短时 RMS 声压与 80–2000 Hz 带通能量比，并维护过去 10 分钟滑动窗口的第 10 百分位作为动态底噪 $L_{\text{floor}}(t)$；仅当声压连续 ≥150 ms 高出 $L_{\text{floor}}(t)$ 至少 6 dB 时，才截取前后各附 0.5 秒上下文的音频段送入下游，其余静默时段 Neural Engine 保持休眠。**第二阶段（CoreML 精细分类与节律校验）** 对唤醒切片运行 `SoundAnalysis` 或量化后的 `dymn04_as` / `mn04_as`（窗口 1.0 秒、步长 0.5 秒），叠加准周期生理约束（单次持续 0.3–3.0 秒、呼吸周期 2.5–6.0 秒）以及 Strict（置信度 0.68）与 Wide（0.45）两档灵敏度阈值。隐私策略仅保留高置信打鼾或喘息的低码率本地回听片段并标记排除 iCloud 备份，其余内存缓冲即时覆写释放。

### 距离无关声学校准与综合强度指数（SnoreIndex）

床头单机监测最主要的跨夜系统误差来源于**摆放距离波动**。由声学反平方定律 $\text{SPL}(r) = \text{SPL}(r_0) - 20\log_{10}(r / r_0)$ 可知，手机距枕边由 30 cm 移至 1.2 m 时，直达鼾声声压衰减 12 dB；而房间空调与风扇形成的扩散场底噪几乎不随距离衰减，致使单纯减底噪计算的 SNR 同步下降 12 dB。Janott 与 Vielsmeier 等（2020）关于心理声学打鼾评分（PSS）的研究指出，家庭环境中直接依赖绝对声压级（SPL）的打鼾分数极易受距离与底噪扭曲。另一项将 SnoreLab 与临床 PSG 对照的研究（n = 19）表明，消费级应用普遍高估总打鼾时间占比（中位数 26.3% 对比临床 2.4%），但仅汇总“大声 + 剧烈”两档的占比（5.4%）与临床结果呈显著正相关（$r = 0.754$）。此外，心理声学研究（Zwicker & Fastl; Rohrmeier et al., 2012）揭示，打鼾的主观烦扰度高度依赖软腭扑动引发的 30–150 Hz（约 70 Hz 峰值）幅度调制**粗糙度**，而 2–4 kHz 高频能量增强与气道狭窄及 OSA 风险相关。

据此提出**三层防距离漂移校准机制与单一综合强度指数 `SnoreIndex`**（跨度对标 AutoSnore：0–10 几乎无鼾、10–40 轻中度、40–80 较重、80–100+ 剧烈打鼾）。除引导固定约 30 cm 同侧床头摆放外，核心自校准层引入**鼾声-安静呼吸锚定比（Snore-to-Breathing Anchor）**：正常呼吸与打鼾发自同一口鼻声源，二者随距离经历完全一致的 $-20\log_{10}(r/r_0)$ 衰减。统计当夜高置信 `breathing` 且无打鼾片段的 RMS 中位数 $L_{\text{breath}}$，只要未被环境底噪掩蔽（$L_{\text{breath}} \ge L_{\text{floor}} + 3\text{ dB}$），即以 $L_{\text{breath}}$ 为相对基准，从物理上抵消摆放距离漂移：

$$
\Delta L_{\text{eff}, i} = \begin{cases} L_{\text{snore}, i} - L_{\text{breath}}, & L_{\text{breath}} \ge L_{\text{floor}} + 3\text{ dB} \quad \text{（距离不变锚定）} \\ (L_{\text{snore}, i} - L_{\text{floor}}) - 6.0, & \text{否则（高底噪掩蔽时降级为环境 SNR）} \end{cases}
$$

随后施加静音门控 $\theta_{\text{gate}}$（默认 8 dB，用户可调）过滤微弱气音以压制轻鼾假阳性，对通过门控的片段提取轻量粗糙度代理 $R_i = \text{clip}(0.65\,m_{30\text{–}120\text{Hz}} + 0.35\,h_{1.5\text{–}4.0\text{kHz}},\ 0,\ 1)$，并融合单夜打鼾能量密度与每小时打鼾事件指数（SEI，临床与 AHI 呈正相关）：

$$
E_{\text{night}} = \frac{1}{T_{\text{sleep,sec}}} \sum_{i=1}^{K} d_i \cdot \left(\frac{\max(0,\ \Delta L_{\text{eff}, i} - \theta_{\text{gate}})}{20}\right)^{1.6} \cdot \big(1 + 0.50\, R_i\big)
$$

$$
\text{SnoreIndex} = 100 \cdot \ln\!\left(1 + 4.2 \cdot E_{\text{night}} + 0.0025 \cdot \text{SEI}\right)
$$

该对数压缩指数对响度高且粗糙度强的连续鼾声呈超线性响应，配合 28 天个人滚动均值与极值包络带即可呈现稳定的跨夜趋势。

<!-- FIGURE:snore_distance_anchor -->

### 伴侣声源分离、跨模态关联与纯手表能力边界

**伴侣打鼾分离**是单机床头监测的物理难点。文献表明，严格盲源分离至少需要双麦克风阵列的空域相位信息，而智能手机机身麦克风间距仅十余厘米，对波长 0.68–3.4 m 的 100–500 Hz 低频鼾声缺乏足够空间指向性。端侧可行方案由三层防线构成：物理层将手机置于佩戴者同侧约 30 cm 处扩大信噪比差异；声纹层对当夜检出片段提取轻量梅尔倒谱嵌入并结合呼吸相位进行双簇聚类，若检测到两套相位交错的独立声源，则在晨起提供各 3 秒试听供用户标记“伴侣”并在后续自动过滤该簇；跨模态层引入 **Apple Watch 生理门控**——当手表记录佩戴者处于 `awake` 或显著体动状态而手机持续检出规律鼾声时，将该段打鼾置信度乘以 0.15 降权归入疑似伴侣或环境干扰。

**跨模态时间轴关联**：晨起将声学事件与 HealthKit 睡眠分期对齐后，先计算 REM 期与 NREM 期打鼾强度比（识别 REM 肌弛缓期上气道塌陷倾向）；再执行“鼾声 → 呼吸静默（≥10 秒）→ 恢复性喘息（`gasp`）→ 30 秒内心率骤升（ΔHR）”级联检索。Azarbarzin 等（2014, 2021）证实，呼吸事件伴随的脉冲式心率跃升与皮层微觉醒强度高度相关，并独立预测非致死性心血管事件（校正 HR = 1.60）。需注意 Series 11 及更早机型每 5 分钟一次的后台心率无法分辨 30 秒级跃升，故喘息后 ΔHR（启发式阈值 ≥6 bpm）联动仅在 Series 12 / Ultra 4 实际产出 5 秒心率流时启用。

**纯 Apple Watch（未开启手机录音）的能力上限**须向研究者与用户明确界定：第一，手表无法后台连续录音，因而无法量化单纯性打鼾；第二，Apple 经 FDA 批准的 `appleSleepingBreathingDisturbances` 在 1,448 人临床试验中对重度 OSA（AHI ≥30）灵敏度为 89.1%、总体特异度为 98.5%（正常组 100.0%、轻度组 91.0%），但对**中度 OSA（AHI 15–<30）灵敏度仅 43.4%**，且难以覆盖轻度 OSA（AHI 5–14）与中枢性呼吸暂停，系统通知门槛亦要求 30 天内 ≥10 晚且 ≥50% 夜晚偏高；第三，后台偶发 15 秒血氧采样频次过低、单次 95% 一致性界限达 ±3–4%，无法计算临床氧减指数（ODI）。

因此，当未开启床头声学监测时，系统不构造虚假打鼾分，而是降级输出“纯手表夜间呼吸稳定性参考指数”。鉴于目前尚无针对该类消费级融合分值的独立临床标准，研究方案给出一组待后续临床数据校准的初始启发式权重：55% 分配给 `appleSleepingBreathingDisturbances` 连续事件率；30% 分配给夜间心率波动度（临床对照研究显示 AHI ≥15 的 OSA 患者睡眠期心率标准差显著高于对照组：7.27 vs 4.69 bpm，p < 0.001，效应量 d = 0.88）；15% 分配给夜间血氧低于 90% 的偶发占比趋势（无血氧硬件时按比例重归一化）。该指数仅用于提示中重度通气异常趋势，不可替代床头声学或临床家庭睡眠呼吸测试（HSAT）/ PSG 诊断。

### 距离无关打鼾强度参考实现（Python）

```python
import math
import statistics
from dataclasses import dataclass
from typing import List, Optional, Dict

@dataclass
class AudioWindowFrame:
    t_sec: float                         # 相对入睡起点的秒数
    rms_dbfs: float                      # 该 1.0s 窗口的 RMS 相对满刻度分贝 (如 -45.0 dBFS)
    p_snore: float                       # CoreML / SoundAnalysis 输出的打鼾概率 [0, 1]
    p_breath: float                      # 安静呼吸概率 [0, 1]
    p_gasp: float                        # 喘息/呛气概率 [0, 1]
    mod_roughness_30_120hz: float        # 30-120 Hz 包络调制能量占比 [0, 1]
    hf_energy_ratio_1500_4000hz: float   # 1.5-4.0 kHz 高频能量比 [0, 1]
    watch_stage: Optional[str] = None    # 跨模态对齐后的手表分期 ('awake','core','deep','rem')

def compute_snore_intensity_score(
    frames: List[AudioWindowFrame],
    hop_sec: float = 0.5,
    strict_mode: bool = True,
    loudness_gate_db: float = 8.0,
) -> Dict[str, float]:
    """
    基于“鼾声-安静呼吸锚定比”距离校准与心理声学粗糙度加权，计算单一综合打鼾强度 SnoreIndex。
    """
    if not frames:
        return {"snore_index": 0.0, "snore_pct": 0.0, "sei_per_hr": 0.0, "gasp_clusters": 0}

    p_thresh = 0.68 if strict_mode else 0.45
    all_db = sorted(f.rms_dbfs for f in frames)
    ambient_floor_db = all_db[max(0, int(0.10 * len(all_db)))]

    quiet_breath_dbs = [
        f.rms_dbfs for f in frames
        if f.p_breath >= 0.55 and f.p_snore < 0.25 and f.watch_stage != "awake"
    ]
    if len(quiet_breath_dbs) >= 20:
        breath_anchor_db = statistics.median(quiet_breath_dbs)
        use_breath_anchor = (breath_anchor_db >= ambient_floor_db + 3.0)
    else:
        breath_anchor_db = ambient_floor_db
        use_breath_anchor = False

    weighted_energy_sum = 0.0
    snore_sec = 0.0
    episode_count = 0
    gasp_after_silence = 0
    in_snore = False
    last_snore_t = -999.0
    total_sleep_sec = max(1.0, sum(hop_sec for f in frames if f.watch_stage != "awake"))

    for f in frames:
        # 跨模态防伴侣干扰：若手表确认佩戴者清醒，显著压低该帧打鼾权重
        eff_p_snore = f.p_snore * (0.15 if f.watch_stage == "awake" else 1.0)

        # 检测“鼾声后静默 ≥10s 伴恢复性喘息”的疑似阻塞事件簇
        if f.p_gasp >= 0.60 and f.watch_stage != "awake" and 10.0 <= (f.t_sec - last_snore_t) <= 60.0:
            gasp_after_silence += 1

        if eff_p_snore >= p_thresh:
            delta_db = (f.rms_dbfs - breath_anchor_db) if use_breath_anchor else (f.rms_dbfs - ambient_floor_db - 6.0)
            if delta_db >= loudness_gate_db:
                roughness = min(1.0, max(0.0, 0.65 * f.mod_roughness_30_120hz + 0.35 * f.hf_energy_ratio_1500_4000hz))
                loud_factor = ((delta_db - loudness_gate_db) / 20.0) ** 1.6
                weighted_energy_sum += hop_sec * loud_factor * (1.0 + 0.50 * roughness)
                snore_sec += hop_sec
                if not in_snore:
                    episode_count += 1
                    in_snore = True
                last_snore_t = f.t_sec
            else:
                in_snore = False
        else:
            in_snore = False

    e_night = weighted_energy_sum / total_sleep_sec
    sei_per_hr = episode_count / (total_sleep_sec / 3600.0)
    snore_index = 100.0 * math.log1p(4.2 * e_night + 0.0025 * sei_per_hr)
    return {
        "snore_index": round(snore_index, 1),
        "snore_pct": round(100.0 * snore_sec / total_sleep_sec, 1),
        "sei_per_hr": round(sei_per_hr, 1),
        "gasp_clusters": gasp_after_silence,
        "used_breath_anchor": float(use_breath_anchor),
    }
```

## 五、冷启动校准、信号预处理与无 PSG 独立验证

### 正态-正态共轭贝叶斯收缩冷启动

新佩戴用户在第 1 天、第 7 天与第 30 天面临显著的基线冷启动难题：Apple Vitals 需约 7 晚建立典型范围（腕温约 5 晚），Oura 需约 14 晚，Garmin HRV Status 需约 21 晚。若仅凭前 2 晚样本直接计算 Z 分数，单晚饮酒或失眠便会扭曲此后两周的基准；若前三周完全屏蔽准备度输出，则会削弱早期反馈价值。

模型采用**正态-正态共轭贝叶斯收缩（Empirical Bayes Shrinkage）**实现无断层过渡。初始化时依据年龄与性别索引大规模人群先验均值 $\mu_0$ 与先验离散度 $\tau_0$：夜间 RMSSD 先验采用 Natarajan 等（2020, *The Lancet Digital Health*）对 8,203,261 名 Fitbit 用户清晨 6–7 时测量的分龄分性别规范值（如 30–31 岁男性中位数 49 ms / IQR 34–71 ms，女性 45 ms / IQR 31–67 ms；60–61 岁收敛至 27–28 ms）；纯 SDNN 管线采用 Voss 等（2015, n = 1,906）的 5 分钟静息 ECG 规范值；静息心率先验采用 Quer 等（2020, *PLOS ONE*, n = 92,457，全人群日间均值 65.5 ± 7.7 bpm，95% 男性 50–80 bpm、女性 53–82 bpm），并按典型 10% 夜间下探进行经验下移。

设用户已累积 $n$ 个有效夜晚，样本均值 $\bar{x}_n$、稳健样本方差 $s_n^2$，取先验等效夜晚数 $k = 5$，后验基线均值 $\hat{\mu}_n$ 与标准差 $\hat{\sigma}_n$ 表示为：

$$
w_{\text{pers}}(n) = \frac{n}{n + k}, \qquad \hat{\mu}_n = \big(1 - w_{\text{pers}}(n)\big)\,\mu_0 + w_{\text{pers}}(n)\,\bar{x}_n
$$

$$
\hat{\sigma}_n = \sqrt{\big(1 - w_{\text{pers}}(n)\big)\,\sigma_{\text{pop,within}}^2 + w_{\text{pers}}(n)\,s_n^2 + \frac{\tau_0^2}{n + k}}
$$

该收缩形式构成三阶段平滑收敛：第 1–6 天个人权重位于 16.7%–54.5%，人群先验起稳定作用且容差标准差自动加宽，抑制早期过度告警；第 7–20 天个人权重升至 58.3%–80.0%，逐步由个体特征主导；满 30 天后权重超过 85.7%（60 天达 92.3%），平滑过渡至个人 60 天滚动基线。

<!-- FIGURE:bayes_cold_start -->

### 信号预处理与边缘场景处理

原始 HealthKit 信号进入评分状态机前须依次通过四项预处理：

- **表带松动 PPG 伪影抑制**：Apple 硬件白皮书指出，腕部组织约 70% 血液位于无搏动静脉床中，翻身肌腱拉扯、外周低灌注及表带漏光易诱发 120+ bpm 伪高峰或 30 bpm 假谷值。系统采用 7 点滑动窗口 Hampel 稳健中位数滤波器（以 $1.4826 \cdot \text{MAD}$ 估计局部尺度，并设 3.5 bpm 最低容差地板防止平稳段过拟合）。在注入 124、115 与 32 bpm 典型松动尖峰的合成夜间心率测试中，滤波器检出全部 3 处异常点，均方根误差（RMSE）由 11.79 bpm 降至 0.15 bpm。此外，连续超过 30 分钟缺失心率且无加速度变化的静置时段判定为离腕或充电并予以剔除。
- **多源睡眠样本扫描线去重**：HealthKit 中 `inBed` 与详细睡眠分期天然重叠，且多款睡眠应用并存时易产生重复时间区间。特征提取前须先分离 `inBed` 层，再对分期层依据来源可信度优先级（`Apple Watch 原生四分期 > 本应用 / 经校验第三方 Watch 分期 > 仅 iPhone 估算`）执行时间轴扫描线切分合并，保证任意时刻仅归属单一状态。
- **主睡眠与午睡分离**：同一归属周期内，间隔 ≤45 分钟的片段合并为连续睡眠块（Sleep Bout）；时长最长且与近期作息相位最契合的睡眠块判定为主睡眠，进入六维评分与心率下探分析；其余 15–180 分钟的次级睡眠块归类为午睡，仅按折算系数抵扣睡眠债，不干扰主睡眠 SOL 与心率指标。
- **倒班人群跨日切分（Night Cutoff）**：按自然日 00:00 切分会割裂常规夜间睡眠，而固定 18:00 或 21:00 亦不适用于夜班工作者。模型引入可配置的日归属分界时刻 $H_{\text{cutoff}}$（常规作息默认 18:00，倒班模式可设为 06:00 或自动锚定近 14 天醒来中位数后推 6 小时），凡**睡眠结束时刻**落入 `(D−1 日 H_cutoff, D 日 H_cutoff]` 的睡眠统一归属至日期 $D$。

### 无 PSG 条件下的分层验证与参数校准

在缺乏医院多导睡眠监测（PSG）实验室的条件下，独立研发团队仍可通过“底层生理信号微基准校验 + 纵向个体内主观锚定”建立可复现的验证流程：

**第一阶段（底层特征客观校验）**：采用消费级心电胸带（如 Polar H10，多篇穿戴效度研究以其作为居家 ECG 级 RR 间期参照）在 3–5 名内部受试者上同步采集 15–20 晚双设备数据，计算手表自算 RMSSD、夜间第 10 百分位 RHR 与胸带基准之间的平均绝对误差（MAE）与组内相关系数（ICC），确认底层特征提取管线无系统偏置。声学侧可构建 500–1,000 条真实卧室多场景样本（涵盖轻鼾、重鼾、喘息、翻身、空调、人声及伴侣远场鼾），由两名标注员独立盲标并核验标注员间一致性 κ，量化 CoreML 分类器的精确率、召回率与误报率。

**第二阶段（个体内纵向主观锚定与权重微调）**：因个体主观评分尺度存在显著异质性，不可直接对跨用户横截面数据求相关。通过晨间简短量表采集卡罗林斯卡嗜睡量表（KSS）与 **Hooper 恢复指数**（主观睡眠质量、疲劳、压力与肌肉酸痛），并记录结构化事件标签（饮酒、深夜进食、发热、高强度训练、止鼾干预）。当 50–100 名参与者各自累积 ≥30 晚（合计 1,500–3,000 晚）配对日志后，先对各被试主观分执行个体内均值中心化（Within-Person Demeaning），再于留一被试交叉验证（LOSO）下求解**带生理区间约束的非负岭回归**（如锁定 $w_{\text{dur}} \in [0.28, 0.40]$、$w_{\text{hrv}} \in [0.22, 0.38]$，避免模型过拟合主观错觉而削弱对无症状生理异常的敏感度），以最大化个体内中位 Spearman 秩相关系数 ρ；同时借助事件标签开展自然实验效度检验，核查饮酒夜准备度降幅、发热前 1–2 天多指标预警召回率及止鼾干预夜 `SnoreIndex` 的变化幅度。

### 信号清洗、冷启动与扫描线去重参考实现（Python）

```python
import math
import statistics
from typing import List, Tuple, Dict

def hampel_filter_ppg(hr_series: List[float], half_window: int = 3, n_sigma: float = 3.0) -> List[float]:
    """针对佩戴松动/翻身导致的夜间 PPG 心率尖峰做 7 点滑动窗口 Hampel 滤波。"""
    n = len(hr_series)
    cleaned = list(hr_series)
    for i in range(n):
        win = hr_series[max(0, i - half_window):min(n, i + half_window + 1)]
        med = statistics.median(win)
        mad = 1.4826 * statistics.median([abs(x - med) for x in win])
        threshold = max(3.5, n_sigma * mad)
        if abs(hr_series[i] - med) > threshold:
            cleaned[i] = med
    return cleaned

def bayesian_cold_start_baseline(
    personal_samples: List[float],
    prior_mean: float,
    prior_between_sd: float,
    prior_within_sd: float,
    shrinkage_k: float = 5.0,
) -> Dict[str, object]:
    """
    正态-正态共轭贝叶斯收缩：平滑过渡第 1 天、第 7 天到第 30 天+ 的个人基线。
    适用于 ln(HRV) 与夜间 RHR。
    """
    n = len(personal_samples)
    if n == 0:
        total_sd = math.sqrt(prior_within_sd ** 2 + prior_between_sd ** 2)
        return {"mean": prior_mean, "sd": total_sd, "personal_weight": 0.0, "stage": "prior_only"}

    w_pers = n / (n + shrinkage_k)
    sample_mean = sum(personal_samples) / n
    if n >= 3:
        med = statistics.median(personal_samples)
        robust_sd = 1.4826 * statistics.median([abs(x - med) for x in personal_samples])
        sample_var = max(robust_sd ** 2, 1e-4)
    else:
        sample_var = prior_within_sd ** 2

    post_mean = (1.0 - w_pers) * prior_mean + w_pers * sample_mean
    post_sd = math.sqrt(
        (1.0 - w_pers) * (prior_within_sd ** 2)
        + w_pers * sample_var
        + (prior_between_sd ** 2) / (n + shrinkage_k)
    )
    stage = "calibrating_early" if n < 7 else ("blending" if n < 21 else "personalized")
    return {
        "mean": round(post_mean, 4),
        "sd": round(post_sd, 4),
        "personal_weight": round(w_pers, 3),
        "stage": stage,
    }

def deduplicate_sleep_intervals(
    intervals: List[Tuple[float, float, str, int]]
) -> List[Tuple[float, float, str]]:
    """
    扫描线去重多源 HealthKit 睡眠样本。
    输入每项: (start_ts, end_ts, stage_label, source_priority)，priority 数值越小优先级越高。
    调用前须先剥离 inBed 样本单独处理。
    """
    if not intervals:
        return []
    coords = sorted({t for s, e, _, _ in intervals for t in (s, e)})
    merged: List[Tuple[float, float, str]] = []
    for a, b in zip(coords[:-1], coords[1:]):
        if b <= a:
            continue
        mid = 0.5 * (a + b)
        covering = [(prio, stage) for s, e, stage, prio in intervals if s <= mid < e]
        if not covering:
            continue
        _, best_stage = min(covering, key=lambda item: item[0])
        if merged and merged[-1][2] == best_stage and abs(merged[-1][1] - a) < 1e-6:
            merged[-1] = (merged[-1][0], b, best_stage)
        else:
            merged.append((a, b, best_stage))
    return merged
```

## 六、主流架构对比与 HealthKit 工程边界

### 主流方案横向对比

| 评估维度 | Cadence 端侧架构 | Apple 原生（watchOS 26.2 + Vitals） | AutoSleep + AutoSnore | Oura Ring（Gen 4） | WHOOP 4.0 / Garmin Firstbeat |
| --- | --- | --- | --- | --- | --- |
| **核心输入特征** | 睡眠分期、夜间心率、分层 HRV、腕温、呼吸率、呼吸紊乱、ACWR 负荷 + 可选床头音频 | 时长、13 晚规律、中断；Vitals 涵盖心率、呼吸、腕温、血氧、时长（S12/U4 换 HRV） | Watch 体动/心率或 Apple 分期、心率下探、HRV/醒来心率、腕温、血氧 + AutoSnore 独立录音 | 指端连续 PPG（5 分钟 HRV/RHR 曲线）、指端皮肤温度、加速度计、SpO2 | WHOOP：52 Hz 连续 PPG + 三轴；Garmin：全天候 PPG 压力、睡眠、负荷与恢复时间 |
| **HRV 口径与窗口** | 分层隔离：iOS 27 原生 RMSSD $\rightarrow$ 逐拍重构 RMSSD $\rightarrow$ 独立 SDNN；高密按期加权、稀疏取 NREM 中位数 | 旧款为稀疏后台 SDNN；S12/U4 引入 5 分钟级高密度 HRV 与原生 Recovery HRV，公式未公开 | SDNN；自动选取早期/晚期睡眠读数，推荐晨起 1 分钟正念呼吸 | 整夜 5 分钟采样 RMSSD 均值；14 天加权对比约 60 天长期基线 | WHOOP：偏向末段深睡（SWS）的加权 RMSSD；Garmin：7 天夜间 RMSSD 对比 21 天+ 基线 |
| **评分模型特点** | 六维非线性睡眠分 + 时长软门控 + 不对称睡眠债；多指标准备度 + 周期/饮酒/发热差异归因 | Sleep Score 固定 50/30/20；Vitals 仅做 ≥2 项越界被动提示，不开放 Readiness API | 目标达成四环评分 + 7 天加权 Sleep Bank；Readiness 仅含 HRV 与醒来心率，未纳入负荷与周期校正 | 睡眠与准备度解耦，具备心率最低点 Recovery Index 与周期追踪（报道 JMIR 排卵检测准确率 >96%） | WHOOP 侧重动态睡眠需求与三色恢复；Garmin 侧重多日训练负荷与全天 Body Battery |
| **打鼾与呼吸能力** | 级联 SED + 呼吸锚定比 `SnoreIndex` + 喘息/ΔHR/BDI 跨模态联动（研究路线） | 仅支持加速度计驱动的 `Breathing Disturbances`（重度 OSA 灵敏度 89.1%，无打鼾检测） | AutoSnore 独立端侧录音输出 Snurk Rating 与 28 天基线，并与分期叠图；无呼吸锚定校准 | 夜间血氧与呼吸规律监测，无端侧麦克风打鼾量化 | 呼吸率与血氧趋势，无打鼾声学分析 |
| **主要优势** | 零额外硬件、全端侧隐私、兼容新旧 Watch 代际、可解释归因且抑制距离漂移与周期误判 | 系统免费内置、零额外功耗、具备 FDA 呼吸暂停临床验证白皮书（媒体报道 Sleep Score 基于约 500 万晚数据） | 买断制无订阅、支持倒班与自动午睡、Apple 生态整合成熟 | 指端 PPG 夜间信号质量优于腕部，无感佩戴且续航较长 | 连续高采样 PPG，面向耐力与竞技人群的负荷恢复耦合成熟 |
| **主要局限** | 依赖夜间佩戴续航；旧款 Watch 稀疏 HRV 限制单夜细粒度 | 原生睡眠分未纳入心率下探与呼吸紊乱，缺乏睡眠债与细粒度训练恢复建议 | 较依赖手动目标设定，易受饮酒或生理周期干扰；AutoSnore 对摆放位置敏感 | 需购置专用戒指硬件与月度订阅 | 需专用硬件，与 Apple Watch 原生生态分离 |
| **端侧工程复杂度** | 中高（HealthKit 异构管道 + CoreML 级联音频流 + 状态机） | 系统原生（第三方不可直接访问底层 raw PPG） | 中（启发式规则 + 独立音频分类应用） | 高（自研硬件固件与算法栈） | 极高（专有传感器固件与大规模队列标定） |

### HealthKit 与端侧音频的八项工程边界与防护

1. **锁屏状态后台查询触发 `HKError Code 6`**：HealthKit 数据库在 iPhone 锁屏期间处于硬件静态加密保护下。即便已启用 `enableBackgroundDelivery`、`HKObserverQuery` 或由 iOS 15.2+ 应用预热唤醒进程，设备未解锁时发起读取仍将抛出 `Protected health data is inaccessible`（Code 6）。查询前须校验 `UIApplication.shared.isProtectedDataAvailable`；若为 `false`，应挂起任务并监听 `UIApplication.protectedDataDidBecomeAvailableNotification`，于设备解锁后自动触发增量重算。
2. **`HKCategoryValueSleepAnalysis` 多源重叠与睡前 `awake` 缺失**：直接累加全部返回样本会因 `inBed` 与分期重叠及多款应用并发写入而使总时长成倍膨胀；且 Apple Watch 仅记录两段睡眠之间的清醒期，睡前卧床清醒不会记作 `awake`。预处理阶段必须分离 `inBed` 并通过来源优先级扫描线去重，同时在缺乏关灯锚点时自动降级 SOL 权重。
3. **双端存储同步延迟与睡眠专注强耦合**：iPhone 与 Apple Watch 维护独立 HealthKit 存储库，同步时机由系统调度决定（夜间开启飞行模式时须待关闭后延迟回传）；未开启睡眠专注或单夜睡眠不足 4 小时亦不会生成腕温样本。工程上应使用 `HKAnchoredObjectQuery` 持续消费增量更新，支持晨起先做暂态展示、补齐后静默重算。
4. **混用 `SDNN` / `RMSSD` 与忽略 `precededByGap` 标志**：iOS 27 引入 `heartRateVariabilityRMSSD` 后，若本地表结构未按统计量类型隔离，设备换代或跨源同步将造成基线断层；通过 `HKHeartbeatSeriesQuery` 重构 RMSSD 时，若未在 `precededByGap == true` 处断开相邻心搏（1 分钟窗口平均存在约 5 处漏拍），跨间隙差分会制造数百毫秒的虚假极值。
5. **误用日间 `restingHeartRate` 与高频心率内存峰值**：HealthKit `restingHeartRate` 为日间静息估算的当日汇总单值，不能反映前夜恢复状况；Series 12 / Ultra 4 后台 5 秒心率可达每日约 17,280 条且包含 `count > 1` 聚合子样本，全量 `HKSampleQuery` 易引起存储阻塞与内存尖峰。应始终基于夜间原始 `heartRate` 实时求取第 10 百分位数，并全链路采用带游标与 `limit` 的 `HKAnchoredObjectQuery` 及 `HKStatisticsCollectionQuery`。
6. **地区合规与硬件代际造成的传感器通道缺失**：2024 年 1 月 18 日后美版部分型号（LW/A、LS/A）及 SE 3 无血氧传感器输出；Series 7 及更早机型无腕温；Series 8 及更早机型无 `appleSleepingBreathingDisturbances`，且睡眠呼吸暂停通知受地区审批限制。评分引擎必须内建动态权重重归一化机制，遇通道缺失时将其权重按比例分摊至可用维度并隐藏对应视图，严禁填充 0 值。
7. **更换设备引起的腕温基线重置**：换绑新 Apple Watch 后，夜间腕温约 5 晚基线会重新建立，且新旧表体热阻接触存在系统差。读取 `appleSleepingWristTemperature` 时须比对 `sourceRevision.productType` 与 `device.hardwareVersion`，检测到硬件切换即自动将该通道回退至 5 天静默校准态，暂不参与异常护栏判定。
8. **床头整夜录音的 `AVAudioSession` 抢占与热管理**：将 `AVAudioSession` 设为 `.record` 会静音系统输出；夜间来电、VoIP、系统闹钟或其他应用的静音保活音频均可能中断采集会话。标准做法为配置 `.playAndRecord` 联合 `.mixWithOthers` 与 `.allowBluetooth`，监听 `AVAudioSession.interruptionNotification` 并在 `.shouldResume` 为真时自动恢复 `AVAudioEngine`；同时支持睡前外放结束后延后启动录音，并在低电量或机身升温时动态放宽第二阶段 CoreML 推理步长。

---

## 七、参考来源（55 组）

1. 导论
   - What Is a Good HRV on Apple Watch? What Your SDNN Means — `https://www.escapethematrix.app/guides/good-hrv-apple-watch/`
   - How Often Does Apple Watch Measure HRV? - Wellhero — `https://wellhero.co/how-often-does-apple-watch-measure-hrv/`
   - Five-Second Heart Rate: What Changes for HealthKit Apps — `https://blakecrosley.com/blog/five-second-heart-rate-healthkit`
   - Apple Watch Stress Tracking: No Score, But the Data Is There (2026) — `https://www.kygo.app/post/apple-watch-stress-tracking-explained`
2. 表：睡眠分期
   - Configure - AutoSleep — `https://autosleepapp.tantsissa.com/settings/configure`
   - 【Swift/watchOS/iOS】HealthKitで睡眠分析(SleepAnalysis)を行う — `https://appdev-room.com/swift-healthkit-sleep`
   - Estimating Sleep Stages from Apple Watch — `https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf`
   - HKCategoryValueSleepAnalysis | Apple Developer Documentation — `https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis`
   - How Often Does Apple Watch Measure HRV? - Wellhero — `https://wellhero.co/how-often-does-apple-watch-measure-hrv/`
3. 表：夜间心率/静息心率/HRV/腕温/呼吸率等
   - View your sleep score on Apple Watch — `https://support.apple.com/en-is/guide/watch/apded441a669/watchos`
   - watchOS 26.2 with improved sleep scores : r/bevelhealth - Reddit — `https://www.reddit.com/r/bevelhealth/comments/1pldvx5/watchos_262_with_improved_sleep_scores/`
   - Apple Sleep Score Explained: How It Works - Tech Between the Lines — `https://www.techbetweenthelines.com/apples-sleep-score-the-one-number-your-wrist-has-been-waiting-to-tell-you/`
   - Apple Watch Sleep Score and Hypertension Notifications, Explained — `https://iwatchly.com/blog/apple-watch-sleep-score-and-hypertension-notifications-explained`
4. 模块一：睡眠医学共识
   - Recommended Amount of Sleep for a Healthy Adult - ResearchGate — `https://www.researchgate.net/publication/276356097_Recommended_Amount_of_Sleep_for_a_Healthy_Adult_A_Joint_Consensus_Statement_of_the_American_Academy_of_Sleep_Medicine_and_Sleep_Research_Society`
   - (PDF) Recommended Amount of Sleep for a Healthy Adult: A Joint — `https://scispace.com/papers/recommended-amount-of-sleep-for-a-healthy-adult-a-joint-1xnsmvtsad`
   - National Sleep Foundation's sleep quality recommendations — `https://escholarship.org/content/qt9xc5x5h2/qt9xc5x5h2_noSplash_a3426a63a641811371cd9914784a6ea3.pdf`
   - What is good quality sleep? National Sleep Foundation provides — `https://www.sciencedaily.com/releases/2017/01/170123094549.htm`
   - National Sleep Foundation's sleep quality recommendations: First — `https://www.researchgate.net/publication/312245739_National_Sleep_Foundation's_sleep_quality_recommendations_First_report`
5. 模块一：动态需求基准
   - (PDF) Recommended Amount of Sleep for a Healthy Adult: A Joint — `https://scispace.com/papers/recommended-amount-of-sleep-for-a-healthy-adult-a-joint-1xnsmvtsad`
6. 模块一：SE 与 SOL
   - HKCategoryValueSleepAnalysis | Apple Developer Documentation — `https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis`
   - Today - AutoSleep — `https://autosleepapp.tantsissa.com/today`
   - Sleep Contributors - Oura Member Care — `https://support.ouraring.com/hc/articles/360057792293-Sleep-Contributors`
   - Your Oura Sleep Score & How To Interpret It — `https://ouraring.com/blog/sleep-score/`
7. 模块一：睡眠连续性与碎片化
   - National Sleep Foundation's sleep quality recommendations — `https://escholarship.org/content/qt9xc5x5h2/qt9xc5x5h2_noSplash_a3426a63a641811371cd9914784a6ea3.pdf`
   - Estimating Sleep Stages from Apple Watch — `https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf`
8. 模块一：年龄自适应睡眠结构
   - Meta-Analysis of Quantitative Sleep Parameters From Childhood to — `https://www.researchgate.net/publication/8140802_Meta-Analysis_of_Quantitative_Sleep_Parameters_From_Childhood_to_Old_Age_in_Healthy_Individuals_Developing_Normative_Sleep_Values_Across_the_Human_Lifespan`
   - Normative Sleep Values Across Human Lifespan - Sleep-EVAL — `https://www.sleepeval.com/norms/acrossLifespan.html`
   - (PDF) `https://academic.oup.com/sleep/article-pdf/27/7/1255/19289002/sleep-27-7-1255.pdf`
   - National Sleep Foundation's sleep quality recommendations — `https://escholarship.org/content/qt9xc5x5h2/qt9xc5x5h2_noSplash_a3426a63a641811371cd9914784a6ea3.pdf`
   - Estimating Sleep Stages from Apple Watch — `https://www.apple.com/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf`
9. 模块一：夜间心血管恢复 HR Dip
   - Nocturnal Non-dipping Of Heart Rate Predicts Cardiovascular — `https://www.researchgate.net/publication/38015600_Nocturnal_Non-dipping_Of_Heart_Rate_Predicts_Cardiovascular_Events_In_Hypertensive_Patients`
   - Night-Time Non-dipping Blood Pressure and Heart Rate - PMC — `https://pmc.ncbi.nlm.nih.gov/articles/PMC8637909/`
   - Configure - AutoSleep — `https://autosleepapp.tantsissa.com/settings/configure`
   - Today - AutoSleep — `https://autosleepapp.tantsissa.com/today`
10. 模块一：Oura 吊床曲线
   - What Your Oura Readiness Score Actually Means (And What To Do — `https://stayonprotocol.com/learn/oura-readiness-score`
   - Oura Ring Elevated Heart Rate at Night: Causes and Fixes – Remade — `https://getremade.com/blogs/learn/oura-ring-elevated-heart-rate-at-night`
   - how can i bring up my recovery index? : r/ouraring - Reddit — `https://www.reddit.com/r/ouraring/comments/1gwm701/how_can_i_bring_up_my_recovery_index/`
11. 模块一：入睡规律性
   - Sleep Debt: What It Is, Effects, and How to Recover - WHOOP — `https://www.whoop.com/us/en/thelocker/what-is-sleep-debt-catch-up/`
   - How to Get a Perfect Sleep Score | Dumbo Health — `https://www.dumbo.health/biohacking-blueprint/perfect-sleep-score`
   - Garmin Training Readiness - the5krunner — `https://the5krunner.com/garmin-features/training/training-readiness/`
   - View your sleep score on Apple Watch — `https://support.apple.com/en-is/guide/watch/apded441a669/watchos`
12. 模块一：短睡高分漏洞与软门控
   - Apple Sleep Score Explained: How It Works - Tech Between the Lines — `https://www.techbetweenthelines.com/apples-sleep-score-the-one-number-your-wrist-has-been-waiting-to-tell-you/`
   - Apple Watch Sleep Score and Hypertension Notifications, Explained — `https://iwatchly.com/blog/apple-watch-sleep-score-and-hypertension-notifications-explained`
   - (PDF) Recommended Amount of Sleep for a Healthy Adult: A Joint — `https://scispace.com/papers/recommended-amount-of-sleep-for-a-healthy-adult-a-joint-1xnsmvtsad`
13. 模块一：14 天不对称睡眠债
   - Personalized alertness prediction using video-based ocular and — `https://academic.oup.com/sleep/article/48/11/zsaf149/8155575`
   - Sleep's Role in Enhancing Cognition | PDF - Scribd — `https://www.scribd.com/document/946647041/annurev-psych-032620-034127`
   - Estimating individual optimal sleep duration and potential sleep debt — `https://www.researchgate.net/publication/309619968_Estimating_individual_optimal_sleep_duration_and_potential_sleep_debt`
   - Understanding the Need for Sleep to Improve Cognition — `https://www.annualreviews.org/content/journals/10.1146/annurev-psych-032620-034127`
   - WHOOP for metrics with a meaning - Hallmanac — `https://hallmanac.danahall.org/whoop-for-metrics-with-a-meaning/`
14. 模块一：睡眠信用缓冲
   - Wellness - AutoSleep — `https://autosleepapp.tantsissa.com/clock/wellness`
15. 模块一：动态个人睡眠需求
   - Is 6 Hours of Sleep Enough? What 4 to 8 Hours Do to You - Somnevia — `https://somnevia.com/blogs/sleep-tips/is-6-hours-of-sleep-enough`
   - Coaches Manual | WeCOACH — `https://wecoachsports.org/wp-content/uploads/whoop-coaches-manual.pdf`
   - Estimating individual optimal sleep duration and potential sleep debt — `https://www.researchgate.net/publication/309619968_Estimating_individual_optimal_sleep_duration_and_potential_sleep_debt`
16. 模块一：仿真验证
   - Sleep's Role in Enhancing Cognition | PDF - Scribd — `https://www.scribd.com/document/946647041/annurev-psych-032620-034127`
   - Estimating individual optimal sleep duration and potential sleep debt — `https://www.researchgate.net/publication/309619968_Estimating_individual_optimal_sleep_duration_and_potential_sleep_debt`
17. 模块二：准备度与 HRV 共识
   - Your Oura Sleep Score & How To Interpret It — `https://ouraring.com/blog/sleep-score/`
   - What Your Oura Readiness Score Actually Means (And What To Do — `https://stayonprotocol.com/learn/oura-readiness-score`
   - HRV: Apple Watch SDNN vs Health Connect RMSSD · AIFitnessAPI — `https://aifitnessapi.com/blog/hrv-sdnn-vs-rmssd`
   - Best Practice Guidelines Measurement, analysis and interpretation — `https://ascwrstorageprod001.ausport.gov.au/assets/1130260-a743cQA6hl03GTX0unXV4w.pdf?sv=2026-02-06&st=2026-11-01T01%3A00%3A17Z&se=2026-11-01T09%3A00%3A17Z&sr=b&sp=r&sig=XaTSB5gZOAWXfi3TuqEGvg6nNMXBCGTTv3ws0aZE8Cg%3D`
   - RMSSD vs SDNN: Which HRV Metric Should You Use? - Cora — `https://www.corahealth.app/blog/rmssd-vs-sdnn-which-hrv-metric`
18. 模块二：三级隔离 HRV 提取管线
   - HRV: Apple Watch SDNN vs Health Connect RMSSD · AIFitnessAPI — `https://aifitnessapi.com/blog/hrv-sdnn-vs-rmssd`
   - What Is a Good HRV on Apple Watch? What Your SDNN Means — `https://www.escapethematrix.app/guides/good-hrv-apple-watch/`
   - How Often Does Apple Watch Measure HRV? - Wellhero — `https://wellhero.co/how-often-does-apple-watch-measure-hrv/`
   - Five-Second Heart Rate: What Changes for HealthKit Apps — `https://blakecrosley.com/blog/five-second-heart-rate-healthkit`
19. 模块二：夜间采样窗口筛选与对数变换
   - Heart rate variability in normal and pathological sleep - Frontiers — `https://www.frontiersin.org/journals/physiology/articles/10.3389/fphys.2013.00294/full`
   - Heart rate variability during daytime naps in healthy adults — `http://sleepandcognitionlab.org/wp-content/uploads/2018/09/Cellini_et_al-Psychophysiology.pdf`
   - What Is a Normal HRV for My Age? How to Read Your Number — `https://open-vital.com/blog/what-is-a-normal-hrv-for-my-age`
   - Apple Watch HRV, Explained: Why It Doesn't Match WHOOP, Oura — `https://open-vital.com/blog/apple-watch-hrv-explained-sdnn-vs-rmssd`
20. 模块二：人群横截面基线离散度
   - Inter- and intraindividual variability in daily resting heart rate and its — `https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0227709`
   - What Is a Normal HRV for My Age? How to Read Your Number — `https://open-vital.com/blog/what-is-a-normal-hrv-for-my-age`
21. 模块二：HRV 双窗口偏离与 SWC
   - What Your Oura Readiness Score Actually Means (And What To Do — `https://stayonprotocol.com/learn/oura-readiness-score`
   - Oura Readiness Score Explained: The Nine Contributors - Peptide AI — `https://peptideai.co/oura-readiness-score`
   - RMSSD vs SDNN: Which HRV Metric Should You Use? - Cora — `https://www.corahealth.app/blog/rmssd-vs-sdnn-which-hrv-metric`
   - Heart Rate Variability (HRV) for Endurance Athletes - AthleteOS — `https://myathleteos.com/blog/heart-rate-variability-hrv-for-endurance-athletes/`
22. 模块二：自主神经非单调响应与 CV7
   - Oura Readiness Score Explained: The Nine Contributors - Peptide AI — `https://peptideai.co/oura-readiness-score`
   - Heart Rate Variability (HRV) for Endurance Athletes - AthleteOS — `https://myathleteos.com/blog/heart-rate-variability-hrv-for-endurance-athletes/`
   - Blog Posts - HRV4Training — `https://www.hrv4training.com/blog2/previous/8`
   - RMSSD vs SDNN: Which HRV Metric Should You Use? - Cora — `https://www.corahealth.app/blog/rmssd-vs-sdnn-which-hrv-metric`
   - HRV: Means and Variation - HRVtraining — `https://hrvtraining.com/2014/04/05/hrv-means-and-variation/`
23. 模块二：夜间 RHR、腕温与呼吸率
   - Using Apple Watch to measure heart rate, calorimetry, and activity — `https://www.apple.com/health/pdf/Heart_Rate_Calorimetry_Activity_on_Apple_Watch_November_2024.pdf`
   - What Your Oura Readiness Score Actually Means (And What To Do — `https://stayonprotocol.com/learn/oura-readiness-score`
   - Can Apple Watch Detect Illness Before Symptoms? | Ness — `https://ness-health.com/blog/apple-watch-detect-illness-before-symptoms`
   - Wrist temperature on Apple Watch: what it measures - Welltory — `https://welltory.com/blog/wrist-temperature`
   - Apple Watch Wrist Temperature: What the Numbers Mean — `https://www.sanolabs.eu/en/blog/apple-watch-wrist-temperature`
24. 模块二：ACWR 负荷争议权衡
   - ACWRとは？急性慢性負荷比の計算と0.8〜1.3の根拠・批判 | S-CADE — `https://www.top.s-cade.com/blog/acwr`
   - Acute:Chronic Workload Ratio (ACWR): Rolling vs EWMA Guide — `https://athletepilot.org/acwr-workload-ratio-explained.html`
   - Acute chronic workload ratio (ACWR) explained - Tletify — `https://www.tletify.com/en/acwr-acute-chronic-workload-ratio/`
   - RouteRun の背景にある研究 — `https://routerun.jp/docs/papers/`
25. 模块二：六大子分融合与 5 级状态
   - Garmin Training Readiness - the5krunner — `https://the5krunner.com/garmin-features/training/training-readiness/`
   - Readiness - AutoSleep — `https://autosleepapp.tantsissa.com/today/readiness`
   - Oura Readiness Score Explained: The Nine Contributors - Peptide AI — `https://peptideai.co/oura-readiness-score`
26. 模块二：表：场景混淆归因
   - Wrist temperature on Apple Watch: what it measures - Welltory — `https://welltory.com/blog/wrist-temperature`
   - How Wearables Detect Your Cycle: The Tech Explained - Go Go Gaia — `https://www.go-go-gaia.com/blog/how-wearables-track-your-cycle.html`
   - Menstrual Cycle Tracking With Fitness Trackers: What To Look At — `https://nuawoman.com/blog/menstrual-cycle-tracking-with-fitness-trackers-what-digital-biomarkers-to-look-at/`
   - Oura Ring Cycle Tracking: AI Model for Women's Wearable Health — `https://www.themomentum.ai/blog/oura-womens-health-ai-model`
   - Best smart ring for cycle tracking and ovulation (2026) - Ultrahuman — `https://www.ultrahuman.com/blog/best-smart-ring-for-cycle-tracking/`
27. 模块三：SED 方案引入
   - Snore Intensity - AutoSleep — `https://autosleepapp.tantsissa.com/today/snore-intensity`
   - How It Works - AutoSnore — `https://autosnore.tantsissa.com/how-it-works`
28. 模块三：表：端侧 SED 方案对比
   - Enhancing Snoring Detection with Statistical Analysis of Audio — `https://www.researchgate.net/publication/375781422_Enhancing_Snoring_Detection_with_Statistical_Analysis_of_Audio_Features`
   - Snoring Sound Classification Using 1D-CNN Model Based on Multi — `https://www.ijfis.org/journal/view.html?uid=980&vmd=Full`
   - (PDF) Snoring Sound Classification Using 1D-CNN Model Based on — `https://www.researchgate.net/publication/359506198_Snoring_Sound_Classification_Using_1D-CNN_Model_Based_on_Multi-Feature_Extraction`
29. 模块三：MPSSC 开源语料微调
   - Snoring Classified - The Munich - Passau Snore Sound Corpus | PDF — `https://www.scribd.com/document/714222322/Snoring-classified-The-Munich-Passau-Snore-Sound-Corpus`
   - Neural Approaches to Dynamics of Signal Exchanges [1st ed. 2020 — `https://dokumen.pub/neural-approaches-to-dynamics-of-signal-exchanges-1st-ed-2020-978-981-13-8949-8-978-981-13-8950-4.html`
   - Transfer Learning for Audio Data with YAMNet - The TensorFlow Blog — `https://blog.tensorflow.org/2021/03/transfer-learning-for-audio-data-with-yamnet.html`
30. 模块三：两阶段低功耗级联架构
   - How It Works - AutoSnore — `https://autosnore.tantsissa.com/how-it-works`
   - Snore Intensity - AutoSleep — `https://autosleepapp.tantsissa.com/today/snore-intensity`
31. 模块三：距离漂移与心理声学
   - How It Works - AutoSnore — `https://autosnore.tantsissa.com/how-it-works`
   - The annoyance of snoring and psychoacoustic parameters — `https://epub.uni-regensburg.de/63818/`
   - Snoring - An Acoustic Definition — `https://d-nb.info/1248484509/34`
   - Accuracy of a Smartphone Application Measuring Snoring in Adults — `https://pmc.ncbi.nlm.nih.gov/articles/PMC8304057/`
   - Frequency analysis of snoring sounds during simulated and — `https://www.researchgate.net/publication/5362758_Frequency_analysis_of_snoring_sounds_during_simulated_and_nocturnal_snoring`
32. 模块三：三层防距离漂移校准机制
   - How It Works - AutoSnore — `https://autosnore.tantsissa.com/how-it-works`
   - AutoSnore: Snoring Recorder - App Store - Apple — `https://apps.apple.com/ae/app/autosnore-snoring-recorder/id6746705608`
33. 模块三：静音门控与粗糙度代理
   - How It Works - AutoSnore — `https://autosnore.tantsissa.com/how-it-works`
   - Accuracy of a Smartphone Application Measuring Snoring in Adults — `https://pmc.ncbi.nlm.nih.gov/articles/PMC8304057/`
   - inter-noise 2007 - mediaTUM — `https://mediatum.ub.tum.de/doc/1138536/document.pdf`
   - Artificial Intelligence Analysis of Snoring Sounds for Inferring — `https://artificial-intelligence--w0tvbu6.gamma.site/`
   - Frequency analysis of snoring sounds during simulated and — `https://www.researchgate.net/publication/5362758_Frequency_analysis_of_snoring_sounds_during_simulated_and_nocturnal_snoring`
34. 模块三：28 天基线包络带
   - Snore Intensity - AutoSleep — `https://autosleepapp.tantsissa.com/today/snore-intensity`
35. 模块三：伴侣打鼾分离
   - deep-sleep.pdf — `https://etheses.whiterose.ac.uk/id/eprint/29316/1/deep-sleep.pdf`
   - How It Works - AutoSnore — `https://autosnore.tantsissa.com/how-it-works`
   - WO2016110804A1 - Mobile wearable monitoring systems — `https://patents.google.com/patent/WO2016110804A1/en`
36. 模块三：跨模态时间轴关联
   - Relationship between Arousal Intensity and Heart Rate Response to — `https://pmc.ncbi.nlm.nih.gov/articles/PMC4044744/`
   - Arousal Responses during Overnight Polysomnography and their — `https://www.researchgate.net/publication/270826645_Arousal_Responses_during_Overnight_Polysomnography_and_their_Reproducibility_in_Healthy_Young_Adults`
   - The Sleep Apnea–Specific Pulse-Rate Response Predicts — `https://www.researchgate.net/publication/348291447_The_Sleep_Apnea-Specific_Pulse-Rate_Response_Predicts_Cardiovascular_Morbidity_and_Mortality`
   - Five-Second Heart Rate: What Changes for HealthKit Apps — `https://blakecrosley.com/blog/five-second-heart-rate-healthkit`
37. 模块三：纯 Apple Watch 能力上限
   - Snore Intensity - AutoSleep — `https://autosleepapp.tantsissa.com/today/snore-intensity`
   - Estimating Breathing Disturbances and Sleep Apnea Risk ... - Apple — `https://www.apple.com/health/pdf/sleep-apnea/Sleep_Apnea_Notifications_on_Apple_Watch_September_2024.pdf`
   - How Apple Watch detects 89% of severe sleep apnea — `https://www.empirical.health/blog/apple-watch-sleep-apnea/`
   - Apple Watch Sleep Apnea Alerts: How They Work, What to Do — `https://acibademinternational.com/blog/apple-watch-sleep-apnea-notifications-how-the-feature-works-and-what-to-do-after-one/`
   - (PDF) AI-driven sleep apnea screening with overnight blood oxygen — `https://www.researchgate.net/publication/391121939_AI-driven_sleep_apnea_screening_with_overnight_blood_oxygen_saturation_current_practices_and_future_directions`
38. 模块三：纯手表夜间呼吸稳定性风险指数
   - The Importance of Sleep Fragmentation on the Hemodynamic — `https://www.frontiersin.org/journals/physiology/articles/10.3389/fphys.2020.00104/full`
   - Apple Watch Sleep Apnea Alert? What to Do Next | Ueno Snoring — `https://mdf.or.jp/ibiki-clinic/blog_en/apple-watch-wearable-sleep-apnea-alert/`
   - How Apple Watch detects 89% of severe sleep apnea — `https://www.empirical.health/blog/apple-watch-sleep-apnea/`
   - Apple Watch Sleep Apnea Alerts: How They Work, What to Do — `https://acibademinternational.com/blog/apple-watch-sleep-apnea-notifications-how-the-feature-works-and-what-to-do-after-one/`
39. 模块四：冷启动矛盾
   - Apple Watch Vitals Out of Range: What to Do - Sam Health — `https://www.sanolabs.eu/en/blog/apple-watch-vitals-out-of-range-what-to-do`
   - Garmin Training Readiness - the5krunner — `https://the5krunner.com/garmin-features/training/training-readiness/`
   - Oura Readiness Score Explained: The Nine Contributors - Peptide AI — `https://peptideai.co/oura-readiness-score`
   - Personal Health Baseline: Read Your Apple Watch Data — `https://bodyinsightsapp.com/blog/personal-health-baseline`
40. 模块四：正态-正态共轭贝叶斯收缩先验
   - What Is a Normal HRV for My Age? How to Read Your Number — `https://open-vital.com/blog/what-is-a-normal-hrv-for-my-age`
   - (PDF) Heart rate variability with photoplethysmography in 8 million — `https://www.researchgate.net/publication/347263331_Heart_rate_variability_with_photoplethysmography_in_8_million_individuals_a_cross-sectional_study`
   - HRV by Age: Normal Ranges, Chart, and Your Percentile - Ness — `https://ness-health.com/tools/hrv-by-age`
   - Inter- and intraindividual variability in daily resting heart rate and its — `https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0227709`
   - Inter- and intraindividual variability in daily resting heart rate and its — `https://pmc.ncbi.nlm.nih.gov/articles/PMC7001906/`
41. 模块四：Hampel 滤波与离腕剔除
   - Using Apple Watch to measure heart rate, calorimetry, and activity — `https://www.apple.com/health/pdf/Heart_Rate_Calorimetry_Activity_on_Apple_Watch_November_2024.pdf`
   - Configure - AutoSleep — `https://autosleepapp.tantsissa.com/settings/configure`
42. 模块四：多源 HealthKit 扫描线去重
   - HKCategoryValueSleepAnalysis | Apple Developer Documentation — `https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis`
   - HKCategorySample | Apple Developer Documentation — `https://developer.apple.com/documentation/healthkit/hkcategorysample`
   - How to differentiate sources with HealthKit sleep query — `https://stackoverflow.com/questions/61686752/how-to-differentiate-sources-with-healthkit-sleep-query`
   - How can I get non-overlapping sleep samples from HealthKit in Swift? — `https://stackoverflow.com/questions/76314275/how-can-i-get-non-overlapping-sleep-samples-from-healthkit-in-swift`
43. 模块四：主睡眠与午睡切分
   - WHOOP for metrics with a meaning - Hallmanac — `https://hallmanac.danahall.org/whoop-for-metrics-with-a-meaning/`
   - Sleep Debt: What It Is, Effects, and How to Recover - WHOOP — `https://www.whoop.com/us/en/thelocker/what-is-sleep-debt-catch-up/`
   - Coaches Manual | WeCOACH — `https://wecoachsports.org/wp-content/uploads/whoop-coaches-manual.pdf`
44. 模块四：倒班人群跨日切分
   - Quick Start Guide - AutoSleep — `https://autosleepapp.tantsissa.com/user-guide/quick-guide`
45. 模块四：第一阶段底层特征客观校验
   - Apple Watch HRV, Explained: Why It Doesn't Match WHOOP, Oura — `https://open-vital.com/blog/apple-watch-hrv-explained-sdnn-vs-rmssd`
   - How Accurate Is WHOOP? HR, HRV and ECG Evidence - ChatPPG — `https://chatppg.com/blog/how-accurate-is-whoop`
46. 模块四：第二阶段个体内纵向主观锚定与权重微调
   - (PDF) Sleep monitoring in individual sports Sleep quality monitoring — `https://www.researchgate.net/publication/342721011_Sleep_monitoring_in_individual_sports_Sleep_quality_monitoring_in_individual_sports_athletes_parameters_and_definitions_by_systematic_review_REVIEWS`
   - Heart rate variability during daytime naps in healthy adults — `https://www.researchgate.net/publication/286932734_Heart_rate_variability_during_daytime_naps_in_healthy_adults_Autonomic_profile_and_short-term_reliability`
   - The future use of sleep-related metrics within military human — `https://nhrcsd.dspacedirect.org/bitstreams/88305298-878d-4453-a72f-2911e62525ef/download`
   - How It Works - AutoSnore — `https://autosnore.tantsissa.com/how-it-works`
47. 综合架构对比矩阵
   - Apple Watch Vitals Out of Range: What to Do - Sam Health — `https://www.sanolabs.eu/en/blog/apple-watch-vitals-out-of-range-what-to-do`
   - View your sleep score on Apple Watch — `https://support.apple.com/en-is/guide/watch/apded441a669/watchos`
   - Snore Intensity - AutoSleep — `https://autosleepapp.tantsissa.com/today/snore-intensity`
   - Today - AutoSleep — `https://autosleepapp.tantsissa.com/today`
   - Readiness - AutoSleep — `https://autosleepapp.tantsissa.com/today/readiness`
48. 避坑清单 第 1 项
   - 【Swift/watchOS/iOS】HealthKitで睡眠分析(SleepAnalysis)を行う — `https://appdev-room.com/swift-healthkit-sleep`
   - Health & Fitness | Apple Developer Forums — `https://developer.apple.com/forums/topics/app-and-system-services/app-and-system-services-health-and-fitness?sortBy=boosts&sortOrder=desc&open-dropdown=true`
   - HealthKit data inaccessible in background - Stack Overflow — `https://stackoverflow.com/questions/30361033/healthkit-data-inaccessible-in-background`
   - NSInvalidArgumentException when retrieving health data · Issue — `https://github.com/agencyenterprise/react-native-health/issues/110`
   - Configure - AutoSleep — `https://autosleepapp.tantsissa.com/settings/configure`
49. 避坑清单 第 2 项
   - HKCategoryValueSleepAnalysis | Apple Developer Documentation — `https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis`
   - How to differentiate sources with HealthKit sleep query — `https://stackoverflow.com/questions/61686752/how-to-differentiate-sources-with-healthkit-sleep-query`
   - How can I get non-overlapping sleep samples from HealthKit in Swift? — `https://stackoverflow.com/questions/76314275/how-can-i-get-non-overlapping-sleep-samples-from-healthkit-in-swift`
50. 避坑清单 第 3 项
   - Quick Start Guide - AutoSleep — `https://autosleepapp.tantsissa.com/user-guide/quick-guide`
   - iOS get heart rate from Apple Watch in near real time - Stack Overflow — `https://stackoverflow.com/questions/35039742/ios-get-heart-rate-from-apple-watch-in-near-real-time`
   - Apple Watch Vitals Out of Range: What to Do - Sam Health — `https://www.sanolabs.eu/en/blog/apple-watch-vitals-out-of-range-what-to-do`
   - How sleep features differ on the current Series, Ultra and SE — `https://medisense-inc.co.jp/en/column-en/apple-watch-sleep-features-by-model-en/`
51. 避坑清单 第 4 项
   - Five-Second Heart Rate: What Changes for HealthKit Apps — `https://blakecrosley.com/blog/five-second-heart-rate-healthkit`
   - HRV: Apple Watch SDNN vs Health Connect RMSSD · AIFitnessAPI — `https://aifitnessapi.com/blog/hrv-sdnn-vs-rmssd`
   - Apple Watch HRV, Explained: Why It Doesn't Match WHOOP, Oura — `https://open-vital.com/blog/apple-watch-hrv-explained-sdnn-vs-rmssd`
   - HKHeartbeatSeriesQueryDescriptor — `https://developer.apple.com/documentation/healthkit/hkheartbeatseriesquerydescriptor`
52. 避坑清单 第 5 项
   - Using Apple Watch to measure heart rate, calorimetry, and activity — `https://www.apple.com/health/pdf/Heart_Rate_Calorimetry_Activity_on_Apple_Watch_November_2024.pdf`
   - Five-Second Heart Rate: What Changes for HealthKit Apps — `https://blakecrosley.com/blog/five-second-heart-rate-healthkit`
   - Fully support the increased HR & HRV data from Apple Watch — `https://feedback.bevel.health/feature-requests/p/fully-support-the-increased-hr-hrv-data-from-apple-watch-series-12-and-ultra-4`
53. 避坑清单 第 6 项
   - Apple Watch Vitals Out of Range: What to Do - Sam Health — `https://www.sanolabs.eu/en/blog/apple-watch-vitals-out-of-range-what-to-do`
   - How sleep features differ on the current Series, Ultra and SE — `https://medisense-inc.co.jp/en/column-en/apple-watch-sleep-features-by-model-en/`
   - Wrist Temperature | FITIV Pulse — `https://www.fitiv.com/glossary/wrist-temperature`
   - Whats New - AutoSleep — `https://autosleepapp.tantsissa.com/faq/whats-new`
   - Estimating Breathing Disturbances and Sleep Apnea Risk ... - Apple — `https://www.apple.com/health/pdf/sleep-apnea/Sleep_Apnea_Notifications_on_Apple_Watch_September_2024.pdf`
54. 避坑清单 第 7 项
   - Apple Watch Wrist Temperature: What the Numbers Mean — `https://www.sanolabs.eu/en/blog/apple-watch-wrist-temperature`
55. 避坑清单 第 8 项
   - [iOS] サウンド再生時のバックグラウンド音声のコントロール方法 — `https://qiita.com/yoshitaka/items/3a95e96fd83d445b79c8`
   - iOSアプリ開発 入門 (6) - AVAudioSession｜npaka - note — `https://note.com/npaka/n/nfaf451311d56`
   - How It Works - AutoSnore — `https://autosnore.tantsissa.com/how-it-works`
   - AVAudioSession | Apple Developer Documentation — `https://developer.apple.com/jp/documentation/avfaudio/avaudiosession`
   - ios - AVAudioSession - recording audio in the background gets — `https://stackoverflow.com/questions/33523299/avaudiosession-recording-audio-in-the-background-gets-interrupted-by-voip`
