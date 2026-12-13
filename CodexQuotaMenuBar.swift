import AppKit
import CoreText
import Foundation

// MARK: - Data Models (quota.json v2)

struct CodexWindow: Codable {
    let label: String
    let used_percent: Int
    let remaining_percent: Int
    let window_seconds: Int?
    let reset_at: Int64?
}

struct CodexCredits: Codable {
    let has_credits: Bool?
    let unlimited: Bool?
    let balance: Double?
    let approx_local_messages: [Int]?
}

struct CodexSubscription: Codable {
    let active_start: Int64?
    let active_until: Int64?
    let expires_at: Int64?
    let billing_period: String?
    let will_renew: Bool?
    let is_active: Bool?
    let verified: Bool?
    let source: String?
    let checked_at: Int64?
}

struct CodexSection: Codable {
    let ok: Bool?
    let error: String?
    let updated_at: Int64?
    let last_attempt_at: Int64?
    let email: String?
    let plan_type: String?
    let allowed: Bool?
    let limit_reached: Bool?
    let primary: CodexWindow?
    let secondary: CodexWindow?
    let credits: CodexCredits?
    let reset_credits_available: Int?
    let reset_credits_applicable: Int?
    let subscription: CodexSubscription?
}

struct AgyBucket: Codable {
    let id: String
    let label: String
    let short_label: String
    let group: String?
    let window: String?
    let used_percent: Int
    let remaining_percent: Int
    let reset_at: Int64?
}

struct AntigravitySection: Codable {
    let ok: Bool?
    let error: String?
    let updated_at: Int64?
    let last_attempt_at: Int64?
    let source: String?
    let buckets: [AgyBucket]?
}

struct DailyTokenEntry: Codable {
    let date: String
    let tokens: Int64
}

struct LocalUsageSection: Codable {
    let today_tokens: Int64?
    let last_7d_tokens: Int64?
    let last_30d_tokens: Int64?
    let active_model: String?
    let daily_14d: [DailyTokenEntry]?
}

struct QuotaSnapshot: Codable {
    let version: Int?
    let updated_at: Int64?
    let updated_at_cst: String?
    let codex: CodexSection?
    let antigravity: AntigravitySection?
    let local_usage: LocalUsageSection?
}

struct PrefsModel: Codable {
    var notifications_enabled: Bool
}

// MARK: - Formatting & Color Helpers

private let cstTZ = TimeZone(secondsFromGMT: 8 * 3600)!

func formatCST(_ unix: Int64, fmt: String = "MM-dd HH:mm") -> String {
    let df = DateFormatter()
    df.timeZone = cstTZ
    df.locale = Locale(identifier: "zh_CN")
    df.dateFormat = fmt
    return df.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
}

func formatCountdownLong(to resetAt: Int64, now: TimeInterval = Date().timeIntervalSince1970) -> String {
    let diff = Int(Double(resetAt) - now)
    if diff <= 0 { return "即将重置" }
    let d = diff / 86400
    let h = (diff % 86400) / 3600
    let m = (diff % 3600) / 60
    if d > 0 { return "\(d)天\(h)小时" }
    if h > 0 { return "\(h)小时\(m)分" }
    return "\(max(1, m))分钟"
}

func formatCountdownCompact(to resetAt: Int64, now: TimeInterval = Date().timeIntervalSince1970) -> String {
    let diff = Int(Double(resetAt) - now)
    if diff <= 0 { return "0m" }
    let d = diff / 86400
    let h = (diff % 86400) / 3600
    let m = (diff % 3600) / 60
    if d > 0 { return "\(d)d\(h)h" }
    if h > 0 { return "\(h)h\(m)m" }
    return "\(max(1, m))m"
}

func formatRelativeAge(from ts: Int64, now: TimeInterval = Date().timeIntervalSince1970) -> String {
    let diff = max(0, Int(now - Double(ts)))
    if diff < 45 { return "刚刚" }
    if diff < 3600 { return "\(diff / 60)分钟前" }
    if diff < 86400 { return "\(diff / 3600)小时\((diff % 3600) / 60)分前" }
    return "\(diff / 86400)天前"
}

func formatPlanName(_ raw: String?) -> String {
    guard let p = raw?.lowercased(), !p.isEmpty else { return "Codex" }
    switch p {
    case "prolite": return "Pro Lite"
    case "pro": return "Pro"
    case "plus": return "Plus"
    case "team": return "Team"
    case "enterprise": return "Enterprise"
    default: return p
    }
}

func formatMoney(_ val: Double) -> String {
    let nf = NumberFormatter()
    nf.numberStyle = .decimal
    nf.minimumFractionDigits = 2
    nf.maximumFractionDigits = 2
    return nf.string(from: NSNumber(value: val)) ?? String(format: "%.2f", val)
}

func formatInt(_ val: Int) -> String {
    let nf = NumberFormatter()
    nf.numberStyle = .decimal
    return nf.string(from: NSNumber(value: val)) ?? "\(val)"
}

func formatTokensCN(_ tokens: Int64) -> String {
    if tokens >= 100_000_000 {
        return String(format: "%.2f亿", Double(tokens) / 100_000_000.0)
    } else if tokens >= 10_000 {
        return String(format: "%.1f万", Double(tokens) / 10_000.0)
    } else {
        return "\(tokens)"
    }
}

func quotaColor(remainingPercent: Int?) -> NSColor {
    guard let rem = remainingPercent else { return NSColor.secondaryLabelColor }
    if rem <= 10 { return NSColor(calibratedRed: 0.94, green: 0.27, blue: 0.27, alpha: 1.0) }
    if rem <= 25 { return NSColor(calibratedRed: 0.96, green: 0.56, blue: 0.14, alpha: 1.0) }
    if rem <= 50 { return NSColor(calibratedRed: 0.93, green: 0.72, blue: 0.12, alpha: 1.0) }
    return NSColor(calibratedRed: 0.16, green: 0.76, blue: 0.45, alpha: 1.0)
}

func codexAccentColor() -> NSColor {
    NSColor(calibratedRed: 0.10, green: 0.72, blue: 0.56, alpha: 1.0)
}

func agyAccentColor() -> NSColor {
    NSColor(calibratedRed: 0.35, green: 0.50, blue: 0.98, alpha: 1.0)
}

struct SubscriptionDisplayInfo {
    let summaryText: String        // e.g. "12/22到期 · 剩19天"
    let periodText: String?        // e.g. "本期 11/22–12/22"
    let expireFullText: String     // e.g. "2026-12-22 11:41 北京"
    let remainingText: String      // e.g. "剩余 19 天" / "今日到期" / "已到期"
    let renewText: String?         // e.g. "到期不续费" / "自动续费"
    let color: NSColor
}

func formatSubscriptionInfo(_ sub: CodexSubscription?, now: TimeInterval = Date().timeIntervalSince1970) -> SubscriptionDisplayInfo? {
    guard let sub, let until = sub.active_until, until > 0 else { return nil }
    let untilDouble = Double(until)
    let diff = untilDouble - now
    let days = Int(ceil(diff / 86400.0))

    let mdUntil = formatCST(until, fmt: "M/d")
    let fullUntil = formatCST(until, fmt: "yyyy-MM-dd HH:mm") + " 北京"
    let period: String?
    if let start = sub.active_start, start > 0 {
        period = "本期 \(formatCST(start, fmt: "M/d"))–\(mdUntil)"
    } else {
        period = nil
    }

    let renew: String?
    if let wr = sub.will_renew {
        renew = wr ? "自动续费" : "到期不续费"
    } else {
        renew = nil
    }

    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = cstTZ
    let sameDay = cal.isDate(Date(timeIntervalSince1970: untilDouble), inSameDayAs: Date(timeIntervalSince1970: now))

    let red = NSColor(calibratedRed: 0.94, green: 0.27, blue: 0.27, alpha: 1.0)
    let orange = NSColor(calibratedRed: 0.96, green: 0.56, blue: 0.14, alpha: 1.0)
    let green = NSColor(calibratedRed: 0.16, green: 0.76, blue: 0.45, alpha: 1.0)

    let verified = sub.verified ?? false
    if diff <= 0 || sub.is_active == false {
        return SubscriptionDisplayInfo(
            summaryText: "\(mdUntil) 已到期",
            periodText: period,
            expireFullText: fullUntil,
            remainingText: "已到期",
            renewText: renew,
            color: red
        )
    } else if sameDay || days <= 0 {
        return SubscriptionDisplayInfo(
            summaryText: "今日到期",
            periodText: period,
            expireFullText: fullUntil,
            remainingText: "今日到期",
            renewText: renew,
            color: red
        )
    } else {
        let color = days <= 7 ? orange : green
        let summary = verified ? "\(mdUntil)到期 · 剩\(days)天" : "至 \(mdUntil) · 剩\(days)天"
        return SubscriptionDisplayInfo(
            summaryText: summary,
            periodText: period,
            expireFullText: fullUntil,
            remainingText: "剩余 \(days) 天",
            renewText: renew,
            color: color
        )
    }
}

