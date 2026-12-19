import SwiftUI

/// Symbol search attached to the code field in the plan/watch forms.
///
/// Typing a Chinese name ("茅台") or a partial contract ("rb2701") lists real
/// symbols from the server, and picking one fills code + name + market in one
/// tap. Everything here is optional: if the search endpoint is down the view
/// simply shows nothing and the user keeps typing by hand.
struct SymbolSearchField: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @Binding var symbol: String
    @Binding var name: String
    @Binding var market: String

    @State private var hits: [SymbolHit] = []
    @State private var searchTask: DispatchWorkItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FormField("代码", placeholder: "600519 / rb2701 / 00700", text: $symbol, multiline: false)
                .onChange(of: symbol) { newValue in
                    scheduleSearch(newValue)
                }

            if !hits.isEmpty {
                VStack(spacing: 0) {
                    ForEach(hits.prefix(6)) { hit in
                        Button(action: {
                            apply(hit)
                        }) {
                            HStack(spacing: 8) {
                                Text(hit.symbol)
                                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                                    .foregroundColor(theme.ink)
                                Text(hit.name)
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.ink2)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(hit.venueLabel)
                                    .font(.system(size: 10))
                                    .foregroundColor(theme.ink3)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PlainButtonStyle())
                        if hit.id != hits.prefix(6).last?.id {
                            Hairline()
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.ground)
                )
            }
        }
    }

    /// 250ms debounce: a search per keystroke would hammer the feed and make the
    /// list flicker under the user's finger.
    private func scheduleSearch(_ keyword: String) {
        searchTask?.cancel()
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 1 {
            hits = []
            return
        }
        let task = DispatchWorkItem {
            Task {
                do {
                    let found = try await session.api.searchSymbols(trimmed)
                    await MainActor.run {
                        // Ignore a stale response that lost the race.
                        if symbol.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed {
                            hits = found
                        }
                    }
                } catch {
                    await MainActor.run {
                        hits = []
                    }
                }
            }
        }
        searchTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: task)
    }

    private func apply(_ hit: SymbolHit) {
        symbol = hit.symbol
        if !hit.name.isEmpty {
            name = hit.name
        }
        if Market(rawValue: hit.market) != nil {
            market = hit.market
        }
        hits = []
    }
}
