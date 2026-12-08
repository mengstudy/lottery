import SwiftUI
import LotteryCore

/// 遗漏层级分组卡片（对应 Android `MissingLevelCard`）。
struct MissingLevelCardView: View {
    let title: String
    let subtitle: String
    let levels: [MissingGroupLevel]
    var initialExpanded: Bool = true
    var isPrediction: Bool = false
    var heartBalls: Set<Int> = []
    var freqMap: OrderedMap<Int, Int> = OrderedMap<Int, Int>()
    var onBallClick: ((Int) -> Void)? = nil

    @State private var isExpanded: Bool

    init(
        title: String,
        subtitle: String,
        levels: [MissingGroupLevel],
        initialExpanded: Bool = true,
        isPrediction: Bool = false,
        heartBalls: Set<Int> = [],
        freqMap: OrderedMap<Int, Int> = OrderedMap<Int, Int>(),
        onBallClick: ((Int) -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.levels = levels
        self.initialExpanded = initialExpanded
        self.isPrediction = isPrediction
        self.heartBalls = heartBalls
        self.freqMap = freqMap
        self.onBallClick = onBallClick
        _isExpanded = State(initialValue: initialExpanded)
    }

    var body: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                header

                if isExpanded {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(levels.enumerated()), id: \.offset) { _, levelData in
                            SingleLevelRow(
                                levelData: levelData,
                                isPrediction: isPrediction,
                                heartBalls: heartBalls,
                                freqMap: freqMap,
                                onBallClick: onBallClick
                            )
                        }
                    }
                    .padding(.top, 12)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isPrediction ? Color(hex: 0x2563EB) : AppColor.redPrimary)
                        .frame(width: 8, height: 16)
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)
                }
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.leading, 14)
                    .padding(.top, 2)
            }

            Spacer(minLength: 0)

            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(AppColor.textSecondary)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                isExpanded.toggle()
            }
        }
    }
}

/// 单个遗漏层级的号码行
private struct SingleLevelRow: View {
    let levelData: MissingGroupLevel
    let isPrediction: Bool
    let heartBalls: Set<Int>
    let freqMap: OrderedMap<Int, Int>
    let onBallClick: ((Int) -> Void)?

    private var levelDesc: String {
        switch levelData.level {
        case "0": return "0层 (重号)"
        case "1": return "1层 (斜连)"
        case "9+": return "9+ (冷号)"
        default: return "\(levelData.level)层"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(levelDesc)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)
                Text("共 \(levelData.allNumbers.count) 个")
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.textSecondary)
            }
            .frame(width: 72, alignment: .leading)

            if levelData.allNumbers.isEmpty {
                Text("暂无号码")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: 0x94A3B8))
                    .padding(.leading, 8)
                Spacer(minLength: 0)
            } else {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(levelData.allNumbers, id: \.self) { num in
                        LevelBallView(
                            number: num,
                            isHit: !isPrediction && levelData.hitNumbers.contains(num),
                            isHeart: heartBalls.contains(num),
                            freq: freqMap[num] ?? 0,
                            onTap: { onBallClick?(num) }
                        )
                    }
                }
                .padding(.leading, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(hex: 0xF8FAFC))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// 层级内的号码球（命中/心水高亮 + 他人购买频次角标）
private struct LevelBallView: View {
    let number: Int
    let isHit: Bool
    let isHeart: Bool
    let freq: Int
    let onTap: () -> Void

    private var ballBackground: Color {
        (isHeart || isHit) ? AppColor.redPrimary : Color.white
    }

    private var ballTextColor: Color {
        (isHeart || isHit) ? Color.white : Color(hex: 0x334155)
    }

    private var borderColor: Color {
        if isHeart { return Color(hex: 0xFFD700) }
        if isHit { return AppColor.redPrimary }
        return Color(hex: 0xCBD5E1)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Circle()
                .fill(ballBackground)
                .frame(width: 28, height: 28)
                .overlay(
                    Circle().strokeBorder(borderColor, lineWidth: isHeart ? 2 : 1)
                )
                .overlay(
                    Text(NumberFormat.two(number))
                        .font(.system(size: 11, weight: (isHit || isHeart) ? .bold : .medium))
                        .foregroundColor(ballTextColor)
                )

            if freq > 0 {
                // 他人购买频次角标
                Text("x\(freq)")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 0.5)
                    .background(Color(hex: 0x7C3AED))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .offset(x: 6, y: -4)
            }
        }
        .frame(width: 28, height: 28)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }
}
