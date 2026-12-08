import SwiftUI

/// 期号控制栏（对应 Android `IssueSelectorBar`）：上一期 / 期号选择 / 下一期 / 联网同步。
struct IssueSelectorBar: View {
    let currentIssue: String
    let allIssues: [String]
    let hasPrev: Bool
    let hasNext: Bool
    let isSyncing: Bool
    let onPrevClick: () -> Void
    let onNextClick: () -> Void
    let onIssueSelect: (String) -> Void
    let onSyncClick: () -> Void

    @State private var showSheet = false
    @State private var filterText = ""

    private var filteredIssues: [String] {
        if filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return allIssues }
        return allIssues.filter { $0.contains(filterText) }
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onPrevClick) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(hasPrev ? AppColor.redPrimary : Color(hex: 0xCBD5E1))
                    .frame(width: 36, height: 36)
            }
            .disabled(!hasPrev)
            .accessibilityLabel("上一期")

            Spacer(minLength: 0)

            Button {
                showSheet = true
            } label: {
                HStack(spacing: 4) {
                    Text("第 \(currentIssue) 期")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(AppColor.redDark)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppColor.redDark)
                        .frame(width: 18, height: 18)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(hex: 0xFEF2F2))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Spacer(minLength: 0)

            Button(action: onNextClick) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(hasNext ? AppColor.redPrimary : Color(hex: 0xCBD5E1))
                    .frame(width: 36, height: 36)
            }
            .disabled(!hasNext)
            .accessibilityLabel("下一期")

            Button(action: onSyncClick) {
                if isSyncing {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(AppColor.redPrimary)
                        .frame(width: 18, height: 18)
                        .frame(width: 36, height: 36)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(AppColor.textSecondary)
                        .frame(width: 36, height: 36)
                }
            }
            .disabled(isSyncing)
            .accessibilityLabel("同步最新")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .sheet(isPresented: $showSheet) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 8) {
                    Text("快速跳转期号")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)
                    TextField("输入期号过滤 (如 2024...)", text: $filterText)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .keyboardType(.numbersAndPunctuation)
                    List(filteredIssues, id: \.self) { issue in
                        let isSelected = issue == currentIssue
                        Button {
                            onIssueSelect(issue)
                            showSheet = false
                        } label: {
                            HStack {
                                Text("第 \(issue) 期")
                                    .font(.system(size: 15, weight: isSelected ? .bold : .regular))
                                    .foregroundColor(isSelected ? AppColor.redPrimary : AppColor.textPrimary)
                                Spacer()
                                if isSelected {
                                    Text("当前选择")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(AppColor.redPrimary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(isSelected ? Color(hex: 0xFEF2F2) : Color.clear)
                    }
                    .listStyle(.plain)
                    .frame(height: 350)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { showSheet = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}
