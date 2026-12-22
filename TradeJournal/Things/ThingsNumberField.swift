import SwiftUI
import UIKit

// MARK: - 数字输入（3.4.0 全项目唯一入口）
//
// 老板原话：「设置里边那个输入部分，现在是点击一下就输入，感觉那个点击部分
// 不好控制……你点修改的时候，出来一个输入框。要符合这个风格的。其他的这些
// 输入修改的地方，也是类似的样子。」
//
// 所以 3.4.0 把「行内原地变 TextField」整个换掉：
//   1. 列表里只显示**只读的数字**，右边一个「修改」；
//   2. 点「修改」弹出一个独立面板（`ThingsNumberPadSheet`）；
//   3. 面板里的数字**按位可点**：每一位是独立的可点区域，点哪一位光标就落在
//      哪一位，再用面板上的数字键替换那一位、⌫ 删掉光标左边一位。
//
// 为什么不用系统 `TextField`：光标定位靠长按放大镜 + 拖拽，13pt 字下老板
// 根本对不准，这是「没法删除编辑」的直接原因。按位点选把「把光标移到十位」
// 变成一次点击，不依赖任何精细手势；`◀ 左移 / 右移 ▶` 是给「左右滑动」
// 那句诉求的键盘版：一次点一位，比滑动手势可靠。

// MARK: - 数值口径

/// 数字面板需要的全部口径。小数位数、单位后缀、上下限、能否为负。
struct ThingsNumberStyle {
    /// 小数位上限。0 = 整数（本金、数量、股数）。
    var fractionDigits: Int
    /// 面板顶部显示的后缀，例如「%」「元」。
    var suffix: String
    /// 允许的最小值。
    var minimum: Double
    /// 允许的最大值，nil = 不限制。
    var maximum: Double?
    /// 是否允许负数（R 倍数会为负，本金/数量不会）。
    var allowsNegative: Bool

    init(fractionDigits: Int, suffix: String, minimum: Double,
         maximum: Double? = nil, allowsNegative: Bool = false) {
        self.fractionDigits = fractionDigits
        self.suffix = suffix
        self.minimum = minimum
        self.maximum = maximum
        self.allowsNegative = allowsNegative
    }

    static let money = ThingsNumberStyle(fractionDigits: 2, suffix: "元", minimum: 0)
    static let integer = ThingsNumberStyle(fractionDigits: 0, suffix: "", minimum: 0)
    static let percent = ThingsNumberStyle(fractionDigits: 2, suffix: "%", minimum: 0, maximum: 100)
    static let price = ThingsNumberStyle(fractionDigits: 4, suffix: "", minimum: 0)
    static let quantity = ThingsNumberStyle(fractionDigits: 4, suffix: "", minimum: 0)
    /// R 倍数：可正可负，两位小数。
    static let rMultiple = ThingsNumberStyle(fractionDigits: 2, suffix: "R", minimum: -100,
                                             maximum: 100, allowsNegative: true)
}

// MARK: - 按位编辑的纯逻辑
//
// 单独抽出来是因为它有真正的边界条件（前导零、小数点、负号、空串）。
// `_out/tc340/numberpad_check.sh` 把它原样抽出来，配 23 条断言用真实
// swiftc 编译运行（当前 23/23 通过）。

enum ThingsDigitEdit {
    /// 输入一个数字字符。光标在末尾时追加，在中间时**替换**该位并右移一格
    /// （和计算器一样：改完十位自然想接着改个位）。
    static func insert(_ digit: String, into text: String, at cursor: Int) -> (String, Int) {
        guard digit.count == 1, "0123456789".contains(digit) else { return (text, cursor) }
        let chars = Array(text)
        let pos = min(max(cursor, 0), chars.count)
        var out = chars
        if pos < out.count {
            // 替换当前位。负号不是一位数字，不能被替换掉。
            if out[pos] == "-" {
                out.insert(Character(digit), at: pos + 1)
                return (String(out), pos + 2)
            }
            out[pos] = Character(digit)
            return (String(out), min(pos + 1, out.count))
        }
        out.append(Character(digit))
        return (String(out), out.count)
    }

    /// 删掉光标**左边**那一位（退格），光标左移。光标在开头时什么都不做。
    /// 负号不会被删掉：它不是一位数字。
    static func backspace(_ text: String, at cursor: Int) -> (String, Int) {
        let chars = Array(text)
        let pos = min(max(cursor, 0), chars.count)
        guard pos > 0 else { return (text, 0) }
        var out = chars
        let removeIndex = pos - 1
        if out[removeIndex] == "-" { return (text, pos) }
        out.remove(at: removeIndex)
        return (String(out), removeIndex)
    }

    /// 把光标移到某一位上（点哪一位就落哪一位）。
    static func moveCursor(_ text: String, to index: Int) -> Int {
        return min(max(index, 0), Array(text).count)
    }

