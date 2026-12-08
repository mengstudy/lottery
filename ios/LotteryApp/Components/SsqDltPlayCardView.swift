import SwiftUI
import LotteryCore
import LotteryState

/// 双色球 / 大乐透 复式、胆拖与大乐透追加投注选号卡片（对应 Android `SsqDltPlayCard`）。
struct SsqDltPlayCardView: View {
    let lotteryType: LotteryType
    @ObservedObject var adapter: LotteryViewModelAdapter

    @State private var isDanTuo = false
    @State private var isAddition = false
    @State private var pickingRedDan = true
    @State private var pickingBlueDan = false

    @State private var redDans: Set<Int> = []
    @State private var redTuos: Set<Int> = []
    @State private var blueDans: Set<Int> = []
    @State private var blueTuos: Set<Int> = []

    // MARK: - 派生数据

    private var maxRedDan: Int { lotteryType == .SSQ ? 5 : 4 }
    private var maxBlueDan: Int { lotteryType == .DLT ? 1 : 0 }

    private var activeRedDans: [Int] { isDanTuo ? redDans.sorted() : [] }
    private var activeBlueDans: [Int] { (isDanTuo && maxBlueDan > 0) ? blueDans.sorted() : [] }
    private var sortedRedTuos: [Int] { redTuos.sorted() }
    private var sortedBlueTuos: [Int] { blueTuos.sorted() }

    private var betCount: Int64 {
        PredictionRules.countBets(
            type: lotteryType,
            redDans: activeRedDans,
            redTuos: sortedRedTuos,
            blueDans: activeBlueDans,
            blueTuos: sortedBlueTuos
        )
    }

    private var unitCost: Int64 { (lotteryType == .DLT && isAddition) ? 3 : 2 }

    private var redTitle: String {
        isDanTuo
            ? "前区红球（红胆 \(redDans.count)/\(maxRedDan)，红拖 \(redTuos.count)）"
            : "前区红球（已选 \(redTuos.count) 个）"
    }

    private var blueTitle: String {
        (isDanTuo && maxBlueDan > 0)
            ? "后区蓝球（蓝胆 \(blueDans.count)/\(maxBlueDan)，蓝拖 \(blueTuos.count)）"
            : "后区蓝球（已选 \(blueTuos.count) 个）"
    }

    private var ruleHint: String {
        if lotteryType == .SSQ && isDanTuo {
            return "双色球胆拖规则：红胆 1~5 个，红拖 ≥ 2 个且胆+拖 ≥ 7 个，蓝球 ≥ 1 个"
        }
        if lotteryType == .SSQ {
            return "双色球复式规则：红球 ≥ 6 个、蓝球 ≥ 1 个，且红+蓝 > 7 个"
        }
        if isDanTuo {
            return "大乐透胆拖规则：前区 1~4 胆+拖 ≥ 6（若设后区胆 1 个则后区拖 ≥ 2 个）"
        }
        return "大乐透复式规则：前区 ≥ 5 个、后区 ≥ 2 个（支持勾选追加 +1元/注）"
    }

    // MARK: - Body

    @ViewBuilder var body: some View {
        if lotteryType == .SSQ || lotteryType == .DLT {
            cardBody
                .onChange(of: lotteryType) { _ in resetSelections() }
        }
    }