// MARK: - Preferences Store

final class SettingsStore {
    static let shared = SettingsStore()
    private let ud = UserDefaults.standard
    private let prefsURL: URL

    private let kShowFloating = "CodexQuotaLite.showFloatingBar"
    private let kShowUsed = "CodexQuotaLite.showUsedPercent"
    private let kShowCountdown = "CodexQuotaLite.showFloatingCountdown"
    private let kFloatX = "CodexQuotaLite.floatingX"
    private let kFloatY = "CodexQuotaLite.floatingY"
    private let kHasFloatPos = "CodexQuotaLite.hasFloatingPos"

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        prefsURL = home.appendingPathComponent("Library/Application Support/CodexQuotaLite/prefs.json")
        ud.register(defaults: [
            kShowFloating: true,
            kShowUsed: false,
            kShowCountdown: true,
            kHasFloatPos: false,
        ])
    }

    var showFloatingBar: Bool {
        get { ud.bool(forKey: kShowFloating) }
        set { ud.set(newValue, forKey: kShowFloating) }
    }

    var showUsedPercent: Bool {
        get { ud.bool(forKey: kShowUsed) }
        set { ud.set(newValue, forKey: kShowUsed) }
    }

    var showFloatingCountdown: Bool {
        get { ud.bool(forKey: kShowCountdown) }
        set { ud.set(newValue, forKey: kShowCountdown) }
    }

    var savedFloatingOrigin: NSPoint? {
        get {
            guard ud.bool(forKey: kHasFloatPos) else { return nil }
            return NSPoint(x: ud.double(forKey: kFloatX), y: ud.double(forKey: kFloatY))
        }
        set {
            if let pt = newValue {
                ud.set(true, forKey: kHasFloatPos)
                ud.set(Double(pt.x), forKey: kFloatX)
                ud.set(Double(pt.y), forKey: kFloatY)
            } else {
                ud.set(false, forKey: kHasFloatPos)
            }
        }
    }

    var notificationsEnabled: Bool {
        get {
            guard let data = try? Data(contentsOf: prefsURL),
                  let model = try? JSONDecoder().decode(PrefsModel.self, from: data) else {
                return true
            }
            return model.notifications_enabled
        }
        set {
            let model = PrefsModel(notifications_enabled: newValue)
            if let data = try? JSONEncoder().encode(model) {
                try? FileManager.default.createDirectory(at: prefsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: prefsURL, options: .atomic)
            }
        }
    }
}

// MARK: - CoreGraphics Components (Zero SwiftUI)

final class QuotaProgressBarView: NSView {
    var fraction: CGFloat = 0
    var fillColor: NSColor = .systemGreen
    var barRadius: CGFloat = 4

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: barRadius * 2) }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let r = min(barRadius, b.height / 2)
        let trackPath = NSBezierPath(roundedRect: b, xRadius: r, yRadius: r)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        trackPath.fill()

        let clamped = max(0, min(1, fraction))
        if clamped > 0.005 {
            let w = max(b.height, b.width * clamped)
            let fillRect = NSRect(x: b.minX, y: b.minY, width: min(b.width, w), height: b.height)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: r, yRadius: r)
            fillColor.setFill()
            fillPath.fill()
        }
    }
}

final class CardContainerView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        guard let layer else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer.cornerRadius = 11
        layer.borderWidth = 1
        layer.backgroundColor = isDark
            ? NSColor.white.withAlphaComponent(0.055).cgColor
            : NSColor.black.withAlphaComponent(0.032).cgColor
        layer.borderColor = isDark
            ? NSColor.white.withAlphaComponent(0.095).cgColor
            : NSColor.black.withAlphaComponent(0.075).cgColor
    }
}

final class PillBadgeView: NSView {
    private let label = NSTextField(labelWithString: "")
    private var tint: NSColor

    init(text: String, tint: NSColor) {
        self.tint = tint
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = text
        label.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        label.textColor = tint
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        layer?.cornerRadius = 7
        layer?.backgroundColor = tint.withAlphaComponent(0.15).cgColor
    }
}

final class ColorDotView: NSView {
    private let color: NSColor
    private let diameter: CGFloat

    init(color: NSColor, diameter: CGFloat = 8) {
        self.color = color
        self.diameter = diameter
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: diameter),
            heightAnchor.constraint(equalToConstant: diameter),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(ovalIn: bounds)
        color.setFill()
        p.fill()
    }
}

final class DailyBarChartView: NSView {
    var entries: [DailyTokenEntry] = [] {
        didSet { needsDisplay = true }
    }
    private var hoveredIndex: Int? = nil
    private var tracking: NSTrackingArea?
    var onHoverChange: ((DailyTokenEntry?) -> Void)?

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 52) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard !entries.isEmpty else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let idx = Int(pt.x / (bounds.width / CGFloat(entries.count)))
        let clamped = (idx >= 0 && idx < entries.count) ? idx : nil
        if clamped != hoveredIndex {
            hoveredIndex = clamped
            needsDisplay = true
            onHoverChange?(clamped.map { entries[$0] })
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != nil {
            hoveredIndex = nil
            needsDisplay = true
            onHoverChange?(nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        guard !entries.isEmpty else { return }

        // Subtle baseline
        NSColor.separatorColor.withAlphaComponent(0.35).setFill()
        NSRect(x: b.minX, y: b.minY, width: b.width, height: 1).fill()

        let maxVal = max(1, entries.map { $0.tokens }.max() ?? 1)
        let n = CGFloat(entries.count)
        let gap: CGFloat = 4
        let barW = max(4, (b.width - gap * (n - 1)) / n)
        let maxH = b.height - 6

        for (i, item) in entries.enumerated() {
            let x = b.minX + CGFloat(i) * (barW + gap)
            let ratio = CGFloat(item.tokens) / CGFloat(maxVal)
            let h = item.tokens > 0 ? max(4, maxH * ratio) : 2
            let rect = NSRect(x: x, y: b.minY + 2, width: barW, height: h)
            let path = NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5)
            let isHovered = (hoveredIndex == i)
            let isToday = (i == entries.count - 1)
            let base = codexAccentColor()
            if item.tokens == 0 {
                NSColor.labelColor.withAlphaComponent(0.10).setFill()
            } else if isHovered {
                NSColor.controlAccentColor.setFill()
            } else if isToday {
                base.setFill()
            } else {
                base.withAlphaComponent(0.55).setFill()
            }
            path.fill()
        }
    }
}

// MARK: - Status Bar Graphic Renderer (Exact QuotaFloat Two-Line C / G Style)

private enum QuotaStatusIconRenderer {
    static func iconColor(for remainingPercent: Double) -> NSColor {
        let t = max(0.0, min(1.0, remainingPercent / 100.0))
        let low = NSColor(calibratedRed: 0.90, green: 0.18, blue: 0.20, alpha: 1.0)
        let mid = NSColor(calibratedRed: 0.96, green: 0.66, blue: 0.16, alpha: 1.0)
        let high = NSColor(calibratedRed: 0.18, green: 0.70, blue: 0.36, alpha: 1.0)
        if t < 0.35 {
            return interpolate(from: low, to: mid, progress: t / 0.35)
        } else {
            return interpolate(from: mid, to: high, progress: (t - 0.35) / 0.65)
        }
    }

    private static func interpolate(from c1: NSColor, to c2: NSColor, progress: Double) -> NSColor {
        let p = CGFloat(max(0.0, min(1.0, progress)))
        let a = c1.usingColorSpace(.genericRGB) ?? c1
        let b = c2.usingColorSpace(.genericRGB) ?? c2
        let r = a.redComponent + (b.redComponent - a.redComponent) * p
        let g = a.greenComponent + (b.greenComponent - a.greenComponent) * p
        let bl = a.blueComponent + (b.blueComponent - a.blueComponent) * p
        let al = a.alphaComponent + (b.alphaComponent - a.alphaComponent) * p
        return NSColor(calibratedRed: r, green: g, blue: bl, alpha: al)
    }

    static func gradient(for remainingPercent: Double?) -> NSGradient {
        guard let pct = remainingPercent else {
            return NSGradient(colors: [
                NSColor(calibratedRed: 0.60, green: 0.64, blue: 0.70, alpha: 1.0),
                NSColor(calibratedRed: 0.38, green: 0.42, blue: 0.50, alpha: 1.0),
            ])!
        }
        let base = iconColor(for: pct)
        let top = base.blended(withFraction: 0.35, of: .white) ?? base
        let bottom = base.blended(withFraction: 0.22, of: .black) ?? base
        return NSGradient(colors: [top, base, bottom])!
    }