    /// 规范化成可提交的字符串：去掉多余的 0 和孤立的小数点，空串给 nil。
    ///
    /// 不做四舍五入——面板只允许输入 `fractionDigits` 位小数，多输入的小数位
    /// 在 `press` 那一层就被拦掉，这里只处理「1.」这种半成品。
    static func normalized(_ text: String) -> String? {
        var s = text
        if s.isEmpty || s == "-" { return nil }
        while s.hasSuffix(".") { s.removeLast() }
        if s.isEmpty || s == "-" { return nil }
        // 前导零：「007」→「7」，但保留「0.7」。
        if s.count > 1 && s.hasPrefix("0") && !s.hasPrefix("0.") {
            var trimmed = s
            while trimmed.count > 1 && trimmed.hasPrefix("0") && !trimmed.hasPrefix("0.") {
                trimmed.removeFirst()
            }
            s = trimmed
        }
        return s.isEmpty ? nil : s
    }

    /// 小数点后还有几位（用于限制输入位数）。
    static func fractionCount(_ text: String) -> Int {
        guard let dot = text.firstIndex(of: ".") else { return 0 }
        return text.distance(from: text.index(after: dot), to: text.endIndex)
    }

    /// 面板顶部按位高亮的标签：每一位对应一个位置说明。
    ///
    /// 「0.75」→ [个位][.][十分位][百分位]；整数部分按 十/百/千/万 排。
    /// 这是老板要的「清楚移动到不同的位数」的可视化：点哪一位哪一位高亮，
    /// 下面写出它是哪一位。
    static func placeLabel(for index: Int, in text: String) -> String {
        let chars = Array(text)
        guard index >= 0, index < chars.count else { return "" }
        let ch = chars[index]
        if ch == "." { return "小数点" }
        if ch == "-" { return "负号" }
        if let dot = chars.firstIndex(of: "."), index > dot {
            let offset = index - dot
            switch offset {
            case 1: return "十分位"
            case 2: return "百分位"
            case 3: return "千分位"
            case 4: return "万分位"
            default: return "小数第\(offset)位"
            }
        }
        // 整数部分：从右往左数。
        var integerEnd = chars.count
        if let dot = chars.firstIndex(of: ".") { integerEnd = dot }
        let fromRight = integerEnd - 1 - index
        switch fromRight {
        case 0: return "个位"
        case 1: return "十位"
        case 2: return "百位"
        case 3: return "千位"
        case 4: return "万位"
        case 5: return "十万位"
        case 6: return "百万位"
        case 7: return "千万位"
        case 8: return "亿位"
        default: return "第\(fromRight + 1)位"
        }
    }
}

// MARK: - 面板

