import Foundation
import SwiftUI

/// 「这条数据是缓存的」这件事要能被界面看见。
///
/// 单独做一个 ObservableObject 而不是塞进每个视图的 `@State`：缓存命中发生在
/// APIClient 里，那个类型不认识任何界面；而「当前屏幕上有多少内容其实是旧
/// 数据」是一个全局事实——服务器连不上时，每个页面都该同时说出这句话。
///
/// 只在命中缓存时置位，任何一次成功的实时请求都会把它清掉。所以它表达的
/// 永远是「此刻屏幕上的东西来自 X 时间的缓存」，而不是「今天曾经离过线」。
final class OfflineStatus: ObservableObject {
    static let shared = OfflineStatus()

    struct Hit: Equatable {
        /// 命中的接口路径（不含 host），只用于自检与日志，界面不展示。
        var path: String
        /// 这份缓存是什么时候从服务器取到的。
        var fetchedAt: Date
    }

    @Published private(set) var hit: Hit?

    private init() {}

    /// 命中缓存。在后台线程被调用，必须跳回主线程改 @Published。
    func record(path: String, fetchedAt: Date) {
        let next = Hit(path: path, fetchedAt: fetchedAt)
        if Thread.isMainThread {
            hit = next
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.hit = next
            }
        }
    }

    /// 有一次实时请求成功了：屏幕上的数据重新变成新的。
    func clear() {
        if Thread.isMainThread {
            if hit != nil { hit = nil }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.hit != nil else { return }
                self.hit = nil
            }
        }
    }

    /// 顶部那条提示的文案。时间必须带上：不带时间的「离线模式」会让人
    /// 以为这是最新的行情。
    var message: String? {
        guard let hit = hit else { return nil }
        return "服务器连不上，显示 \(CacheStamp.text(hit.fetchedAt)) 的本地缓存"
    }
}

/// 页面顶部那条离线条。挂在根视图上，任何页面命中缓存都能立刻看到。
struct OfflineBanner: View {
    @Environment(\.theme) private var theme
    @ObservedObject var status: OfflineStatus

    /// 没有缓存命中时整条不出现。`View.body` 本身已经是隐式的
    /// `@ViewBuilder`，单个 `if` 会推断成 `Optional<Content>`；
    /// 这里仍显式标注，是为了让「这里可能什么都不渲染」是写出来的意图，
    /// 而不是读代码的人要去回忆协议定义。
    @ViewBuilder
    var body: some View {
        if let message = status.message {
            HStack(spacing: TJSpace.sm) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 11, weight: .medium))
                Text(message)
                    .font(TJType.caption())
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundColor(theme.ink2)
            .padding(.horizontal, TJSpace.md)
            .padding(.vertical, TJSpace.sm)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                    .fill(theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                    .stroke(theme.divider, lineWidth: 0.5)
            )
            .padding(.horizontal, TJSpace.page)
            .padding(.top, TJSpace.sm)
            .transition(.opacity)
        }
    }
}