    static func letterPath(_ letter: String, font: NSFont, in rect: CGRect) -> NSBezierPath? {
        let ctFont = CTFontCreateWithName(font.fontName as CFString, font.pointSize, nil)
        let chars = Array(letter.utf16)
        guard !chars.isEmpty else { return nil }
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        guard CTFontGetGlyphsForCharacters(ctFont, chars, &glyphs, chars.count),
              let cgPath = CTFontCreatePathForGlyph(ctFont, glyphs[0], nil) else {
            return nil
        }
        let path = NSBezierPath(cgPath: cgPath)
        let bounds = path.bounds
        let dx = rect.midX - bounds.midX
        let dy = rect.midY - bounds.midY - 0.5
        let transform = AffineTransform(translationByX: dx, byY: dy)
        path.transform(using: transform)
        return path
    }

    static func drawIcon(letter: String, remainingPercent: Double?, in rect: CGRect) {
        let font = NSFont.systemFont(ofSize: 14.0, weight: .black)
        let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)
        guard let path = letterPath(letter, font: font, in: insetRect) else { return }

        NSColor.black.withAlphaComponent(0.18).setStroke()
        path.lineWidth = 0.8
        path.stroke()

        gradient(for: remainingPercent).draw(in: path, angle: -35.0)
    }
}

private let statusBarParagraphStyle: NSParagraphStyle = {
    let p = NSMutableParagraphStyle()
    p.alignment = .left
    p.lineBreakMode = .byClipping
    p.minimumLineHeight = 9.0
    p.maximumLineHeight = 10.0
    return p
}()

struct StatusBarDisplayModel {
    let codexTopText: String
    let codexBottomText: String
    let codexRemaining: Double?
    let googleTopText: String?
    let googleBottomText: String?
    let googleRemaining: Double?
    let toolTip: String

    var hasGoogle: Bool {
        googleTopText != nil && googleBottomText != nil
    }

    var width: CGFloat {
        hasGoogle ? 128.0 : 64.0
    }
}

func normalizedCodexWindows(from c: CodexSection) -> (session: CodexWindow?, weekly: CodexWindow?) {
    if let p = c.primary, let s = c.secondary {
        let pSec = p.window_seconds ?? 18000
        let sSec = s.window_seconds ?? 604800
        if pSec <= sSec {
            return (p, s)
        } else {
            return (s, p)
        }
    }
    if let p = c.primary {
        let sec = p.window_seconds ?? 0
        if sec >= 86400 || p.label.contains("周") {
            return (nil, p)
        }
        return (p, nil)
    }
    if let s = c.secondary {
        let sec = s.window_seconds ?? 604800
        if sec >= 86400 || s.label.contains("周") {
            return (nil, s)
        }
        return (s, nil)
    }
    return (nil, nil)
}

func buildStatusBarDisplay(snapshot: QuotaSnapshot?, showUsed: Bool, isRefreshing: Bool) -> StatusBarDisplayModel {
    func pctStr(_ w: CodexWindow?) -> String {
        guard let w else { return "--" }
        return "\(showUsed ? w.used_percent : w.remaining_percent)%"
    }
    func agyPctStr(_ b: AgyBucket?) -> String {
        guard let b else { return "--" }
        return "\(showUsed ? b.used_percent : b.remaining_percent)%"
    }

    var codexTop = "5h --"
    var codexBottom = "W --"
    var codexRem: Double? = nil
    var tipLines: [String] = []

    if let c = snapshot?.codex {
        let (sess, week) = normalizedCodexWindows(from: c)
        let prefix = (c.ok == false) ? "!" : ""
        codexTop = "\(prefix)5h \(pctStr(sess))"
        codexBottom = "\(prefix)W \(pctStr(week))"
        if let s = sess {
            codexRem = Double(max(0, min(100, s.remaining_percent)))
        } else if let w = week {
            codexRem = Double(max(0, min(100, w.remaining_percent)))
        }
        let modeWord = showUsed ? "已用" : "剩余"
        if let s = sess {
            tipLines.append("Codex 5h：\(modeWord) \(showUsed ? s.used_percent : s.remaining_percent)%")
        }
        if let w = week {
            var line = "Codex 周额度：\(modeWord) \(showUsed ? w.used_percent : w.remaining_percent)%"
            if let r = w.reset_at, r > 0 { line += "（\(formatCST(r)) 重置）" }
            tipLines.append(line)
        }
        if let subInfo = formatSubscriptionInfo(c.subscription) {
            var sLine = "Codex 订阅：\(subInfo.summaryText)"
            if let rn = subInfo.renewText { sLine += "（\(rn)）" }
            tipLines.append(sLine)
        }
    } else {
        tipLines.append(isRefreshing ? "Codex：正在同步…" : "Codex：等待首次同步")
    }

    var gTop: String? = nil
    var gBottom: String? = nil
    var gRem: Double? = nil

    if let agy = snapshot?.antigravity, let buckets = agy.buckets, !buckets.isEmpty {
        let b5h = buckets.first(where: { $0.id == "gemini-5h" })
            ?? buckets.first(where: { $0.window == "5h" })
        let bWeek = buckets.first(where: { $0.id == "gemini-weekly" })
            ?? buckets.first(where: { $0.window == "weekly" })
        let prefix = (agy.ok == false) ? "!" : ""
        gTop = "\(prefix)5h \(agyPctStr(b5h))"
        gBottom = "\(prefix)W \(agyPctStr(bWeek))"
        if let b = b5h {
            gRem = Double(max(0, min(100, b.remaining_percent)))
        } else if let b = bWeek {
            gRem = Double(max(0, min(100, b.remaining_percent)))
        }
        let modeWord = showUsed ? "已用" : "剩余"
        if let b = b5h {
            tipLines.append("Antigravity 5h：\(modeWord) \(showUsed ? b.used_percent : b.remaining_percent)%")
        }
        if let b = bWeek {
            tipLines.append("Antigravity 周额度：\(modeWord) \(showUsed ? b.used_percent : b.remaining_percent)%")
        }
    }

    if let ts = snapshot?.updated_at, ts > 0 {
        tipLines.append("更新：\(formatCST(ts, fmt: "HH:mm:ss")) 北京时间")
    }

    return StatusBarDisplayModel(
        codexTopText: codexTop,
        codexBottomText: codexBottom,
        codexRemaining: codexRem,
        googleTopText: gTop,
        googleBottomText: gBottom,
        googleRemaining: gRem,
        toolTip: tipLines.isEmpty ? "Codex & Google 额度" : tipLines.joined(separator: "\n")
    )
}

func renderStatusBarImage(display: StatusBarDisplayModel, appearance: NSAppearance) -> NSImage {
    let matched = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
    let isDark = (matched == .darkAqua || matched == .vibrantDark)

    let textColor: NSColor = isDark ? .white : NSColor.black.withAlphaComponent(0.92)
    let dividerColor: NSColor = isDark
        ? NSColor.white.withAlphaComponent(0.28)
        : NSColor.black.withAlphaComponent(0.22)

    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 8.6, weight: .semibold),
        .foregroundColor: textColor,
        .paragraphStyle: statusBarParagraphStyle,
    ]

    let size = NSSize(width: display.width, height: 22.0)
    let img = NSImage(size: size, flipped: false) { _ in
        // Left: Codex "C" icon + stacked "5h ..." / "W ..."
        QuotaStatusIconRenderer.drawIcon(
            letter: "C",
            remainingPercent: display.codexRemaining,
            in: CGRect(x: 3.0, y: 3.5, width: 15.0, height: 15.0)
        )

        let codexTextRect = CGRect(x: 20.0, y: 1.0, width: 41.0, height: 20.0)
        NSAttributedString(string: display.codexBottomText, attributes: attrs).draw(
            in: CGRect(x: codexTextRect.minX, y: codexTextRect.minY, width: codexTextRect.width, height: 10.0)
        )
        NSAttributedString(string: display.codexTopText, attributes: attrs).draw(
            in: CGRect(x: codexTextRect.minX, y: codexTextRect.minY + 10.0, width: codexTextRect.width, height: 10.0)
        )

        // Right: Divider + Google/Antigravity "G" icon + stacked "5h ..." / "W ..."
        if let gTop = display.googleTopText, let gBottom = display.googleBottomText {
            dividerColor.setFill()
            CGRect(x: 62.5, y: 4.0, width: 0.8, height: 14.0).fill()

            QuotaStatusIconRenderer.drawIcon(
                letter: "G",
                remainingPercent: display.googleRemaining,
                in: CGRect(x: 66.0, y: 3.5, width: 15.0, height: 15.0)
            )

            let googleTextRect = CGRect(x: 83.0, y: 1.0, width: 44.0, height: 20.0)
            NSAttributedString(string: gBottom, attributes: attrs).draw(
                in: CGRect(x: googleTextRect.minX, y: googleTextRect.minY, width: googleTextRect.width, height: 10.0)
            )
            NSAttributedString(string: gTop, attributes: attrs).draw(
                in: CGRect(x: googleTextRect.minX, y: googleTextRect.minY + 10.0, width: googleTextRect.width, height: 10.0)
            )
        }

        return true
    }
    img.isTemplate = false
    return img
}

// MARK: - Floating Desktop Bar (Pure AppKit NSPanel, Zero SwiftUI, 0% Idle CPU)