    private var cardBody: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text("\(lotteryType.title) · 复式 / 胆拖选号台")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)
                    Spacer(minLength: 0)
                    if betCount > 0 {
                        Text("\(betCount) 注 · \(betCount * unitCost) 元")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(AppColor.redPrimary)
                    }
                }

                Spacer().frame(height: 8)

                // 玩法模式切换：复式 vs 胆拖 + 大乐透追加
                HStack(alignment: .center, spacing: 8) {
                    modeChip("复式投注", !isDanTuo) { isDanTuo = false }
                    modeChip("胆拖投注", isDanTuo) { isDanTuo = true }
                    if lotteryType == .DLT {
                        Spacer(minLength: 0)
                        HStack(alignment: .center, spacing: 4) {
                            additionCheckbox
                            Text("追加(+1元)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(isAddition ? AppColor.redPrimary : AppColor.textSecondary)
                        }
                        .padding(.trailing, 4)
                        .contentShape(Rectangle())
                        .onTapGesture { isAddition.toggle() }
                    }
                }

                Spacer().frame(height: 10)

                // 红球选区标题与胆/拖切换
                HStack(alignment: .center) {
                    Text(redTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppColor.textPrimary)
                    Spacer(minLength: 0)
                    if isDanTuo {
                        HStack(spacing: 6) {
                            modeChip("选红胆", pickingRedDan) { pickingRedDan = true }
                            modeChip("选红拖", !pickingRedDan) { pickingRedDan = false }
                        }
                    }
                }

                Spacer().frame(height: 6)

                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(Array((1...lotteryType.maxRedNumber).enumerated()), id: \.offset) { item in
                        redBallCell(item.element)
                    }
                }

                Spacer().frame(height: 10)

                // 蓝球选区标题与大乐透后区胆/拖切换
                HStack(alignment: .center) {
                    Text(blueTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppColor.textPrimary)
                    Spacer(minLength: 0)
                    if isDanTuo && maxBlueDan > 0 {
                        HStack(spacing: 6) {
                            modeChip("选蓝胆", pickingBlueDan) { pickingBlueDan = true }
                            modeChip("选蓝拖", !pickingBlueDan) { pickingBlueDan = false }
                        }
                    }
                }

                Spacer().frame(height: 6)

                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(Array((1...lotteryType.maxBlueNumber).enumerated()), id: \.offset) { item in
                        blueBallCell(item.element)
                    }
                }

                Spacer().frame(height: 10)

                Text(ruleHint)
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)

                Spacer().frame(height: 10)

                GeometryReader { geo in
                    HStack(spacing: 8) {
                        outlinedButton(title: "清空重选", fontSize: 13, weight: .regular) { resetSelections() }
                            .frame(width: (geo.size.width - 8) / 3)
                        filledButton(title: "保存至预测记录", fontSize: 13, weight: .bold) { saveSelection() }
                            .frame(width: (geo.size.width - 8) / 3 * 2)
                    }
                }
                .frame(height: 40)
            }
        }
    }

    // MARK: - 单元格

    private func redBallCell(_ num: Int) -> some View {
        let inDan = isDanTuo && redDans.contains(num)
        let inTuo = redTuos.contains(num)
        let background = inDan ? Color(hex: 0xD97706) : (inTuo ? AppColor.redPrimary : Color(hex: 0xF1F5F9))
        let textColor = (inDan || inTuo) ? Color.white : AppColor.textPrimary
        return Text(inDan ? "\(num)胆" : NumberFormat.two(num))
            .font(.system(size: inDan ? 10 : 11, weight: .bold))
            .foregroundColor(textColor)
            .frame(width: 30, height: 30)
            .background(background)
            .clipShape(Circle())
            .contentShape(Circle())
            .onTapGesture { toggleRed(num) }
    }

    private func blueBallCell(_ num: Int) -> some View {
        let inDan = isDanTuo && maxBlueDan > 0 && blueDans.contains(num)
        let inTuo = blueTuos.contains(num)
        let background = inDan ? Color(hex: 0x7C3AED) : (inTuo ? AppColor.bluePrimary : Color(hex: 0xF1F5F9))
        let textColor = (inDan || inTuo) ? Color.white : AppColor.textPrimary
        return Text(inDan ? "\(num)胆" : NumberFormat.two(num))
            .font(.system(size: inDan ? 10 : 11, weight: .bold))
            .foregroundColor(textColor)
            .frame(width: 30, height: 30)
            .background(background)
            .clipShape(Circle())
            .contentShape(Circle())
            .onTapGesture { toggleBlue(num) }
    }

    private var additionCheckbox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(isAddition ? AppColor.redPrimary : Color.clear)
                .frame(width: 18, height: 18)
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .strokeBorder(isAddition ? AppColor.redPrimary : AppColor.border, lineWidth: 2)
                )
            if isAddition {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: 18, height: 18)
    }

    // MARK: - 通用控件

    private func modeChip(_ label: String, _ selected: Bool, action: @escaping () -> Void) -> some View {
        Text(label)
            .font(.system(size: 12, weight: selected ? .bold : .medium))
            .foregroundColor(selected ? Color.white : AppColor.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selected ? AppColor.bluePrimary : Color(hex: 0xF1F5F9))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? AppColor.bluePrimary : Color(hex: 0xE2E8F0), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    private func filledButton(
        title: String,
        fontSize: CGFloat,
        weight: Font.Weight,
        action: @escaping () -> Void
    ) -> some View {
        Text(title)
            .font(.system(size: fontSize, weight: weight))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(AppColor.redPrimary)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    private func outlinedButton(
        title: String,
        fontSize: CGFloat,
        weight: Font.Weight,
        action: @escaping () -> Void
    ) -> some View {
        Text(title)
            .font(.system(size: fontSize, weight: weight))
            .foregroundColor(AppColor.redPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppColor.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    // MARK: - 交互

    private func resetSelections() {
        redDans = []
        redTuos = []
        blueDans = []
        blueTuos = []
    }

    private func toggleRed(_ num: Int) {
        if !isDanTuo {
            if redTuos.contains(num) { redTuos.remove(num) } else { redTuos.insert(num) }
        } else if pickingRedDan {
            if redDans.contains(num) {
                redDans.remove(num)
            } else if redDans.count < maxRedDan {
                redDans.insert(num)
                redTuos.remove(num)
            }
        } else {
            if redTuos.contains(num) {
                redTuos.remove(num)
            } else {
                redTuos.insert(num)
                redDans.remove(num)
            }
        }
    }

    private func toggleBlue(_ num: Int) {
        if !isDanTuo || maxBlueDan == 0 {
            if blueTuos.contains(num) { blueTuos.remove(num) } else { blueTuos.insert(num) }
        } else if pickingBlueDan {
            if blueDans.contains(num) {
                blueDans.remove(num)
            } else if blueDans.count < maxBlueDan {
                blueDans.insert(num)
                blueTuos.remove(num)
            }
        } else {
            if blueTuos.contains(num) {
                blueTuos.remove(num)
            } else {
                blueTuos.insert(num)
                blueDans.remove(num)
            }
        }
    }

    private func saveSelection() {
        let kind: PredictionKind = isDanTuo ? .DAN_TUO : (betCount > 1 ? .COMPOUND : .SINGLE)
        var strategy = isDanTuo ? "自选胆拖" : (betCount > 1 ? "自选复式" : "自选单式")
        if lotteryType == .DLT && isAddition { strategy += "·追加" }
        let reds = sortedRedTuos
        let blues = sortedBlueTuos
        let redDanBalls = activeRedDans
        let blueDanBalls = activeBlueDans
        let addition = lotteryType == .DLT && isAddition
        adapter.send { vm in
            await vm.savePredictionRecord(
                redBalls: reds,
                blueBalls: blues,
                strategy: strategy,
                kind: kind,
                blueSource: .PROVIDED,
                redDanBalls: redDanBalls,
                blueDanBalls: blueDanBalls,
                isDltAddition: addition
            )
        }
    }
}