/// 大号按位编辑面板。白底、蓝主色、无边框、大留白、等宽数字。
///
/// 交互（全部是一次点击，没有精细手势）：
///   1. 点数字上任意一位 → 光标落在那里，该位高亮，下面写出它是哪一位；
///   2. `◀ / ▶` 把光标左右挪一位；
///   3. 数字键替换光标那一位（光标自动右移），`.` 补小数点，`±` 改正负；
///   4. ⌫ 删掉光标左边一位，`清空` 清掉全部；`保存` / `取消` 收尾。
struct ThingsNumberPadSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let title: String
    let style: ThingsNumberStyle
    /// 初始文本（`TJFormat.inputText` 的输出）。
    let initialText: String
    /// 说明文字，例如「本金以服务端账户为准」。
    var caption: String = ""
    let onSave: (Double) -> Void

    @State private var text = ""
    @State private var cursor = 0
    @State private var errorText: String?

    /// 数字键盘：1–9、.、0、⌫。三位一行，和电话键盘一致。
    private let keys: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        [".", "0", "⌫"]
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                ThingsTheme.background.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 0) {
                    readout
                    pad
                    actions
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        Haptics.select()
                        presentationMode.wrappedValue.dismiss()
                    }
                    .foregroundColor(ThingsTheme.accent)
                }
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
        .onAppear {
            text = initialText
            cursor = Array(initialText).count
        }
    }

    // MARK: 读数区

    /// 数字本体：每一位是独立的可点区域。字号 40pt、行高 56pt、字间距 4pt
    /// ——老板说的「字小、不好控制」在这里一次解决。
    private var readout: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !caption.isEmpty {
                Text(caption)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, ThingsMetric.hPad)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    let chars = Array(text)
                    if chars.isEmpty {
                        Text("0")
                            .font(.system(size: 40, weight: .regular).monospacedDigit())
                            .foregroundColor(ThingsTheme.secondary)
                            .frame(minWidth: 24)
                    }
                    ForEach(Array(chars.enumerated()), id: \.offset) { pair in
                        digitCell(index: pair.offset, char: pair.element)
                    }
                    if !style.suffix.isEmpty {
                        Text(style.suffix)
                            .font(.system(size: 22, weight: .regular))
                            .foregroundColor(ThingsTheme.secondary)
                            .padding(.leading, 2)
                    }
                }
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.vertical, 6)
            }

            cursorBar

            HStack(spacing: 8) {
                Text(placeText)
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.accent)
                if let errorText = errorText {
                    Text(errorText)
                        .font(ThingsTheme.tinyFont())
                        .foregroundColor(ThingsTheme.up)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ThingsMetric.hPad)
        }
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    /// 光标左右挪一位。老板要的「左右滑动，移动到不同的位数」。
    private var cursorBar: some View {
        HStack(spacing: 8) {
            cursorButton("◀", label: "光标左移一位") {
                cursor = ThingsDigitEdit.moveCursor(text, to: cursor - 1)
            }
            cursorButton("▶", label: "光标右移一位") {
                cursor = ThingsDigitEdit.moveCursor(text, to: cursor + 1)
            }
            Spacer(minLength: 0)
            if style.allowsNegative {
                Button("正负") {
                    Haptics.select()
                    toggleSign()
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(ThingsTheme.accent)
                .frame(minHeight: 32)
            }
        }
        .padding(.horizontal, ThingsMetric.hPad)
    }

    private func cursorButton(_ glyph: String, label: String, action: @escaping () -> Void) -> some View {
        return Button(action: {
            Haptics.select()
            action()
        }) {
            Text(glyph)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(ThingsTheme.accent)
                .frame(width: 44, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(ThingsTheme.field.opacity(0.6))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var placeText: String {
        let chars = Array(text)
        if chars.isEmpty { return "点数字位或用键盘输入" }
        let index = min(cursor, chars.count - 1)
        let label = ThingsDigitEdit.placeLabel(for: index, in: text)
        if label.isEmpty { return "点数字位或用键盘输入" }
        return "光标：\(label)（第 \(index + 1) 位）"
    }

    /// 可点的一位。必须每位各自 `contentShape` + `onTapGesture`：
    /// 在整串 `Text` 上加手势会连整串一起命中，点哪儿都落在末尾。
    @ViewBuilder
    private func digitCell(index: Int, char: Character) -> some View {
        let active = isActive(index: index)
        let isDigit = "0123456789".contains(char)
        Text(String(char))
            .font(.system(size: 40, weight: .regular).monospacedDigit())
            .foregroundColor(active ? ThingsTheme.accent : (isDigit ? ThingsTheme.title : ThingsTheme.secondary))
            .frame(minWidth: char == "." ? 16 : 26, minHeight: 56)
            .padding(.horizontal, 2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? ThingsTheme.accent.opacity(0.10) : Color.clear)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                Haptics.select()
                cursor = ThingsDigitEdit.moveCursor(text, to: index)
            }
    }

    /// 高亮规则：光标那一位亮；光标在末尾（准备追加）时亮最后一位。
    private func isActive(index: Int) -> Bool {
        let count = Array(text).count
        if count == 0 { return false }
        if cursor >= count { return index == count - 1 }
        return index == cursor
    }

    // MARK: 键盘

    private var pad: some View {
        VStack(spacing: 8) {
            ForEach(0..<keys.count, id: \.self) { rowIndex in
                HStack(spacing: 8) {
                    ForEach(keys[rowIndex], id: \.self) { key in
                        padKey(key)
                    }
                }
            }
        }
        .padding(.horizontal, ThingsMetric.hPad)
        .padding(.top, 8)
    }

    private func padKey(_ key: String) -> some View {
        Button {
            press(key)
        } label: {
            Group {
                if key == "⌫" {
                    Image(systemName: "delete.left")
                        .font(.system(size: 22, weight: .regular))
                } else {
                    Text(key)
                        .font(.system(size: 26, weight: .regular).monospacedDigit())
                }
            }
            .foregroundColor(ThingsTheme.title)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(ThingsTheme.field.opacity(0.6))
            )
        }
        .buttonStyle(.plain)
    }

    private func press(_ key: String) {
        errorText = nil
        if key == "⌫" {
            Haptics.tap()
            let result = ThingsDigitEdit.backspace(text, at: cursor)
            text = result.0
            cursor = result.1
            return
        }
        Haptics.tap()
        if key == "." {
            // 只允许一个小数点；整数口径直接忽略。
            if style.fractionDigits <= 0 { return }
            if text.contains(".") { return }
            if text.isEmpty { text = "0" }
            text += "."
            cursor = Array(text).count
            return
        }
        // 小数位上限：已经填满就不再接受新的一位小数。
        let chars = Array(text)
        if let dot = chars.firstIndex(of: ".") {
            let pos = min(cursor, chars.count)
            if pos > dot && ThingsDigitEdit.fractionCount(text) >= style.fractionDigits {
                return
            }
        }
        let result = ThingsDigitEdit.insert(key, into: text, at: cursor)
        text = result.0
        cursor = result.1
    }

    private func toggleSign() {
        Haptics.tap()
        if text.hasPrefix("-") {
            text.removeFirst()
            cursor = max(cursor - 1, 0)
        } else if !text.isEmpty {
            text = "-" + text
            cursor = cursor + 1
        }
    }

    // MARK: 动作

    private var actions: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                Button("清空") {
                    Haptics.warning()
                    text = ""
                    cursor = 0
                    errorText = nil
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(ThingsTheme.up)

                Spacer(minLength: 8)
            }
            .padding(.horizontal, ThingsMetric.hPad)

            ThingsPrimaryButton(title: "保存") { commit() }
                .padding(.horizontal, ThingsMetric.hPad)
        }
        .padding(.top, 16)
        .padding(.bottom, 20)
    }

    private func commit() {
        guard let normalized = ThingsDigitEdit.normalized(text),
              let value = Double(normalized) else {
            errorText = "请输入一个数字"
            return
        }
        if value < style.minimum {
            errorText = "不能小于 \(TJFormat.num(style.minimum))"
            return
        }
        if let maximum = style.maximum, value > maximum {
            errorText = "不能大于 \(TJFormat.num(maximum))"
            return
        }
        Haptics.success()
        onSave(value)
        presentationMode.wrappedValue.dismiss()
    }
}