struct FloatingSegment {
    let title: String
    let remainingPercent: Int
    let usedPercent: Int
    let resetAt: Int64?
    let brandColor: NSColor
    let isError: Bool
}

final class FloatingBarView: NSView {
    var segments: [FloatingSegment] = []
    var showUsed: Bool = false
    var showCountdown: Bool = true
    var isRefreshing: Bool = false
    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onMoved: ((NSPoint) -> Void)?

    private var dragStartScreen: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var didDrag: Bool = false

    private let barHeight: CGFloat = 34
    private let pillPadH: CGFloat = 12
    private let barW: CGFloat = 34
    private let barH: CGFloat = 5.5

    func requiredSize() -> NSSize {
        if segments.isEmpty {
            return NSSize(width: 150, height: barHeight)
        }
        let titleFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let numFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        let cdFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        let now = Date().timeIntervalSince1970

        var totalW: CGFloat = pillPadH * 2
        for (idx, seg) in segments.enumerated() {
            let tW = ceil((seg.title as NSString).size(withAttributes: [.font: titleFont]).width)
            let pVal = showUsed ? seg.usedPercent : seg.remainingPercent
            let pStr = (showUsed ? "用" : "剩") + "\(pVal)%" + (seg.isError ? "!" : "")
            let pW = ceil((pStr as NSString).size(withAttributes: [.font: numFont]).width)
            var segW: CGFloat = 7 + 5 + tW + 6 + barW + 6 + pW
            if showCountdown, let rAt = seg.resetAt, rAt > 0 {
                let cdStr = formatCountdownCompact(to: rAt, now: now)
                let cdW = ceil((cdStr as NSString).size(withAttributes: [.font: cdFont]).width)
                segW += 5 + cdW
            }
            totalW += segW
            if idx < segments.count - 1 {
                totalW += 17 // divider + margins
            }
        }
        return NSSize(width: max(180, totalW), height: barHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        // Subtle outer border for crisp capsule edge
        let borderRect = b.insetBy(dx: 0.5, dy: 0.5)
        let borderPath = NSBezierPath(roundedRect: borderRect, xRadius: b.height / 2, yRadius: b.height / 2)
        (isDark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.12)).setStroke()
        borderPath.lineWidth = 1
        borderPath.stroke()

        let titleFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let numFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        let cdFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)

        let titleColor = isDark ? NSColor.white.withAlphaComponent(0.88) : NSColor.black.withAlphaComponent(0.84)
        let numColor = isDark ? NSColor.white.withAlphaComponent(0.96) : NSColor.black.withAlphaComponent(0.92)
        let cdColor = isDark ? NSColor.white.withAlphaComponent(0.55) : NSColor.black.withAlphaComponent(0.50)
        let trackColor = isDark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.11)
        let sepColor = isDark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.14)

        if segments.isEmpty {
            let msg = isRefreshing ? "正在获取额度…" : "Codex & Antigravity · 等待刷新"
            let attrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: titleColor]
            let sz = (msg as NSString).size(withAttributes: attrs)
            (msg as NSString).draw(at: NSPoint(x: (b.width - sz.width) / 2, y: (b.height - sz.height) / 2), withAttributes: attrs)
            return
        }

        let now = Date().timeIntervalSince1970
        var x = pillPadH

        for (idx, seg) in segments.enumerated() {
            let fillCol = quotaColor(remainingPercent: seg.remainingPercent)
            let pVal = showUsed ? seg.usedPercent : seg.remainingPercent
            let pStr = (showUsed ? "用" : "剩") + "\(pVal)%" + (seg.isError ? "!" : "")

            // Brand / status dot
            let dotRect = NSRect(x: x, y: (b.height - 7) / 2, width: 7, height: 7)
            seg.brandColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            x += 7 + 5

            // Title
            let tAttrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: titleColor]
            let tSz = (seg.title as NSString).size(withAttributes: tAttrs)
            (seg.title as NSString).draw(at: NSPoint(x: x, y: (b.height - tSz.height) / 2), withAttributes: tAttrs)
            x += ceil(tSz.width) + 6

            // Rounded progress bar
            let barRect = NSRect(x: x, y: (b.height - barH) / 2, width: barW, height: barH)
            trackColor.setFill()
            NSBezierPath(roundedRect: barRect, xRadius: barH / 2, yRadius: barH / 2).fill()

            let displayFrac = CGFloat(max(0, min(100, pVal))) / 100.0
            if displayFrac > 0.01 {
                let fw = max(barH, barW * displayFrac)
                let fRect = NSRect(x: x, y: (b.height - barH) / 2, width: min(barW, fw), height: barH)
                fillCol.setFill()
                NSBezierPath(roundedRect: fRect, xRadius: barH / 2, yRadius: barH / 2).fill()
            }
            x += barW + 6

            // Percent text
            let pAttrs: [NSAttributedString.Key: Any] = [
                .font: numFont,
                .foregroundColor: seg.remainingPercent <= 10 ? fillCol : numColor,
            ]
            let pSz = (pStr as NSString).size(withAttributes: pAttrs)
            (pStr as NSString).draw(at: NSPoint(x: x, y: (b.height - pSz.height) / 2), withAttributes: pAttrs)
            x += ceil(pSz.width)

            // Countdown text
            if showCountdown, let rAt = seg.resetAt, rAt > 0 {
                x += 5
                let cdStr = formatCountdownCompact(to: rAt, now: now)
                let cdAttrs: [NSAttributedString.Key: Any] = [.font: cdFont, .foregroundColor: cdColor]
                let cdSz = (cdStr as NSString).size(withAttributes: cdAttrs)
                (cdStr as NSString).draw(at: NSPoint(x: x, y: (b.height - cdSz.height) / 2), withAttributes: cdAttrs)
                x += ceil(cdSz.width)
            }

            if idx < segments.count - 1 {
                x += 8
                sepColor.setFill()
                NSRect(x: x, y: 9, width: 1, height: b.height - 18).fill()
                x += 9
            }
        }
    }

    // Drag to reposition; click to toggle popover
    override func mouseDown(with event: NSEvent) {
        dragStartScreen = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startScreen = dragStartScreen, let startOrigin = dragStartOrigin, let win = window else { return }
        let cur = NSEvent.mouseLocation
        let dx = cur.x - startScreen.x
        let dy = cur.y - startScreen.y
        if abs(dx) > 3 || abs(dy) > 3 {
            didDrag = true
        }
        win.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag {
            if let origin = window?.frame.origin {
                onMoved?(origin)
            }
        } else {
            onClick?()
        }
        dragStartScreen = nil
        dragStartOrigin = nil
        didDrag = false
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }
}

final class FloatingQuotaController {
    let panel: NSPanel
    private let vfx: NSVisualEffectView
    private let barView: FloatingBarView

    var onClick: (() -> Void)? {
        get { barView.onClick }
        set { barView.onClick = newValue }
    }
    var onRightClick: ((NSEvent) -> Void)? {
        get { barView.onRightClick }
        set { barView.onRightClick = newValue }
    }

