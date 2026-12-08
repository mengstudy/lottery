import SwiftUI
import UIKit
import LotteryCore
import LotteryState

/// 专业复式缩水过滤与旋转矩阵工具卡片（对应 Android `ShrinkFilterCard`）。
struct ShrinkFilterCardView: View {
    let lotteryType: LotteryType
    @ObservedObject var adapter: LotteryViewModelAdapter

    @State private var isFilterExpanded = false
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private var state: LotteryUiState { adapter.state }
    private var selectedBalls: Set<Int> { state.shrinkSelectedBalls }
    private var heartBalls: Set<Int> { state.myHeartBalls }
    private var config: ShrinkFilterConfig { state.shrinkConfig }
    private var isShrinking: Bool { state.isShrinking }
    private var shrinkResult: ShrinkResult? { state.shrinkResult }

    // MARK: - 派生数据

    private var targetMinBalls: Int {
        if lotteryType == .KL8 { return config.kl8PlayType.pickCount }
        if lotteryType.isDigit3Type && config.digit3PlayType == .GROUP_3 { return 2 }
        return lotteryType.redCount
    }

    private var maxAllowedBalls: Int {
        if lotteryType == .KL8 { return 14 }
        if lotteryType.isDigitType { return 10 }
        return 16
    }

    private var randomPickCount: Int {
        switch lotteryType {
        case .SSQ: return 10
        case .DLT: return 9
        case .KL8: return 14
        case .FC3D, .PL3: return 6
        case .PL5: return 7
        }
    }

    private var poolInRange: Bool {
        (targetMinBalls...maxAllowedBalls).contains(selectedBalls.count)
    }

    private var canExecute: Bool {
        !isShrinking && selectedBalls.count >= targetMinBalls && selectedBalls.count <= maxAllowedBalls
    }

    private var kl8PlayTypes: [Kl8PlayType] {
        Kl8PlayType.allCases.filter { $0.pickCount >= 2 }
    }

    private var digit3PlayTypes: [Digit3PlayType] {
        Digit3PlayType.availableFor(lotteryType).filter { $0.usesThreeDigitPool }
    }

    private var previewBets: [[Int]] {
        Array((shrinkResult?.filteredBets ?? []).prefix(15))
    }

    private var oddOptions: [(count: Int, label: String)] {
        [(2, "2奇"), (3, "3奇"), (4, "4奇"), (1, "1奇/5奇")]
    }

    // MARK: - Body

    var body: some View {
        AppCard(padding: 16, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 14) {
                headerRow
                ballPool
                quickButtons
                divider(0.8)

                if lotteryType == .KL8 {
                    kl8PlaySection
                    divider(0.6)
                }

                if lotteryType.isDigit3Type {
                    digit3PlaySection
                    divider(0.6)
                }

                Text("保奖旋转矩阵模式：")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppColor.textPrimary)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(WheelGuaranteeMode.allCases, id: \.rawValue) { mode in
                        wheelModeRow(mode)
                    }
                }

                filterToggleRow

                if isFilterExpanded {
                    filterPanel
                }

                executeButton