// MARK: - 只读行 + 修改入口

/// 列表/表单里的一行「标签 + 只读数值 + 修改」。点「修改」打开数字面板，
/// 不再原地变成 TextField。所有数字输入都走这一行。
struct ThingsNumberRow: View {
    let label: String
    let display: String
    var valueColor: Color = ThingsTheme.text
    var detail: String = ""
    /// 面板标题与口径。nil = 这一行不可编辑（只显示）。
    var editor: Editor?

    struct Editor {
        var title: String
        var style: ThingsNumberStyle
        /// 打开面板时填进面板的初始文本。
        var initialText: String
        var caption: String
        var onSave: (Double) -> Void
    }

    @State private var editing = false

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.text)
                if !detail.isEmpty {
                    Text(detail)
                        .font(ThingsTheme.tinyFont())
                        .foregroundColor(ThingsTheme.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(display)
                .font(ThingsTheme.numberFont(15))
                .foregroundColor(valueColor)
            if editor != nil {
                Button("修改") {
                    Haptics.tap()
                    editing = true
                }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
                    .padding(.leading, 4)
            }
        }
        .frame(minHeight: ThingsMetric.rowHeight)
        .padding(.horizontal, ThingsMetric.hPad)
        .contentShape(Rectangle())
        .sheet(isPresented: $editing) {
            if let editor = editor {
                ThingsNumberPadSheet(title: editor.title,
                                     style: editor.style,
                                     initialText: editor.initialText,
                                     caption: editor.caption,
                                     onSave: editor.onSave)
            }
        }
    }
}

// MARK: - 统一的单行文字输入
//
// 白底、无边框、底部 1pt 细线、16pt 字、留白 12——和数字面板同一套语言。
// 3.3.0 的灰底圆角块已删（它和 3.4.0 的无边框风格冲突，且同名 struct 重复）。

struct ThingsTextFieldRow: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(ThingsTheme.tinyFont())
                .foregroundColor(ThingsTheme.secondary)
            TextField(placeholder, text: $text)
                .font(ThingsTheme.itemFont())
                .foregroundColor(ThingsTheme.title)
                .keyboardType(keyboard)
                .padding(.vertical, 10)
            Rectangle()
                .fill(ThingsTheme.divider)
                .frame(height: 1)
        }
    }
}

// MARK: - 统一的多行文字输入
//
// 文字类（立项理由、复盘教训、策略规则）不做数字面板，但视觉要一致：
// 白底、无边框、只靠一条 1pt 分隔线托住，字号 16，留白 12。

struct ThingsTextArea: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    /// 至少几行高。默认 4 行。
    var minHeight: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(ThingsTheme.tinyFont())
                .foregroundColor(ThingsTheme.secondary)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(ThingsTheme.itemFont())
                        .foregroundColor(ThingsTheme.secondary)
                        .padding(.top, 8)
                        .padding(.leading, 4)
                }
                TextEditor(text: $text)
                    .font(ThingsTheme.itemFont())
                    .foregroundColor(ThingsTheme.title)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: minHeight)
                    .padding(.horizontal, 0)
                    .padding(.vertical, 2)
            }
            Rectangle()
                .fill(ThingsTheme.divider)
                .frame(height: 1)
        }
    }
}