    init() {
        let initialRect = NSRect(x: 500, y: 820, width: 420, height: 34)
        panel = NSPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false

        vfx = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialRect.size))
        vfx.material = .hudWindow
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.wantsLayer = true
        vfx.layer?.cornerRadius = 17
        vfx.layer?.masksToBounds = true
        vfx.autoresizingMask = [.width, .height]

        barView = FloatingBarView(frame: vfx.bounds)
        barView.autoresizingMask = [.width, .height]
        vfx.addSubview(barView)
        panel.contentView = vfx

        barView.onMoved = { origin in
            SettingsStore.shared.savedFloatingOrigin = origin
        }
    }

    func update(snapshot: QuotaSnapshot?, isRefreshing: Bool) {
        let settings = SettingsStore.shared
        var segs: [FloatingSegment] = []

        if let c = snapshot?.codex, let p = c.primary {
            segs.append(FloatingSegment(
                title: "Codex",
                remainingPercent: p.remaining_percent,
                usedPercent: p.used_percent,
                resetAt: p.reset_at,
                brandColor: codexAccentColor(),
                isError: c.ok == false
            ))
            if let s = c.secondary {
                let sTitle = (s.window_seconds ?? 0) <= 25_000 ? "Cdx·5h" : "Cdx·周"
                segs.append(FloatingSegment(
                    title: sTitle,
                    remainingPercent: s.remaining_percent,
                    usedPercent: s.used_percent,
                    resetAt: s.reset_at,
                    brandColor: codexAccentColor(),
                    isError: c.ok == false
                ))
            }
        }

        if let agy = snapshot?.antigravity, let buckets = agy.buckets {
            for b in buckets {
                let bColor: NSColor
                if b.id.contains("3p") {
                    bColor = NSColor(calibratedRed: 0.68, green: 0.42, blue: 0.96, alpha: 1.0)
                } else {
                    bColor = agyAccentColor()
                }
                segs.append(FloatingSegment(
                    title: b.short_label,
                    remainingPercent: b.remaining_percent,
                    usedPercent: b.used_percent,
                    resetAt: b.reset_at,
                    brandColor: bColor,
                    isError: agy.ok == false
                ))
            }
        }

        barView.segments = segs
        barView.showUsed = settings.showUsedPercent
        barView.showCountdown = settings.showFloatingCountdown
        barView.isRefreshing = isRefreshing

        let needed = barView.requiredSize()
        var frame = panel.frame
        if let saved = settings.savedFloatingOrigin {
            frame.origin = clampedOrigin(saved, size: needed)
        } else {
            frame.origin = defaultOrigin(size: needed)
        }
        frame.size = needed
        panel.setFrame(frame, display: true)
        vfx.frame = NSRect(origin: .zero, size: needed)
        barView.frame = vfx.bounds
        barView.needsDisplay = true
    }

    func setVisible(_ visible: Bool) {
        if visible {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    func resetPosition() {
        SettingsStore.shared.savedFloatingOrigin = nil
        let sz = barView.requiredSize()
        let orig = defaultOrigin(size: sz)
        panel.setFrameOrigin(orig)
    }

    private func defaultOrigin(size: NSSize) -> NSPoint {
        guard let screen = NSScreen.main else { return NSPoint(x: 400, y: 800) }
        let vf = screen.visibleFrame
        let x = vf.midX - size.width / 2
        let y = vf.maxY - size.height - 10
        return NSPoint(x: x, y: y)
    }

    private func clampedOrigin(_ origin: NSPoint, size: NSSize) -> NSPoint {
        let screens = NSScreen.screens
        let containing = screens.first(where: { $0.frame.contains(NSPoint(x: origin.x + 20, y: origin.y + 10)) }) ?? NSScreen.main
        guard let vf = containing?.visibleFrame else { return origin }
        let x = max(vf.minX + 6, min(vf.maxX - size.width - 6, origin.x))
        let y = max(vf.minY + 6, min(vf.maxY - size.height - 6, origin.y))
        return NSPoint(x: x, y: y)
    }
}

// MARK: - Rich Card Popover Controller (Rebuilt ONLY While Open -> 0% Hidden CPU)

final class QuotaPopoverViewController: NSViewController {
    private var snapshot: QuotaSnapshot?
    private var isRefreshing: Bool
    private var selectedTab: Int = 0 // 0 = 概览, 1 = 设置

    private let onRefresh: () -> Void
    private let onToggleFloating: () -> Void
    private let onSettingsChanged: () -> Void
    private let onResetFloatPos: () -> Void
    private let onOpenDataDir: () -> Void
    private let onQuit: () -> Void

    private let rootStack = NSStackView()
    private let contentContainer = NSView()
    private let segmented = NSSegmentedControl(labels: ["概览", "设置"], trackingMode: .selectOne, target: nil, action: nil)
    private let refreshBtn = NSButton()
    private let floatBtn = NSButton()
    private let footerLeftLabel = NSTextField(labelWithString: "")

    private let popoverWidth: CGFloat = 356

    init(
        snapshot: QuotaSnapshot?,
        isRefreshing: Bool,
        onRefresh: @escaping () -> Void,
        onToggleFloating: @escaping () -> Void,
        onSettingsChanged: @escaping () -> Void,
        onResetFloatPos: @escaping () -> Void,
        onOpenDataDir: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.snapshot = snapshot
        self.isRefreshing = isRefreshing
        self.onRefresh = onRefresh
        self.onToggleFloating = onToggleFloating
        self.onSettingsChanged = onSettingsChanged
        self.onResetFloatPos = onResetFloatPos
        self.onOpenDataDir = onOpenDataDir
        self.onQuit = onQuit
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let vfx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: popoverWidth, height: 420))
        vfx.material = .popover
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        self.view = vfx

        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 10
        rootStack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 10, right: 14)
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        vfx.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: vfx.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: vfx.trailingAnchor),
            rootStack.topAnchor.constraint(equalTo: vfx.topAnchor),
            rootStack.bottomAnchor.constraint(equalTo: vfx.bottomAnchor),
            vfx.widthAnchor.constraint(equalToConstant: popoverWidth),
        ])

        buildChrome()
        rebuildBody()
    }

    func update(snapshot: QuotaSnapshot?, isRefreshing: Bool) {
        self.snapshot = snapshot
        self.isRefreshing = isRefreshing
        rebuildAll()
    }

    private func rebuildAll() {
        rootStack.arrangedSubviews.forEach {
            rootStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        buildChrome()
        rebuildBody()
    }

    private func buildChrome() {
        // --- Header Bar ---
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 8
        header.translatesAutoresizingMaskIntoConstraints = false

        let iconBox = NSView()
        iconBox.wantsLayer = true
        iconBox.layer?.cornerRadius = 8
        iconBox.layer?.backgroundColor = codexAccentColor().withAlphaComponent(0.18).cgColor
        iconBox.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconBox.widthAnchor.constraint(equalToConstant: 28),
            iconBox.heightAnchor.constraint(equalToConstant: 28),
        ])
        if let sym = NSImage(systemSymbolName: "gauge.with.dots.needle.67percent", accessibilityDescription: "Quota") {
            let iv = NSImageView(image: sym)
            iv.contentTintColor = codexAccentColor()
            iv.translatesAutoresizingMaskIntoConstraints = false
            iconBox.addSubview(iv)
            NSLayoutConstraint.activate([
                iv.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
                iv.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
                iv.widthAnchor.constraint(equalToConstant: 16),
                iv.heightAnchor.constraint(equalToConstant: 16),
            ])
        }
        header.addArrangedSubview(iconBox)

        let titleCol = NSStackView()
        titleCol.orientation = .vertical
        titleCol.alignment = .leading
        titleCol.spacing = 1

        let topRow = NSStackView()
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 5
        let appTitle = NSTextField(labelWithString: "额度监控")
        appTitle.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        topRow.addArrangedSubview(appTitle)
        if let plan = snapshot?.codex?.plan_type {
            topRow.addArrangedSubview(PillBadgeView(text: formatPlanName(plan), tint: codexAccentColor()))
        }
        if let subInfo = formatSubscriptionInfo(snapshot?.codex?.subscription) {
            topRow.addArrangedSubview(PillBadgeView(text: subInfo.summaryText, tint: subInfo.color))
        }
        titleCol.addArrangedSubview(topRow)

        let emailText = snapshot?.codex?.email ?? "Codex & Antigravity"
        let subLbl = NSTextField(labelWithString: emailText)
        subLbl.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subLbl.textColor = .secondaryLabelColor
        subLbl.lineBreakMode = .byTruncatingMiddle
        titleCol.addArrangedSubview(subLbl)
        header.addArrangedSubview(titleCol)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        header.addArrangedSubview(spacer)

        // Floating bar toggle button
        floatBtn.bezelStyle = .texturedRounded
        floatBtn.isBordered = false
        floatBtn.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: "悬浮条")
        floatBtn.contentTintColor = SettingsStore.shared.showFloatingBar ? .controlAccentColor : .secondaryLabelColor
        floatBtn.toolTip = SettingsStore.shared.showFloatingBar ? "隐藏桌面悬浮条" : "显示桌面悬浮条"
        floatBtn.target = self
        floatBtn.action = #selector(clickToggleFloat)
        header.addArrangedSubview(floatBtn)

        // Refresh button
        refreshBtn.bezelStyle = .texturedRounded
        refreshBtn.isBordered = false
        refreshBtn.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "立即刷新")
        refreshBtn.contentTintColor = isRefreshing ? .tertiaryLabelColor : .labelColor
        refreshBtn.isEnabled = !isRefreshing
        refreshBtn.toolTip = isRefreshing ? "正在刷新…" : "立即刷新 (⌘R)"
        refreshBtn.target = self
        refreshBtn.action = #selector(clickRefresh)
        header.addArrangedSubview(refreshBtn)

        rootStack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -28).isActive = true

        // --- Segmented Tabs ---
        segmented.segmentStyle = .rounded
        segmented.selectedSegment = selectedTab
        segmented.target = self
        segmented.action = #selector(tabChanged)
        segmented.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(segmented)
        segmented.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -28).isActive = true

        // --- Body Container ---
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(contentContainer)
        contentContainer.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -28).isActive = true

        // --- Footer Divider + Bar ---
        let div = NSBox()
        div.boxType = .separator
        div.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(div)
        div.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -28).isActive = true

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.translatesAutoresizingMaskIntoConstraints = false

        let now = Date().timeIntervalSince1970
        if isRefreshing {
            footerLeftLabel.stringValue = "正在采集最新额度…"
        } else if let upd = snapshot?.updated_at {
            footerLeftLabel.stringValue = "更新于 \(formatCST(upd, fmt: "HH:mm:ss"))（\(formatRelativeAge(from: upd, now: now))）· 5分钟/次"
        } else {
            footerLeftLabel.stringValue = "每 5 分钟后台 --once 自动采集"
        }
        footerLeftLabel.font = NSFont.systemFont(ofSize: 10.5)
        footerLeftLabel.textColor = .secondaryLabelColor
        footer.addArrangedSubview(footerLeftLabel)

        let fSpacer = NSView()
        fSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        footer.addArrangedSubview(fSpacer)

        let quitBtn = NSButton(title: "退出", target: self, action: #selector(clickQuit))
        quitBtn.bezelStyle = .inline
        quitBtn.isBordered = false
        quitBtn.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        quitBtn.contentTintColor = .secondaryLabelColor
        footer.addArrangedSubview(quitBtn)

        rootStack.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -28).isActive = true
    }

    private func rebuildBody() {
        contentContainer.subviews.forEach { $0.removeFromSuperview() }
        let bodyStack = NSStackView()
        bodyStack.orientation = .vertical
        bodyStack.alignment = .leading
        bodyStack.spacing = 9
        bodyStack.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(bodyStack)
        NSLayoutConstraint.activate([
            bodyStack.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            bodyStack.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            bodyStack.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            bodyStack.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])

        if selectedTab == 0 {
            buildOverviewTab(in: bodyStack)
        } else {
            buildSettingsTab(in: bodyStack)
        }
    }

    private func buildOverviewTab(in stack: NSStackView) {
        let now = Date().timeIntervalSince1970
        let showUsed = SettingsStore.shared.showUsedPercent

        // --- CARD 1: CODEX ---
        let codexCard = makeCard { cardStack in
            let header = NSStackView()
            header.orientation = .horizontal
            header.alignment = .centerY
            header.spacing = 6
            header.addArrangedSubview(ColorDotView(color: codexAccentColor(), diameter: 8))
            let title = NSTextField(labelWithString: "Codex")
            title.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            header.addArrangedSubview(title)
            if let plan = snapshot?.codex?.plan_type {
                header.addArrangedSubview(PillBadgeView(text: formatPlanName(plan), tint: codexAccentColor()))
            }
            let sp = NSView()
            sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
            header.addArrangedSubview(sp)
            if let p = snapshot?.codex?.primary {
                let val = showUsed ? p.used_percent : p.remaining_percent
                let lbl = NSTextField(labelWithString: (showUsed ? "已用 " : "剩余 ") + "\(val)%")
                lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .bold)
                lbl.textColor = quotaColor(remainingPercent: p.remaining_percent)
                header.addArrangedSubview(lbl)
            }
            cardStack.addArrangedSubview(header)
            header.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true

            if let c = snapshot?.codex {
                if c.ok == false, let err = c.error {
                    let errLbl = NSTextField(wrappingLabelWithString: "⚠️ \(err)")
                    errLbl.font = NSFont.systemFont(ofSize: 10.5)
                    errLbl.textColor = .systemOrange
                    cardStack.addArrangedSubview(errLbl)
                }

                if let p = c.primary {
                    addProgressBlock(
                        to: cardStack,
                        title: p.label,
                        used: p.used_percent,
                        remaining: p.remaining_percent,
                        resetAt: p.reset_at,
                        showUsed: showUsed,
                        now: now,
                        barHeight: 7,
                        showRightPercent: false
                    )
                }
                if let s = c.secondary {
                    addProgressBlock(
                        to: cardStack,
                        title: s.label,
                        used: s.used_percent,
                        remaining: s.remaining_percent,
                        resetAt: s.reset_at,
                        showUsed: showUsed,
                        now: now,
                        barHeight: 6,
                        showRightPercent: true
                    )
                }

                // Credits + Reset Credits footer row
                let hasCredits = c.credits?.balance != nil || c.credits?.unlimited == true
                let hasReset = c.reset_credits_available != nil
                if hasCredits || hasReset {
                    let sep = NSBox()
                    sep.boxType = .separator
                    sep.translatesAutoresizingMaskIntoConstraints = false
                    cardStack.addArrangedSubview(sep)
                    sep.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true

                    let metaRow = NSStackView()
                    metaRow.orientation = .horizontal
                    metaRow.alignment = .centerY
                    metaRow.spacing = 8

                    if c.credits?.unlimited == true {
                        metaRow.addArrangedSubview(makeMiniStat(title: "积分余额", value: "无限"))
                    } else if let bal = c.credits?.balance {
                        metaRow.addArrangedSubview(makeMiniStat(title: "积分余额", value: formatMoney(bal)))
                    }

                    let mSp = NSView()
                    mSp.setContentHuggingPriority(.defaultLow, for: .horizontal)
                    metaRow.addArrangedSubview(mSp)

                    if let rc = c.reset_credits_available {
                        metaRow.addArrangedSubview(makeMiniStat(title: "完全重置券", value: "\(rc) 次可用", alignRight: true))
                    }
                    cardStack.addArrangedSubview(metaRow)
                    metaRow.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true
                }

                // Subscription expiry & billing period row (matching original QuotaFloat)
                if let subInfo = formatSubscriptionInfo(c.subscription, now: now) {
                    let sep = NSBox()
                    sep.boxType = .separator
                    sep.translatesAutoresizingMaskIntoConstraints = false
                    cardStack.addArrangedSubview(sep)
                    sep.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true

                    let subRow = NSStackView()
                    subRow.orientation = .horizontal
                    subRow.alignment = .centerY
                    subRow.spacing = 8

                    let leftTitle = subInfo.periodText.map { "订阅到期 · \($0)" } ?? "订阅到期"
                    subRow.addArrangedSubview(makeMiniStat(title: leftTitle, value: subInfo.expireFullText))

                    let sSp = NSView()
                    sSp.setContentHuggingPriority(.defaultLow, for: .horizontal)
                    subRow.addArrangedSubview(sSp)

                    let rightTitle = subInfo.renewText ?? "订阅状态"
                    subRow.addArrangedSubview(makeMiniStat(
                        title: rightTitle,
                        value: subInfo.remainingText,
                        alignRight: true,
                        valueColor: subInfo.color
                    ))

                    cardStack.addArrangedSubview(subRow)
                    subRow.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true
                }
            } else {
                let empty = NSTextField(labelWithString: "暂无 Codex 额度数据")
                empty.font = NSFont.systemFont(ofSize: 11)
                empty.textColor = .secondaryLabelColor
                cardStack.addArrangedSubview(empty)
            }
        }
        stack.addArrangedSubview(codexCard)
        codexCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // --- CARD 2: ANTIGRAVITY (反重力) ---
        let agyCard = makeCard { cardStack in
            let header = NSStackView()
            header.orientation = .horizontal
            header.alignment = .centerY
            header.spacing = 6
            header.addArrangedSubview(ColorDotView(color: agyAccentColor(), diameter: 8))
            let title = NSTextField(labelWithString: "Antigravity（反重力）")
            title.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            header.addArrangedSubview(title)
            header.addArrangedSubview(PillBadgeView(text: "Gemini & 3P", tint: agyAccentColor()))
            let sp = NSView()
            sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
            header.addArrangedSubview(sp)
            cardStack.addArrangedSubview(header)
            header.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true

            if let agy = snapshot?.antigravity {
                if agy.ok == false, let err = agy.error {
                    let errLbl = NSTextField(wrappingLabelWithString: "⚠️ \(err)")
                    errLbl.font = NSFont.systemFont(ofSize: 10.5)
                    errLbl.textColor = .systemOrange
                    cardStack.addArrangedSubview(errLbl)
                }
                if let buckets = agy.buckets, !buckets.isEmpty {
                    for b in buckets {
                        addProgressBlock(
                            to: cardStack,
                            title: b.label,
                            used: b.used_percent,
                            remaining: b.remaining_percent,
                            resetAt: b.reset_at,
                            showUsed: showUsed,
                            now: now,
                            barHeight: 6,
                            showRightPercent: true
                        )
                    }
                } else {
                    let empty = NSTextField(labelWithString: "暂无 Antigravity 额度（正在后台采集中…）")
                    empty.font = NSFont.systemFont(ofSize: 11)
                    empty.textColor = .secondaryLabelColor
                    cardStack.addArrangedSubview(empty)
                }
            } else {
                let empty = NSTextField(labelWithString: "点击右上角刷新获取 Antigravity 额度")
                empty.font = NSFont.systemFont(ofSize: 11)
                empty.textColor = .secondaryLabelColor
                cardStack.addArrangedSubview(empty)
            }
        }
        stack.addArrangedSubview(agyCard)
        agyCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // --- CARD 3: LOCAL CODEX 14-DAY USAGE CHART ---
        if let local = snapshot?.local_usage, let daily = local.daily_14d, !daily.isEmpty {
            let chartCard = makeCard { cardStack in
                let header = NSStackView()
                header.orientation = .horizontal
                header.alignment = .centerY
                header.spacing = 6

                let title = NSTextField(labelWithString: "本地 Codex 用量")
                title.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
                header.addArrangedSubview(title)

                if let mod = local.active_model {
                    header.addArrangedSubview(PillBadgeView(text: mod, tint: .secondaryLabelColor))
                }

                let sp = NSView()
                sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
                header.addArrangedSubview(sp)

                let statLbl = NSTextField(labelWithString: "7天 \(formatTokensCN(local.last_7d_tokens ?? 0))")
                statLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                statLbl.textColor = .secondaryLabelColor
                header.addArrangedSubview(statLbl)

                cardStack.addArrangedSubview(header)
                header.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true

                let chart = DailyBarChartView()
                chart.entries = daily
                chart.translatesAutoresizingMaskIntoConstraints = false
                cardStack.addArrangedSubview(chart)
                NSLayoutConstraint.activate([
                    chart.widthAnchor.constraint(equalTo: cardStack.widthAnchor),
                    chart.heightAnchor.constraint(equalToConstant: 46),
                ])

                let defaultCaption = "今日 \(formatTokensCN(local.today_tokens ?? 0)) · 近 30 天 \(formatTokensCN(local.last_30d_tokens ?? 0))（悬停柱子看单日）"
                let capLbl = NSTextField(labelWithString: defaultCaption)
                capLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
                capLbl.textColor = .tertiaryLabelColor
                cardStack.addArrangedSubview(capLbl)

                chart.onHoverChange = { entry in
                    if let e = entry {
                        capLbl.stringValue = "\(e.date)：\(formatTokensCN(e.tokens)) tokens"
                        capLbl.textColor = .labelColor
                    } else {
                        capLbl.stringValue = defaultCaption
                        capLbl.textColor = .tertiaryLabelColor
                    }
                }
            }
            stack.addArrangedSubview(chartCard)
            chartCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func buildSettingsTab(in stack: NSStackView) {
        let s = SettingsStore.shared
        let card = makeCard { cardStack in
            let title = NSTextField(labelWithString: "显示与通知设置")
            title.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            cardStack.addArrangedSubview(title)

            let cbFloat = NSButton(checkboxWithTitle: "桌面悬浮条常驻显示（可自由拖动）", target: self, action: #selector(toggleSettingFloat(_:)))
            cbFloat.state = s.showFloatingBar ? .on : .off
            cbFloat.font = NSFont.systemFont(ofSize: 12)
            cardStack.addArrangedSubview(cbFloat)

            let cbCd = NSButton(checkboxWithTitle: "悬浮条显示重置倒计时", target: self, action: #selector(toggleSettingCountdown(_:)))
            cbCd.state = s.showFloatingCountdown ? .on : .off
            cbCd.font = NSFont.systemFont(ofSize: 12)
            cardStack.addArrangedSubview(cbCd)

            let cbUsed = NSButton(checkboxWithTitle: "以「已用%」显示（关闭则显示「剩余%」）", target: self, action: #selector(toggleSettingUsed(_:)))
            cbUsed.state = s.showUsedPercent ? .on : .off
            cbUsed.font = NSFont.systemFont(ofSize: 12)
            cardStack.addArrangedSubview(cbUsed)

            let cbNotify = NSButton(checkboxWithTitle: "低额度系统通知提醒（≤20% / 10% / 5%）", target: self, action: #selector(toggleSettingNotify(_:)))
            cbNotify.state = s.notificationsEnabled ? .on : .off
            cbNotify.font = NSFont.systemFont(ofSize: 12)
            cardStack.addArrangedSubview(cbNotify)
        }
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let actionsCard = makeCard { cardStack in
            let title = NSTextField(labelWithString: "快捷操作")
            title.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            cardStack.addArrangedSubview(title)

            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 8

            let b1 = NSButton(title: "立即刷新", target: self, action: #selector(clickRefresh))
            b1.bezelStyle = .rounded
            b1.controlSize = .small
            row.addArrangedSubview(b1)

            let b2 = NSButton(title: "重置悬浮条位置", target: self, action: #selector(clickResetPos))
            b2.bezelStyle = .rounded
            b2.controlSize = .small
            row.addArrangedSubview(b2)

            let b3 = NSButton(title: "打开数据目录", target: self, action: #selector(clickOpenDir))
            b3.bezelStyle = .rounded
            b3.controlSize = .small
            row.addArrangedSubview(b3)

            cardStack.addArrangedSubview(row)

            let note = NSTextField(wrappingLabelWithString: "OpenToken 架构：后台 launchd 每 5 分钟运行一次 --once 采集 Codex 与 Antigravity（0 token），平时无轮询进程、关闭弹窗零重算，闲时 CPU ≈ 0%。")
            note.font = NSFont.systemFont(ofSize: 10.5)
            note.textColor = .secondaryLabelColor
            cardStack.addArrangedSubview(note)
        }
        stack.addArrangedSubview(actionsCard)
        actionsCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func makeCard(_ populate: (NSStackView) -> Void) -> CardContainerView {
        let card = CardContainerView()
        card.translatesAutoresizingMaskIntoConstraints = false
        let inner = NSStackView()
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 6
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11),
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
        ])
        populate(inner)
        return card
    }

    private func addProgressBlock(
        to cardStack: NSStackView,
        title: String,
        used: Int,
        remaining: Int,
        resetAt: Int64?,
        showUsed: Bool,
        now: TimeInterval,
        barHeight: CGFloat,
        showRightPercent: Bool
    ) {
        let block = NSStackView()
        block.orientation = .vertical
        block.alignment = .leading
        block.spacing = 4
        block.translatesAutoresizingMaskIntoConstraints = false

        let top = NSStackView()
        top.orientation = .horizontal
        top.alignment = .centerY
        let tLbl = NSTextField(labelWithString: title)
        tLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        tLbl.textColor = .labelColor
        top.addArrangedSubview(tLbl)

        let sp = NSView()
        sp.setContentHuggingPriority(.defaultLow, for: .horizontal)
        top.addArrangedSubview(sp)

        if showRightPercent {
            let val = showUsed ? used : remaining
            let pLbl = NSTextField(labelWithString: (showUsed ? "用 " : "剩 ") + "\(val)%")
            pLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            pLbl.textColor = quotaColor(remainingPercent: remaining)
            top.addArrangedSubview(pLbl)
        } else {
            let other = showUsed ? "剩余 \(remaining)%" : "已用 \(used)%"
            let pLbl = NSTextField(labelWithString: other)
            pLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            pLbl.textColor = .secondaryLabelColor
            top.addArrangedSubview(pLbl)
        }
        block.addArrangedSubview(top)
        top.widthAnchor.constraint(equalTo: block.widthAnchor).isActive = true

        let bar = QuotaProgressBarView()
        bar.barRadius = barHeight / 2
        let displayVal = showUsed ? used : remaining
        bar.fraction = CGFloat(displayVal) / 100.0
        bar.fillColor = quotaColor(remainingPercent: remaining)
        bar.translatesAutoresizingMaskIntoConstraints = false
        block.addArrangedSubview(bar)
        NSLayoutConstraint.activate([
            bar.widthAnchor.constraint(equalTo: block.widthAnchor),
            bar.heightAnchor.constraint(equalToConstant: barHeight),
        ])

        if let rAt = resetAt, rAt > 0 {
            let rLbl = NSTextField(labelWithString: "重置：\(formatCST(rAt)) 北京时间 · 还剩 \(formatCountdownLong(to: rAt, now: now))")
            rLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .regular)
            rLbl.textColor = .secondaryLabelColor
            block.addArrangedSubview(rLbl)
        }

        cardStack.addArrangedSubview(block)
        block.widthAnchor.constraint(equalTo: cardStack.widthAnchor).isActive = true
    }

    private func makeMiniStat(title: String, value: String, alignRight: Bool = false, valueColor: NSColor = .labelColor) -> NSStackView {
        let s = NSStackView()
        s.orientation = .vertical
        s.alignment = alignRight ? .trailing : .leading
        s.spacing = 1
        let t = NSTextField(labelWithString: title)
        t.font = NSFont.systemFont(ofSize: 10)
        t.textColor = .secondaryLabelColor
        let v = NSTextField(labelWithString: value)
        v.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        v.textColor = valueColor
        s.addArrangedSubview(t)
        s.addArrangedSubview(v)
        return s
    }

    // MARK: - Actions

    @objc private func tabChanged() {
        selectedTab = segmented.selectedSegment
        rebuildBody()
    }

    @objc private func clickRefresh() { onRefresh() }
    @objc private func clickToggleFloat() { onToggleFloating() }
    @objc private func clickResetPos() { onResetFloatPos() }
    @objc private func clickOpenDir() { onOpenDataDir() }
    @objc private func clickQuit() { onQuit() }

    @objc private func toggleSettingFloat(_ sender: NSButton) {
        SettingsStore.shared.showFloatingBar = (sender.state == .on)
        onSettingsChanged()
    }

    @objc private func toggleSettingCountdown(_ sender: NSButton) {
        SettingsStore.shared.showFloatingCountdown = (sender.state == .on)
        onSettingsChanged()
    }

    @objc private func toggleSettingUsed(_ sender: NSButton) {
        SettingsStore.shared.showUsedPercent = (sender.state == .on)
        onSettingsChanged()
    }

    @objc private func toggleSettingNotify(_ sender: NSButton) {
        SettingsStore.shared.notificationsEnabled = (sender.state == .on)
    }
}

// MARK: - Main AppDelegate (Kernel kqueue Watcher, 0.0% Idle CPU)

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let dataDir: URL
    private let quotaURL: URL
    private let fetchBin: String

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var popoverVC: QuotaPopoverViewController?
    private var floating: FloatingQuotaController!

    private var dirFD: CInt = -1
    private var dirSource: DispatchSourceFileSystemObject?
    private var debounceWork: DispatchWorkItem?
    private var appearanceObs: NSKeyValueObservation?

    private var lastMTime: TimeInterval = 0
    private var lastSize: UInt64 = 0
    private var snapshot: QuotaSnapshot?
    private var isRefreshing: Bool = false

    override init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        dataDir = home.appendingPathComponent("Library/Application Support/CodexQuotaLite", isDirectory: true)
        quotaURL = dataDir.appendingPathComponent("quota.json")
        fetchBin = home.appendingPathComponent(".local/bin/codex-quota-fetch").path
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)

        // Status bar item (left click -> Card Popover, right click -> Quick Menu)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.target = self
            btn.action = #selector(statusBarClicked(_:))
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
            appearanceObs = btn.observe(\.effectiveAppearance) { [weak self] _, _ in
                DispatchQueue.main.async { self?.updateStatusBar() }
            }
        }

        // Popover (lazily populates contentViewController ONLY while open!)
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        // Floating desktop capsule bar
        floating = FloatingQuotaController()
        floating.onClick = { [weak self] in
            self?.togglePopover(anchorView: self?.floating.panel.contentView, preferredEdge: .minY)
        }
        floating.onRightClick = { [weak self] event in
            self?.showContextMenu(event: event, view: self?.floating.panel.contentView)
        }

        loadSnapshot(force: true)
        refreshAllSurfaces()
        floating.setVisible(SettingsStore.shared.showFloatingBar)
        startWatchingDirectory()

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )

        // Trigger initial fetch if missing, old schema, or stale (> 5 min)
        let age = Date().timeIntervalSince1970 - Double(snapshot?.updated_at ?? 0)
        if snapshot == nil || (snapshot?.version ?? 0) < 2 || age > 300 {
            triggerFetchAsync()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        dirSource?.cancel()
        dirSource = nil
    }

    // MARK: - Kernel Directory Watcher

    private func startWatchingDirectory() {
        dirFD = open(dataDir.path, O_EVTONLY)
        guard dirFD >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: dirFD,
            eventMask: [.write, .rename, .extend, .attrib],
            queue: DispatchQueue.main
        )
        src.setEventHandler { [weak self] in
            self?.scheduleReload()
        }
        src.setCancelHandler { [weak self] in
            if let fd = self?.dirFD, fd >= 0 {
                close(fd)
                self?.dirFD = -1
            }
        }
        dirSource = src
        src.resume()
    }

    private func scheduleReload() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.loadSnapshot(force: false) {
                self.refreshAllSurfaces()
            }
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    @discardableResult
    private func loadSnapshot(force: Bool) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: quotaURL.path) else {
            return false
        }
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        if !force && mtime == lastMTime && size == lastSize {
            return false
        }
        guard let data = try? Data(contentsOf: quotaURL),
              let decoded = try? JSONDecoder().decode(QuotaSnapshot.self, from: data) else {
            return false
        }
        lastMTime = mtime
        lastSize = size
        snapshot = decoded
        return true
    }

    // MARK: - Surface Updates (Popover updated ONLY when shown -> 0% hidden CPU)

    private func updateStatusBar() {
        let display = buildStatusBarDisplay(
            snapshot: snapshot,
            showUsed: SettingsStore.shared.showUsedPercent,
            isRefreshing: isRefreshing
        )
        statusItem.length = display.width
        guard let btn = statusItem.button else { return }
        btn.title = ""
        btn.image = renderStatusBarImage(display: display, appearance: btn.effectiveAppearance)
        btn.imagePosition = .imageOnly
        btn.imageScaling = .scaleNone
        btn.toolTip = display.toolTip
    }

    private func refreshAllSurfaces() {
        updateStatusBar()
        if SettingsStore.shared.showFloatingBar {
            floating.update(snapshot: snapshot, isRefreshing: isRefreshing)
        }
        if popover.isShown, let vc = popoverVC {
            vc.update(snapshot: snapshot, isRefreshing: isRefreshing)
        }
    }

    // MARK: - Popover & Context Menu

    @objc private func statusBarClicked(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            togglePopover(anchorView: statusItem.button, preferredEdge: .minY)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu(event: event, view: statusItem.button)
        } else {
            togglePopover(anchorView: statusItem.button, preferredEdge: .minY)
        }
    }

    private func togglePopover(anchorView: NSView?, preferredEdge: NSRectEdge) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let anchor = anchorView ?? statusItem.button else { return }
        loadSnapshot(force: false)
        let vc = QuotaPopoverViewController(
            snapshot: snapshot,
            isRefreshing: isRefreshing,
            onRefresh: { [weak self] in self?.triggerFetchAsync() },
            onToggleFloating: { [weak self] in self?.toggleFloatingBar() },
            onSettingsChanged: { [weak self] in self?.applySettingsChange() },
            onResetFloatPos: { [weak self] in self?.floating.resetPosition() },
            onOpenDataDir: { [weak self] in
                if let dir = self?.dataDir { NSWorkspace.shared.open(dir) }
            },
            onQuit: { NSApp.terminate(nil) }
        )
        popoverVC = vc
        popover.contentViewController = vc
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: preferredEdge)
    }

    func popoverDidClose(_ notification: Notification) {
        // Tear down popover view tree completely when closed -> 0% background UI CPU!
        popover.contentViewController = nil
        popoverVC = nil
    }

    private func showContextMenu(event: NSEvent, view: NSView?) {
        guard let view else { return }
        let m = NSMenu()

        let rItem = NSMenuItem(title: isRefreshing ? "正在刷新…" : "立即刷新全部额度", action: isRefreshing ? nil : #selector(ctxRefresh), keyEquivalent: "r")
        rItem.target = self
        m.addItem(rItem)

        let fItem = NSMenuItem(title: SettingsStore.shared.showFloatingBar ? "隐藏桌面悬浮条" : "显示桌面悬浮条", action: #selector(ctxToggleFloat), keyEquivalent: "")
        fItem.target = self
        m.addItem(fItem)

        let mItem = NSMenuItem(title: SettingsStore.shared.showUsedPercent ? "切换为显示「剩余%」" : "切换为显示「已用%」", action: #selector(ctxToggleUsed), keyEquivalent: "")
        mItem.target = self
        m.addItem(mItem)

        let resetItem = NSMenuItem(title: "重置悬浮条位置", action: #selector(ctxResetPos), keyEquivalent: "")
        resetItem.target = self
        m.addItem(resetItem)

        m.addItem(.separator())

        let qItem = NSMenuItem(title: "退出轻量额度监控", action: #selector(ctxQuit), keyEquivalent: "q")
        qItem.target = self
        m.addItem(qItem)

        NSMenu.popUpContextMenu(m, with: event, for: view)
    }

    @objc private func ctxRefresh() { triggerFetchAsync() }
    @objc private func ctxToggleFloat() { toggleFloatingBar() }
    @objc private func ctxToggleUsed() {
        SettingsStore.shared.showUsedPercent.toggle()
        applySettingsChange()
    }
    @objc private func ctxResetPos() { floating.resetPosition() }
    @objc private func ctxQuit() { NSApp.terminate(nil) }

    private func toggleFloatingBar() {
        SettingsStore.shared.showFloatingBar.toggle()
        applySettingsChange()
    }

    private func applySettingsChange() {
        let show = SettingsStore.shared.showFloatingBar
        if show {
            floating.update(snapshot: snapshot, isRefreshing: isRefreshing)
        }
        floating.setVisible(show)
        refreshAllSurfaces()
    }

    @objc private func handleWake() {
        loadSnapshot(force: false)
        let age = Date().timeIntervalSince1970 - Double(snapshot?.updated_at ?? 0)
        if age > 300 {
            triggerFetchAsync()
        }
    }

    private func triggerFetchAsync() {
        guard !isRefreshing else { return }
        guard FileManager.default.isExecutableFile(atPath: fetchBin) else { return }
        isRefreshing = true
        refreshAllSurfaces()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: self.fetchBin)
            proc.arguments = ["--once", "--quiet"]
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            try? proc.run()
            proc.waitUntilExit()

            DispatchQueue.main.async {
                self.isRefreshing = false
                self.loadSnapshot(force: true)
                self.refreshAllSurfaces()
            }
        }
    }
}

// MARK: - Entry Point

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
