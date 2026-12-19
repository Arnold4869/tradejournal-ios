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
    /// True while `apply` is writing the picked hit back into the bound fields.
    /// Without it the code field's onChange fires a fresh search for the code we
    /// just filled in, and the list the user picked from pops back up.
    @State private var applyingHit = false
    /// "搜索中…" / "没有匹配" only while the user is actually typing, so the
    /// field does not look frozen while the request is in flight.
    @State private var searching = false
    @State private var searched = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FormField("代码", placeholder: "600519 / rb2701 / 00700", text: $symbol, multiline: false)
                .onChange(of: symbol) { newValue in
                    if applyingHit { return }
                    scheduleSearch(newValue)
                }

            if searching {
                Text("搜索中…")
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
                    .padding(.leading, 2)
            } else if hits.isEmpty, !searched.isEmpty,
                      symbol.trimmingCharacters(in: .whitespacesAndNewlines) == searched {
                Text("没有匹配「\(searched)」，可以直接手填")
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
                    .padding(.leading, 2)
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
        if trimmed.isEmpty {
            hits = []
            searching = false
            searched = ""
            return
        }
        // Show the spinner immediately rather than after the debounce, so a
        // slow keystroke does not look like a dead field.
        searching = true
        searched = ""
        let task = DispatchWorkItem {
            Task {
                do {
                    let found = try await session.api.searchSymbols(trimmed)
                    await MainActor.run {
                        // Ignore a stale response that lost the race.
                        guard symbol.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }
                        // Tick only on the transition from nothing to hits: once
                        // the list is already on screen, more typing that lands
                        // on the same set must not keep buzzing.
                        let wasEmpty = hits.isEmpty
                        hits = found
                        searching = false
                        searched = trimmed
                        if wasEmpty && !found.isEmpty {
                            Haptics.found()
                        }
                    }
                } catch {
                    await MainActor.run {
                        guard symbol.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }
                        hits = []
                        searching = false
                        searched = trimmed
                    }
                }
            }
        }
        searchTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: task)
    }

    private func apply(_ hit: SymbolHit) {
        Haptics.picked()
        // Suppress the search that the symbol assignment below would trigger.
        applyingHit = true
        symbol = hit.symbol
        if !hit.name.isEmpty {
            name = hit.name
        }
        if Market(rawValue: hit.market) != nil {
            market = hit.market
        }
        hits = []
        searching = false
        searched = ""
        // Release on the next runloop turn: onChange fires after the assignment,
        // so clearing the flag synchronously would let the search through.
        DispatchQueue.main.async { applyingHit = false }
    }
}
