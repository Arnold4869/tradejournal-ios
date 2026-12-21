import SwiftUI

/// 2.1.0 账目摘要：直角平铺的账户对账单，不用卡片。
/// 顶部是总资产大字，下面两行三列的指标带，列之间用竖线；
/// 底部是口径说明。持仓页和概览页共用同一块，数字口径完全一致。
struct TJAccountStatement: View {
    @Environment(\.theme) private var theme
    var account: Account
    var actionTitle: String
    var onAction: () -> Void

    var body: some View {
        if account.initialCapital <= 0 {
            emptyBody
        } else {
            loadedBody
        }
    }

    private var emptyBody: some View {
        return TJSpan(topRule: true, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.sm) {
                Text("还没填账户本金")
                    .font(TJType.headline())
                    .foregroundColor(theme.ink)
                Text("填了才能算余额、收益率和每只标的的占比。")
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: {
                    Haptics.tap()
                    onAction()
                }) {
                    Text(actionTitle)
                }
                .buttonStyle(TJSecondaryButtonStyle())
                .padding(.top, TJSpace.xs)
            }
            .padding(.horizontal, 0)
        }
    }

    private var loadedBody: some View {
        return VStack(spacing: 0) {
            TJSpan(padding: TJSpace.page, topRule: true) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                        Text("总资产")
                            .font(TJType.label())
                            .tracking(0.5)
                            .foregroundColor(theme.ink3)
                        Spacer(minLength: 4)
                        Button(action: {
                            Haptics.tap()
                            onAction()
                        }) {
                            Text(actionTitle)
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.accent)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    HStack(alignment: .bottom, spacing: TJSpace.md) {
                        TJNum(TJFormat.money(account.totalAssets), size: 28, weight: .bold,
                              color: theme.ink)
                        if let dayPnL = account.dayPnL, dayPnL.isFinite {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("今日")
                                    .font(TJType.label())
                                    .foregroundColor(theme.ink3)
                                TJNum(TJFormat.signedMoney(dayPnL), size: 12, weight: .medium,
                                      color: theme.pnlColor(dayPnL))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    if let pct = account.pnlPct, pct.isFinite {
                        Text("总收益率 \(TJFormat.signedPct(pct))")
                            .font(TJType.number(11, weight: .medium))
                            .foregroundColor(theme.pnlColor(pct))
                    }
                }
            }

            metricRow(
                ("持仓市值", TJFormat.money(account.marketValue), theme.ink),
                ("可用余额", TJFormat.money(account.cash), theme.ink),
                ("总盈亏", TJFormat.signedMoney(account.totalPnL), theme.pnlColor(account.totalPnL))
            )

            metricRow(
                ("本金", TJFormat.money(account.initialCapital), theme.ink2),
                ("已实现", TJFormat.signedMoney(account.realized), theme.pnlColor(account.realized)),
                ("浮动盈亏", TJFormat.signedMoney(account.unrealized), theme.pnlColor(account.unrealized))
            )

            if account.pricesMissing > 0 || !account.quoteNote.isEmpty {
                TJSpan(padding: TJSpace.md, bottomRule: true) {
                    Text(account.pricesMissing > 0
                         ? "\(account.pricesMissing) 只无行情，未计入市值"
                         : account.quoteNote)
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Rectangle()
                    .fill(theme.divider)
                    .frame(height: 1)
            }
        }
    }

    private func metricRow(_ a: (String, String, Color),
                           _ b: (String, String, Color),
                           _ c: (String, String, Color)) -> some View {
        return HStack(spacing: 0) {
            metric(a)
            Rectangle().fill(theme.divider).frame(width: 1, height: 30)
            metric(b)
            Rectangle().fill(theme.divider).frame(width: 1, height: 30)
            metric(c)
        }
        .background(theme.card)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.divider).frame(height: 1)
        }
    }

    private func metric(_ item: (String, String, Color)) -> some View {
        return VStack(alignment: .leading, spacing: 2) {
            Text(item.0)
                .font(TJType.label())
                .tracking(0.4)
                .foregroundColor(theme.ink3)
                .lineLimit(1)
            TJNum(item.1, size: 13, weight: .semibold, color: item.2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, TJSpace.md)
        .padding(.vertical, 8)
    }
}