                if let result = shrinkResult, !isShrinking {
                    resultSection(result)
                }
            }
        }
        .overlay(alignment: .bottom) { toastView }
        .onDisappear { toastTask?.cancel() }
    }

    // MARK: - 1. 顶部标题

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            ZStack {
                Circle().fill(Color(hex: 0xE0F2FE))
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 20))
                    .foregroundColor(Color(hex: 0x0284C7))
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 0) {
                Text("复式缩水与旋转矩阵")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)
                Text("组合数学保奖 + 和值/奇偶/连号多维过滤")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }

            Spacer(minLength: 0)

            Text("选号底池: \(selectedBalls.count) 码 (建议 \(targetMinBalls)~\(maxAllowedBalls) 码)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(poolInRange ? Color(hex: 0x0284C7) : AppColor.redPrimary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 2. 号码球选择大底面板

    private var ballPool: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(Array(lotteryType.redRange.enumerated()), id: \.offset) { item in
                poolBall(item.element)
            }
        }
    }

    private func poolBall(_ num: Int) -> some View {
        let isSelected = selectedBalls.contains(num)
        let isHeart = heartBalls.contains(num)
        let borderColor = isHeart ? Color(hex: 0xFFD700) : (isSelected ? Color(hex: 0x0284C7) : Color(hex: 0xCBD5E1))
        return Text(NumberFormat.two(num))
            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .frame(width: 30, height: 30)
            .background(isSelected ? Color(hex: 0x0284C7) : Color(hex: 0xF8FAFC))
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(borderColor, lineWidth: isHeart ? 1.5 : 1))
            .contentShape(Circle())
            .onTapGesture { toggleBall(num) }
    }

    // MARK: - 快捷底池操作按钮行

    private var quickButtons: some View {
        GeometryReader { geo in
            HStack(spacing: 8) {
                outlinedButton(title: "清空底池", fontSize: 11, cornerRadius: 8) {
                    adapter.send { await $0.clearShrinkBalls() }
                }
                .frame(width: quickButtonWidth(total: geo.size.width, weight: 1))

                if !heartBalls.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.redPrimary)
                        Text("导入心水(\(heartBalls.count)码)")
                            .font(.system(size: 11))
                            .foregroundColor(AppColor.redPrimary)
                    }
                    .frame(width: quickButtonWidth(total: geo.size.width, weight: 1.3), height: 36)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(AppColor.border, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { adapter.send { await $0.importHeartToShrink() } }
                }

                filledButton(title: "机选大底", fontSize: 11, cornerRadius: 8, color: Color(hex: 0x0284C7)) {
                    let pool = Set(Array(lotteryType.redRange).shuffled().prefix(randomPickCount))
                    adapter.send { await $0.setShrinkBalls(pool) }
                }
                .frame(width: quickButtonWidth(total: geo.size.width, weight: 1))
            }
        }
        .frame(height: 36)
    }

    private func quickButtonWidth(total: CGFloat, weight: CGFloat) -> CGFloat {
        let weights: CGFloat = heartBalls.isEmpty ? 2 : 3.3
        return max((total - 16) * weight / weights, 0)
    }

    // MARK: - 快乐8 / 3D 目标玩法

    private var kl8PlaySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text("快乐8目标玩法 (每注选号数)：")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppColor.textPrimary)
                Spacer(minLength: 0)
                Text("\(config.kl8PlayType.title) (单注选\(config.kl8PlayType.pickCount)码)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(hex: 0x0284C7))
            }

            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(kl8PlayTypes, id: \.rawValue) { play in
                    Text(play.title)
                        .font(.system(size: 11, weight: config.kl8PlayType == play ? .bold : .regular))
                        .foregroundColor(config.kl8PlayType == play ? Color.white : AppColor.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(config.kl8PlayType == play ? Color(hex: 0x0284C7) : Color(hex: 0xF1F5F9))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { updateConfig(config.toolsCopy(kl8PlayType: play)) }
                }
            }
        }
    }

    private var digit3PlaySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text("\(lotteryType.title)目标玩法：")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppColor.textPrimary)
                Spacer(minLength: 0)
                Text(config.digit3PlayType.title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(hex: 0x0284C7))
            }

            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(digit3PlayTypes, id: \.rawValue) { play in
                    Text(play.title)
                        .font(.system(size: 11, weight: config.digit3PlayType == play ? .bold : .regular))
                        .foregroundColor(config.digit3PlayType == play ? Color.white : AppColor.textPrimary)
                        .frame(minWidth: 0)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(config.digit3PlayType == play ? Color(hex: 0x0284C7) : Color(hex: 0xF1F5F9))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { updateConfig(config.toolsCopy(digit3PlayType: play)) }
                }
            }
        }
    }

    // MARK: - 3. 旋转矩阵保奖模式

    private func wheelModeRow(_ mode: WheelGuaranteeMode) -> some View {
        let isSelected = mode == config.wheelMode
        return HStack(alignment: .center, spacing: 8) {
            ZStack {
                Circle()
                    .strokeBorder(isSelected ? Color(hex: 0x0284C7) : AppColor.border, lineWidth: 1.5)
                    .frame(width: 16, height: 16)
                if isSelected {
                    Circle()
                        .fill(Color(hex: 0x0284C7))
                        .frame(width: 8, height: 8)
                }
            }
            .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    Text(mode.title)
                        .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                        .foregroundColor(isSelected ? Color(hex: 0x0284C7) : AppColor.textPrimary)
                    Text("[\(mode.subtitle)]")
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textSecondary)
                }
                Text(mode.desc)
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.textSecondary)
                    .lineSpacing(4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(isSelected ? Color(hex: 0xF0F9FF) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isSelected ? Color(hex: 0x0284C7) : AppColor.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { updateConfig(config.toolsCopy(wheelMode: mode)) }
    }

    // MARK: - 4. 多维条件过滤折叠配置面板

    private var filterToggleRow: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 16))
                .foregroundColor(Color(hex: 0x0284C7))
            Text(isFilterExpanded ? "收起过滤参数设置" : "展开多维形态指标过滤配置 (和值/奇偶/连号/跨度)")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color(hex: 0x0284C7))
            Spacer(minLength: 0)
            Image(systemName: isFilterExpanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 18))
                .foregroundColor(Color(hex: 0x0284C7))
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(hex: 0xF8FAFC))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { isFilterExpanded.toggle() }
    }

    private var filterPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 和值范围过滤
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text("1. 和值范围过滤: \(config.sumMin) ~ \(config.sumMax)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppColor.textPrimary)
                    Spacer(minLength: 0)
                    smallSwitch(isOn: config.enableSumFilter) { value in
                        updateConfig(config.toolsCopy(enableSumFilter: value))
                    }
                }
                if config.enableSumFilter {
                    SumRangeSlider(
                        bounds: 40...180,
                        lower: Double(config.sumMin),
                        upper: Double(config.sumMax)
                    ) { low, high in
                        updateConfig(config.toolsCopy(sumMin: low, sumMax: high))
                    }
                }
            }

            divider(0.5)

            // 奇偶比过滤
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text("2. 奇偶比允许保留 (奇数个数)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppColor.textPrimary)
                    Spacer(minLength: 0)
                    smallSwitch(isOn: config.enableOddEvenFilter) { value in
                        updateConfig(config.toolsCopy(enableOddEvenFilter: value))
                    }
                }
                if config.enableOddEvenFilter {
                    HStack(spacing: 6) {
                        ForEach(Array(oddOptions.enumerated()), id: \.offset) { item in
                            oddChip(item.element)
                        }
                    }
                    .padding(.top, 6)
                }
            }

            divider(0.5)

            // 连号过滤
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("3. 连号组数过滤")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppColor.textPrimary)
                    Text("默认保留无连号(0对)或单组连号(1对)")
                        .font(.system(size: 10))
                        .foregroundColor(AppColor.textSecondary)
                }
                Spacer(minLength: 0)
                smallSwitch(isOn: config.enableConsecutiveFilter) { value in
                    updateConfig(config.toolsCopy(enableConsecutiveFilter: value))
                }
            }

            divider(0.5)

            // 历史一等奖开奖排除
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("4. 排除历史一等奖全同号码")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppColor.textPrimary)
                    Text("排除历史上 2000+ 期曾完全开出过的组合")
                        .font(.system(size: 10))
                        .foregroundColor(AppColor.textSecondary)
                }
                Spacer(minLength: 0)
                smallSwitch(isOn: config.enableExcludeHistory) { value in
                    updateConfig(config.toolsCopy(enableExcludeHistory: value))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(hex: 0xF8FAFC))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }

    private func oddChip(_ option: (count: Int, label: String)) -> some View {
        let isSelected = config.allowedOddCounts.contains(option.count)
        return Text(option.label)
            .font(.system(size: 10))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isSelected ? Color(hex: 0x0284C7) : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isSelected ? Color(hex: 0x0284C7) : AppColor.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                var next = config.allowedOddCounts
                if isSelected { next.remove(option.count) } else { next.insert(option.count) }
                updateConfig(config.toolsCopy(allowedOddCounts: next))
            }
    }

    private func smallSwitch(isOn: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        Toggle("", isOn: Binding(get: { isOn }, set: { onChange($0) }))
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(AppColor.redPrimary)
            .scaleEffect(0.7)
    }

    // MARK: - 5. 开始缩水按钮

    private var executeButton: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            if isShrinking {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .frame(width: 18, height: 18)
                Spacer().frame(width: 8)
                Text("正在进行保奖矩阵与多维组合计算...")
                    .font(.system(size: 13))
                    .foregroundColor(.white)
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 16))
                    .foregroundColor(.white)
                Spacer().frame(width: 6)
                Text("开始旋转矩阵与多维缩水")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(canExecute ? Color(hex: 0x0284C7) : AppColor.textPrimary.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { if canExecute { adapter.send { await $0.runShrinkCalculation() } } }
    }

    // MARK: - 6. 缩水结果展示区域

    private func resultSection(_ result: ShrinkResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let warning = result.warningMessage {
                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(Color(hex: 0xD97706))
                    Text(warning)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: 0x92400E))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(hex: 0xFEF3C7))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("🎉 缩水完成！注数从 \(result.originalTotalBets) 注 降至 \(result.filteredCount) 注")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(AppColor.greenPrimary)
                    Text("投注成本从 \(result.originalCost) 元 精简至 \(result.filteredCost) 元 (耗时 \(result.executionTimeMs)ms)")
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textSecondary)
                }
                Spacer(minLength: 0)
                Text("缩水率 \(NumberFormat.fixed(Double(result.shrinkRatio), fractionDigits: 1))%")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppColor.greenPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if !result.filteredBets.isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.greenPrimary)
                        Text("一键记录全部 (\(previewBets.count)注)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppColor.greenPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(AppColor.border, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        let bets = previewBets
                        adapter.send { await $0.saveAllShrinkBetsToPrediction(bets) }
                    }

                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.redPrimary)
                        Text("复制全部方案")
                            .font(.system(size: 11))
                            .foregroundColor(AppColor.redPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(AppColor.border, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { copyAllBets(result) }
                }

                ForEach(Array(previewBets.enumerated()), id: \.offset) { item in
                    betRow(index: item.offset, bet: item.element)
                }

                if result.filteredCount > 15 {
                    Text("更多 \(result.filteredCount - 15) 注已生成，可点击右上角【复制全部方案】导出")
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(hex: 0xF0FDF4))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(hex: 0xBBF7D0), lineWidth: 1)
        )
    }

    private func betRow(index: Int, bet: [Int]) -> some View {
        HStack(alignment: .center) {
            HStack(alignment: .center, spacing: 6) {
                Text("#\(index + 1)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(AppColor.textSecondary)
                FlowLayout(spacing: 4, lineSpacing: 0) {
                    ForEach(Array(bet.enumerated()), id: \.offset) { item in
                        Text(NumberFormat.two(item.element))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 24, height: 24)
                            .background(AppColor.redPrimary)
                            .clipShape(Circle())
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Text("设为心水")
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.redPrimary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppColor.redLight)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        let balls = Set(bet)
                        adapter.send { await $0.setHeartBalls(balls) }
                    }

                Text("记录预测")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(AppColor.greenPrimary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppColor.greenLight)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        let reds = bet
                        adapter.send { await $0.saveShrinkBetToPrediction(reds) }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    // MARK: - 通用控件

    private func divider(_ thickness: CGFloat) -> some View {
        Rectangle()
            .fill(AppColor.border)
            .frame(maxWidth: .infinity)
            .frame(height: thickness)
    }

    private func filledButton(
        title: String,
        fontSize: CGFloat,
        cornerRadius: CGFloat,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Text(title)
            .font(.system(size: fontSize))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    private func outlinedButton(
        title: String,
        fontSize: CGFloat,
        cornerRadius: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Text(title)
            .font(.system(size: fontSize))
            .foregroundColor(AppColor.redPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 36)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(AppColor.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    // MARK: - 提示条（对应 Android `Toast`）

    @ViewBuilder private var toastView: some View {
        if let toastMessage {
            Text(toastMessage)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .transition(.opacity)
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }

    // MARK: - 交互

    private func updateConfig(_ newConfig: ShrinkFilterConfig) {
        adapter.send { await $0.updateShrinkConfig(newConfig) }
    }

    private func toggleBall(_ num: Int) {
        if !selectedBalls.contains(num) && selectedBalls.count >= maxAllowedBalls {
            showToast("\(lotteryType.title)底池最多选 \(maxAllowedBalls) 码，以防内存溢出")
        } else {
            adapter.send { await $0.toggleShrinkBall(num) }
        }
    }

    private func copyAllBets(_ result: ShrinkResult) {
        let text = result.filteredBets
            .map { bet in bet.map { NumberFormat.two($0) }.joined(separator: " ") }
            .joined(separator: "\n")
        UIPasteboard.general.string = text
        showToast("已复制全部 \(result.filteredCount) 注方案")
    }
}

/// 等价于 Kotlin 的 `ShrinkFilterConfig.copy(...)`：仅替换指定字段。
private extension ShrinkFilterConfig {
    func toolsCopy(
        enableSumFilter: Bool? = nil,
        sumMin: Int? = nil,
        sumMax: Int? = nil,
        enableOddEvenFilter: Bool? = nil,
        allowedOddCounts: Set<Int>? = nil,
        enableConsecutiveFilter: Bool? = nil,
        enableExcludeHistory: Bool? = nil,
        wheelMode: WheelGuaranteeMode? = nil,
        kl8PlayType: Kl8PlayType? = nil,
        digit3PlayType: Digit3PlayType? = nil
    ) -> ShrinkFilterConfig {
        ShrinkFilterConfig(
            enableSumFilter: enableSumFilter ?? self.enableSumFilter,
            sumMin: sumMin ?? self.sumMin,
            sumMax: sumMax ?? self.sumMax,
            enableOddEvenFilter: enableOddEvenFilter ?? self.enableOddEvenFilter,
            allowedOddCounts: allowedOddCounts ?? self.allowedOddCounts,
            enableConsecutiveFilter: enableConsecutiveFilter ?? self.enableConsecutiveFilter,
            allowedConsecutiveCounts: allowedConsecutiveCounts,
            enableSameTailFilter: enableSameTailFilter,
            requireSameTail: requireSameTail,
            enableSpanFilter: enableSpanFilter,
            spanMin: spanMin,
            spanMax: spanMax,
            enableRepeatFilter: enableRepeatFilter,
            allowedRepeatCounts: allowedRepeatCounts,
            enableExcludeHistory: enableExcludeHistory ?? self.enableExcludeHistory,
            wheelMode: wheelMode ?? self.wheelMode,
            kl8PlayType: kl8PlayType ?? self.kl8PlayType,
            digit3PlayType: digit3PlayType ?? self.digit3PlayType
        )
    }
}

/// 和值范围滑块（对应 Material3 `RangeSlider`）。
private struct SumRangeSlider: View {
    let bounds: ClosedRange<Double>
    let lower: Double
    let upper: Double
    let onChange: (Int, Int) -> Void

    @State private var activeThumb: Int?
    @State private var draggingLower: Double?
    @State private var draggingUpper: Double?

    private let thumbSize: CGFloat = 20
    private let trackHeight: CGFloat = 4

    private var shownLower: Double { draggingLower ?? lower }
    private var shownUpper: Double { draggingUpper ?? upper }

    private func position(_ value: Double, width: CGFloat) -> CGFloat {
        let usable = max(width - thumbSize, 1)
        let span = bounds.upperBound - bounds.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat((value - bounds.lowerBound) / span) * usable
    }

    private func value(at x: CGFloat, width: CGFloat) -> Double {
        let usable = max(width - thumbSize, 1)
        let ratio = min(max((x - thumbSize / 2) / usable, 0), 1)
        return bounds.lowerBound + Double(ratio) * (bounds.upperBound - bounds.lowerBound)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(hex: 0xE7E0EC))
                    .frame(height: trackHeight)
                Capsule()
                    .fill(AppColor.redPrimary)
                    .frame(
                        width: max(
                            position(shownUpper, width: geo.size.width) - position(shownLower, width: geo.size.width),
                            0
                        ),
                        height: trackHeight
                    )
                    .offset(x: position(shownLower, width: geo.size.width) + thumbSize / 2)
                Circle()
                    .fill(AppColor.redPrimary)
                    .frame(width: thumbSize, height: thumbSize)
                    .offset(x: position(shownLower, width: geo.size.width))
                Circle()
                    .fill(AppColor.redPrimary)
                    .frame(width: thumbSize, height: thumbSize)
                    .offset(x: position(shownUpper, width: geo.size.width))
            }
            .frame(width: geo.size.width, height: thumbSize)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let width = geo.size.width
                        if activeThumb == nil {
                            let lowerX = position(shownLower, width: width) + thumbSize / 2
                            let upperX = position(shownUpper, width: width) + thumbSize / 2
                            activeThumb = abs(gesture.location.x - lowerX) <= abs(gesture.location.x - upperX) ? 0 : 1
                        }
                        let next = value(at: gesture.location.x, width: width)
                        if activeThumb == 0 {
                            let clamped = min(max(next, bounds.lowerBound), shownUpper)
                            draggingLower = clamped
                            onChange(Int(clamped), Int(shownUpper))
                        } else {
                            let clamped = max(min(next, bounds.upperBound), shownLower)
                            draggingUpper = clamped
                            onChange(Int(shownLower), Int(clamped))
                        }
                    }
                    .onEnded { _ in
                        activeThumb = nil
                        draggingLower = nil
                        draggingUpper = nil
                    }
            )
        }
        .frame(height: thumbSize)
    }
}
