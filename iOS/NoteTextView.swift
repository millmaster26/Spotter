import SwiftUI
import UIKit

// MARK: - Attachments

/// Apple Notes-style checklist circle, drawn inline at the start of a line.
final class CheckboxAttachment: NSTextAttachment {
    var checked: Bool

    init(checked: Bool) {
        self.checked = checked
        super.init(data: nil, ofType: nil)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("not coded") }

    static let size: CGFloat = 23

    func refresh() {
        let cfg = UIImage.SymbolConfiguration(pointSize: Self.size, weight: .regular)
        if checked {
            image = UIImage(systemName: "checkmark.circle.fill",
                            withConfiguration: cfg.applying(UIImage.SymbolConfiguration(paletteColors: [.white, UIColor(Theme.blue)])))
        } else {
            image = UIImage(systemName: "circle", withConfiguration: cfg)?
                .withTintColor(UIColor.systemGray, renderingMode: .alwaysOriginal)
        }
        let body = NoteFonts.font(for: .init())
        bounds = CGRect(x: 0, y: (body.capHeight - Self.size) / 2, width: Self.size, height: Self.size)
    }
}

/// A photo placed inline in the note. `widthFraction` is how much of the line it fills.
final class ImageAttachment: NSTextAttachment {
    let id: UUID
    let original: UIImage
    var widthFraction: CGFloat

    init(id: UUID, image: UIImage, widthFraction: CGFloat) {
        self.id = id
        self.original = image
        self.widthFraction = widthFraction
        super.init(data: nil, ofType: nil)
    }
    required init?(coder: NSCoder) { fatalError("not coded") }

    func layout(containerWidth: CGFloat) {
        let w = max(60, (containerWidth * widthFraction).rounded())
        let aspect = original.size.height / max(1, original.size.width)
        let size = CGSize(width: w, height: (w * aspect).rounded())
        // Rounded corners baked into the drawn image, like Notes.
        image = UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 12).addClip()
            original.draw(in: CGRect(origin: .zero, size: size))
        }
        bounds = CGRect(origin: .zero, size: size)
    }
}

// MARK: - Fonts

enum NoteFonts {
    static func font(for f: RichNote.Format) -> UIFont {
        let (style, weight): (UIFont.TextStyle, UIFont.Weight) = {
            switch f.style {
            case .title: (.title1, .bold)
            case .heading: (.title2, .bold)
            case .subheading: (.title3, .semibold)
            case .body: (.body, f.bold ? .bold : .regular)
            }
        }()
        let size = UIFont.preferredFont(forTextStyle: style).pointSize
        var w = weight
        if f.bold && f.style != .body { w = .heavy }
        var font = UIFont.systemFont(ofSize: size, weight: w)
        if f.italic, let d = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            font = UIFont(descriptor: d, size: size)
        }
        return font
    }

    static func format(of attrs: [NSAttributedString.Key: Any]) -> RichNote.Format {
        var f = RichNote.Format()
        if let font = attrs[.font] as? UIFont {
            let sizes: [(RichNote.Style, CGFloat)] = [
                (.title, UIFont.preferredFont(forTextStyle: .title1).pointSize),
                (.heading, UIFont.preferredFont(forTextStyle: .title2).pointSize),
                (.subheading, UIFont.preferredFont(forTextStyle: .title3).pointSize),
                (.body, UIFont.preferredFont(forTextStyle: .body).pointSize),
            ]
            f.style = sizes.min { abs($0.1 - font.pointSize) < abs($1.1 - font.pointSize) }!.0
            let traits = font.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
            let weight = UIFont.Weight(rawValue: traits?[.weight] as? CGFloat ?? 0)
            f.bold = f.style == .body ? weight >= .bold : weight >= .heavy
            f.italic = font.fontDescriptor.symbolicTraits.contains(.traitItalic)
        }
        f.underline = (attrs[.underlineStyle] as? Int ?? 0) != 0 && attrs[.link] == nil
        f.strikethrough = (attrs[.strikethroughStyle] as? Int ?? 0) != 0
        return f
    }

    static func attributes(_ f: RichNote.Format) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [.font: font(for: f), .foregroundColor: UIColor.label]
        if f.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if f.strikethrough { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return a
    }
}

// MARK: - Storage format

/// Saved form of a note body: runs of text with their format, links, checkboxes and
/// photo references (the photos themselves are NoteAttachment records).
struct NoteDoc: Codable {
    var v = 2
    var pieces: [Piece]

    struct Piece: Codable {
        var t: String?
        var f: RichNote.Format?
        var link: String?
        var img: UUID?
        var w: Double?
        var chk: Bool?
    }

    static func encode(_ text: NSAttributedString) -> Data? {
        var pieces: [Piece] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attrs, range, _ in
            if let c = attrs[.attachment] as? CheckboxAttachment {
                pieces.append(Piece(chk: c.checked))
            } else if let i = attrs[.attachment] as? ImageAttachment {
                pieces.append(Piece(img: i.id, w: i.widthFraction))
            } else {
                let s = (text.string as NSString).substring(with: range)
                let link = (attrs[.link] as? URL)?.absoluteString ?? attrs[.link] as? String
                pieces.append(Piece(t: s, f: NoteFonts.format(of: attrs), link: link))
            }
        }
        return try? JSONEncoder().encode(NoteDoc(pieces: pieces))
    }

    static func decode(_ data: Data?, images: [UUID: UIImage]) -> NSMutableAttributedString? {
        guard let data, let doc = try? JSONDecoder().decode(NoteDoc.self, from: data), doc.v == 2 else { return nil }
        let out = NSMutableAttributedString()
        let body = NoteFonts.attributes(.init())
        for p in doc.pieces {
            if let chk = p.chk {
                out.append(NSAttributedString(attachment: CheckboxAttachment(checked: chk)))
                out.addAttributes(body, range: NSRange(location: out.length - 1, length: 1))
            } else if let id = p.img, let image = images[id] {
                out.append(NSAttributedString(attachment: ImageAttachment(id: id, image: image, widthFraction: p.w ?? 1)))
            } else if let t = p.t {
                var a = NoteFonts.attributes(p.f ?? .init())
                if let link = p.link, let url = URL(string: link) { a[.link] = url }
                out.append(NSAttributedString(string: t, attributes: a))
            }
        }
        return out
    }

    /// Plain text for search, previews and the Watch.
    static func plain(_ text: NSAttributedString) -> String {
        var s = ""
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attrs, range, _ in
            if let c = attrs[.attachment] as? CheckboxAttachment { s += c.checked ? "●" : "○" }
            else if attrs[.attachment] is ImageAttachment { }
            else { s += (text.string as NSString).substring(with: range) }
        }
        return s
    }
}

// MARK: - Controller

/// Owns the UITextView and implements the Apple Notes behaviours: checklists you tap,
/// lists that continue on Return, links, inline photos and paragraph styles.
@MainActor
final class NoteTextController: NSObject, ObservableObject, UITextViewDelegate, UIGestureRecognizerDelegate {
    let textView = UITextView()
    @Published var isEditing = false
    @Published var version = 0
    /// True once the user has actually changed the note in this session. Nothing is
    /// saved before that, so opening a note can never overwrite it.
    private(set) var userEdited = false
    var containerWidth: CGFloat = 0
    var onChange: (() -> Void)?
    var onImageTap: ((ImageAttachment) -> Void)?

    override init() {
        super.init()
        let tv = textView
        tv.backgroundColor = .clear
        tv.isScrollEnabled = false
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.adjustsFontForContentSizeCategory = true
        tv.isEditable = false            // editable only while focused, so links are tappable
        tv.isSelectable = true
        tv.dataDetectorTypes = [.link]
        tv.linkTextAttributes = [.foregroundColor: UIColor(Theme.blue), .underlineStyle: NSUnderlineStyle.single.rawValue]
        tv.typingAttributes = NoteFonts.attributes(.init())
        tv.tintColor = UIColor(Theme.blue)
        tv.delegate = self
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        tv.addGestureRecognizer(tap)
        // Like Notes: swipe a list item right to indent it, left to outdent.
        for dir in [UISwipeGestureRecognizer.Direction.right, .left] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
            swipe.direction = dir
            swipe.delegate = self
            tv.addGestureRecognizer(swipe)
        }
    }

    func load(_ text: NSAttributedString) {
        textView.attributedText = text
        applyIndents()
        relayoutImages()
        version += 1
    }

    var attributedText: NSAttributedString { textView.attributedText }

    func beginEditing(at index: Int? = nil) {
        textView.isEditable = true
        textView.becomeFirstResponder()
        if let index { textView.selectedRange = NSRange(location: min(index, textView.attributedText.length), length: 0) }
    }

    func endEditing() {
        setFormatPanel(false)
        textView.resignFirstResponder()
    }

    /// Like Notes: the format panel takes the keyboard's place while the text view keeps
    /// focus, so the cursor and selection stay exactly where they were.
    func setFormatPanel(_ on: Bool) {
        let wantsPanel = on && textView.isFirstResponder
        guard (textView.inputView != nil) != wantsPanel else { return }
        textView.inputView = wantsPanel ? UIView(frame: .zero) : nil
        textView.reloadInputViews()
    }

    func relayoutImages() {
        guard containerWidth > 0 else { return }
        let text = textView.attributedText ?? NSAttributedString()
        var changed = false
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let img = value as? ImageAttachment, img.bounds.width != (containerWidth * img.widthFraction).rounded() {
                img.layout(containerWidth: containerWidth)
                changed = true
            }
        }
        if changed {
            textView.layoutManager.invalidateLayout(forCharacterRange: NSRange(location: 0, length: text.length), actualCharacterRange: nil)
            textView.setNeedsLayout()
        }
    }

    // MARK: Delegate

    func textViewDidBeginEditing(_ textView: UITextView) { isEditing = true }

    func textViewDidEndEditing(_ textView: UITextView) {
        isEditing = false
        textView.isEditable = false
        detectLinks()
    }

    func textViewDidChange(_ textView: UITextView) {
        if textView.markedTextRange == nil { applyIndents() }
        version += 1
        userEdited = true
        onChange?()
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        let ns = textView.attributedText.string as NSString
        let para = ns.paragraphRange(for: NSRange(location: range.location, length: 0))
        let prefix = listPrefix(atParagraphStart: para.location)

        if text == "\n", let prefix {
            let content = para.length - prefix.length - (ns.substring(with: para).hasSuffix("\n") ? 1 : 0)
            if content <= 0 {
                if prefix.indent > 0 {
                    // Return on an empty indented item moves it back a level, like Notes.
                    replace(NSRange(location: para.location, length: 1), with: NSAttributedString(), caret: range.location - 1)
                } else {
                    // Return on an empty item ends the list.
                    replace(NSRange(location: para.location, length: prefix.length), with: NSAttributedString(), caret: para.location)
                }
            } else {
                let marker = makeMarker(prefix.kind, number: prefix.number + 1)
                let insert = NSMutableAttributedString(string: "\n" + String(repeating: "\t", count: prefix.indent),
                                                       attributes: textView.typingAttributes)
                insert.append(marker)
                replace(range, with: insert, caret: range.location + insert.length)
            }
            return false
        }
        // Typing "- " or "* " at the start of a line starts a list, like Notes.
        // ("1. " is already read as a numbered item.)
        if text == " ", range.length == 0, prefix == nil {
            let start = para.location + indentLevel(atParagraphStart: para.location)
            let typed = ns.substring(with: NSRange(location: start, length: max(0, range.location - start)))
            let kind: RichNote.ListKind? = typed == "-" ? .dash : typed == "*" ? .bullet : nil
            if let kind {
                let marker = makeMarker(kind, number: 1)
                replace(NSRange(location: start, length: (typed as NSString).length), with: marker,
                        caret: start + marker.length)
                return false
            }
        }
        // Backspace right after a list marker removes the marker.
        if text.isEmpty, range.length == 1, let prefix, range.location == para.location + prefix.length - 1 {
            let start = para.location + prefix.indent
            replace(NSRange(location: start, length: prefix.length - prefix.indent), with: NSAttributedString(), caret: start)
            return false
        }
        return true
    }

    // MARK: Taps (checkboxes, photos, starting to edit)

    nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        !(g is UISwipeGestureRecognizer)
    }

    /// The indent swipe only listens to touches that start on a list line …
    nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard g is UISwipeGestureRecognizer else { return true }
        return MainActor.assumeIsolated { listLine(at: touch.location(in: textView)) != nil }
    }

    /// … and there it beats the system's swipe-back, which waits for it to fail.
    nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard g is UISwipeGestureRecognizer else { return false }
        return MainActor.assumeIsolated { other.view !== textView && !(other.view is UIScrollView) && other is UIPanGestureRecognizer }
    }

    /// The paragraph under a point, if it's a list item.
    private func listLine(at point: CGPoint) -> (para: NSRange, prefix: Prefix)? {
        let ns = textView.attributedText.string as NSString
        guard ns.length > 0, let pos = textView.closestPosition(to: point) else { return nil }
        let idx = min(textView.offset(from: textView.beginningOfDocument, to: pos), ns.length - 1)
        let para = ns.paragraphRange(for: NSRange(location: idx, length: 0))
        guard let prefix = listPrefix(atParagraphStart: para.location) else { return nil }
        // Only when the touch is actually on that line, not in the empty space below the text.
        let used = textView.layoutManager.usedRect(for: textView.textContainer)
        guard point.y <= used.maxY + 8 else { return nil }
        return (para, prefix)
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        let point = g.location(in: textView)
        let text = textView.attributedText ?? NSAttributedString()
        guard let pos = textView.closestPosition(to: point) else { beginEditing(); return }
        let idx = textView.offset(from: textView.beginningOfDocument, to: pos)
        for i in [idx, idx - 1] where i >= 0 && i < text.length {
            let r = NSRange(location: i, length: 1)
            guard let start = textView.position(from: textView.beginningOfDocument, offset: i),
                  let end = textView.position(from: start, offset: 1),
                  let tr = textView.textRange(from: start, to: end) else { continue }
            let line = textView.firstRect(for: tr)
            if let img = text.attribute(.attachment, at: i, effectiveRange: nil) as? ImageAttachment {
                // The photo sits on the line's baseline, so its frame grows upward from there.
                let frame = CGRect(x: line.minX, y: line.maxY - img.bounds.height - 8,
                                   width: img.bounds.width, height: img.bounds.height + 8).insetBy(dx: -4, dy: -4)
                if frame.contains(point) { onImageTap?(img); return }
                continue
            }
            guard line.insetBy(dx: -8, dy: -6).contains(point) else { continue }
            if let box = text.attribute(.attachment, at: i, effectiveRange: nil) as? CheckboxAttachment {
                toggle(box, at: r)
                return
            }
        }
        if !textView.isFirstResponder {
            if idx < text.length, text.attribute(.link, at: idx, effectiveRange: nil) != nil { return }  // let the link open
            beginEditing(at: idx)
        }
    }

    @objc private func handleSwipe(_ g: UISwipeGestureRecognizer) {
        guard let (para, prefix) = listLine(at: g.location(in: textView)) else { return }
        let caret = textView.selectedRange.location
        let onThisLine = caret >= para.location
        if g.direction == .right {
            guard prefix.indent < 4 else { return }
            let tab = NSAttributedString(string: "\t", attributes: NoteFonts.attributes(.init()))
            replace(NSRange(location: para.location, length: 0), with: tab, caret: onThisLine ? caret + 1 : caret)
        } else {
            guard prefix.indent > 0 else { return }
            replace(NSRange(location: para.location, length: 1), with: NSAttributedString(),
                    caret: onThisLine && caret > para.location ? caret - 1 : caret)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func toggle(_ box: CheckboxAttachment, at range: NSRange) {
        let selection = textView.selectedRange
        box.checked.toggle()
        box.refresh()
        let m = NSMutableAttributedString(attributedString: textView.attributedText)
        // Done items are dimmed, like Notes.
        let para = (m.string as NSString).paragraphRange(for: range)
        let rest = NSRange(location: range.location + 1, length: max(0, NSMaxRange(para) - range.location - 1))
        m.addAttribute(.foregroundColor, value: box.checked ? UIColor.secondaryLabel : UIColor.label, range: rest)
        textView.attributedText = m
        textView.selectedRange = selection
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        version += 1
        userEdited = true
        onChange?()
    }

    // MARK: Lists

    /// A line's list marker. `indent` is the number of leading tabs (nesting level);
    /// `length` covers the tabs and the marker.
    struct Prefix { var kind: RichNote.ListKind; var length: Int; var number = 0; var indent = 0 }

    func indentLevel(atParagraphStart start: Int) -> Int {
        let ns = textView.attributedText.string as NSString
        var i = start
        while i < ns.length, ns.character(at: i) == 9 { i += 1 }
        return i - start
    }

    func listPrefix(atParagraphStart start: Int) -> Prefix? {
        let text = textView.attributedText ?? NSAttributedString()
        let indent = indentLevel(atParagraphStart: start)
        let at = start + indent
        guard at < text.length else { return nil }
        if text.attribute(.attachment, at: at, effectiveRange: nil) is CheckboxAttachment {
            let hasSpace = at + 1 < text.length && (text.string as NSString).substring(with: NSRange(location: at + 1, length: 1)) == " "
            return Prefix(kind: .checklist, length: indent + (hasSpace ? 2 : 1), indent: indent)
        }
        let line = (text.string as NSString).substring(from: at).prefix { $0 != "\n" }
        if line.hasPrefix("• ") { return Prefix(kind: .bullet, length: indent + 2, indent: indent) }
        if line.hasPrefix("– ") { return Prefix(kind: .dash, length: indent + 2, indent: indent) }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count <= 3, line.dropFirst(digits.count).hasPrefix(". "), let n = Int(digits) {
            return Prefix(kind: .numbered, length: indent + digits.count + 2, number: n, indent: indent)
        }
        return nil
    }

    static let indentStep: CGFloat = 28

    /// Each level is one tab. Wrapped lines of a list item line up under its text.
    func applyIndents() {
        let ts = textView.textStorage
        let ns = ts.string as NSString
        var loc = 0
        ts.beginEditing()
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            let indent = indentLevel(atParagraphStart: para.location)
            var head = CGFloat(indent) * Self.indentStep
            if let p = listPrefix(atParagraphStart: para.location) {
                let marker = ts.attributedSubstring(from: NSRange(location: para.location + indent, length: p.length - indent))
                head += ceil(marker.size().width)
            }
            let current = ts.attribute(.paragraphStyle, at: para.location, effectiveRange: nil) as? NSParagraphStyle
            if current?.headIndent != head || current?.defaultTabInterval != Self.indentStep {
                let style = NSMutableParagraphStyle()
                style.tabStops = []
                style.defaultTabInterval = Self.indentStep
                style.headIndent = head
                ts.addAttribute(.paragraphStyle, value: style, range: para)
            }
            loc = NSMaxRange(para)
        }
        ts.endEditing()
    }

    func makeMarker(_ kind: RichNote.ListKind, number: Int) -> NSAttributedString {
        let attrs = NoteFonts.attributes(.init())
        switch kind {
        case .checklist:
            let m = NSMutableAttributedString(attachment: CheckboxAttachment(checked: false))
            m.addAttributes(attrs, range: NSRange(location: 0, length: 1))
            m.append(NSAttributedString(string: " ", attributes: attrs))
            return m
        default:
            return NSAttributedString(string: kind.marker(number: number), attributes: attrs)
        }
    }

    /// Adds the list to the current line, switches it to this kind, or removes it.
    func toggleList(_ kind: RichNote.ListKind) {
        if !textView.isFirstResponder { beginEditing(at: textView.attributedText.length) }
        let ns = textView.attributedText.string as NSString
        let para = ns.paragraphRange(for: NSRange(location: textView.selectedRange.location, length: 0))
        let existing = listPrefix(atParagraphStart: para.location)
        let start = para.location + indentLevel(atParagraphStart: para.location)
        let caret = textView.selectedRange.location
        if let existing {
            let r = NSRange(location: start, length: existing.length - existing.indent)
            if existing.kind == kind {
                replace(r, with: NSAttributedString(), caret: max(start, caret - r.length))
            } else {
                let marker = makeMarker(kind, number: 1)
                replace(r, with: marker, caret: max(start + marker.length, caret - r.length + marker.length))
            }
        } else {
            let marker = makeMarker(kind, number: 1)
            replace(NSRange(location: start, length: 0), with: marker, caret: max(caret, start) + marker.length)
        }
    }

    /// Edits in place and tells the keyboard, so auto-capitalisation and suggestions
    /// follow the new text (e.g. a capital letter after Return adds a list marker).
    private func replace(_ range: NSRange, with s: NSAttributedString, caret: Int) {
        let typing = textView.typingAttributes
        textView.inputDelegate?.selectionWillChange(textView)
        textView.inputDelegate?.textWillChange(textView)
        textView.textStorage.replaceCharacters(in: range, with: s)
        applyIndents()
        textView.selectedRange = NSRange(location: min(caret, textView.textStorage.length), length: 0)
        textView.inputDelegate?.textDidChange(textView)
        textView.inputDelegate?.selectionDidChange(textView)
        textView.typingAttributes = typing
        version += 1
        userEdited = true
        onChange?()
    }

    // MARK: Formatting

    var currentFormat: RichNote.Format {
        let r = textView.selectedRange
        if r.length > 0, r.location < textView.attributedText.length {
            return NoteFonts.format(of: textView.attributedText.attributes(at: r.location, effectiveRange: nil))
        }
        return NoteFonts.format(of: textView.typingAttributes)
    }

    func apply(_ change: RichNote.Change) {
        let m = NSMutableAttributedString(attributedString: textView.attributedText)
        var range = textView.selectedRange
        // Paragraph styles apply to whole lines; character styles to the selection.
        if case .style = change { range = (m.string as NSString).paragraphRange(for: range) }
        func transform(_ f: inout RichNote.Format) {
            switch change {
            case .style(let s): f.style = s
            case .bold: f.bold.toggle()
            case .italic: f.italic.toggle()
            case .underline: f.underline.toggle()
            case .strikethrough: f.strikethrough.toggle()
            }
        }
        if range.length > 0 {
            m.enumerateAttributes(in: range) { attrs, r, _ in
                if attrs[.attachment] != nil { return }
                var f = NoteFonts.format(of: attrs)
                transform(&f)
                var new = NoteFonts.attributes(f)
                if let link = attrs[.link] { new[.link] = link }
                if let color = attrs[.foregroundColor] { new[.foregroundColor] = color }
                m.setAttributes(new, range: r)
            }
            let sel = textView.selectedRange
            textView.attributedText = m
            textView.selectedRange = sel
        }
        var f = NoteFonts.format(of: textView.typingAttributes)
        transform(&f)
        textView.typingAttributes = NoteFonts.attributes(f)
        version += 1
        userEdited = true
        onChange?()
    }

    // MARK: Links

    /// Turns the selection into a link, or inserts the address as a link at the caret.
    func addLink(_ url: URL, title: String?) {
        let m = NSMutableAttributedString(attributedString: textView.attributedText)
        let r = textView.selectedRange
        if r.length > 0 {
            m.addAttribute(.link, value: url, range: r)
            textView.attributedText = m
            textView.selectedRange = NSRange(location: NSMaxRange(r), length: 0)
        } else {
            var a = textView.typingAttributes
            a[.link] = url
            let s = NSAttributedString(string: (title?.isEmpty == false ? title! : url.absoluteString), attributes: a)
            m.insert(s, at: r.location)
            textView.attributedText = m
            textView.selectedRange = NSRange(location: r.location + s.length, length: 0)
        }
        var t = textView.typingAttributes
        t[.link] = nil
        textView.typingAttributes = t
        version += 1
        userEdited = true
        onChange?()
    }

    var selectedText: String {
        let r = textView.selectedRange
        guard r.length > 0 else { return "" }
        return (textView.attributedText.string as NSString).substring(with: r)
    }

    /// Pasted or typed web addresses become tappable links.
    func detectLinks() {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return }
        let m = NSMutableAttributedString(attributedString: textView.attributedText)
        var changed = false
        detector.enumerateMatches(in: m.string, range: NSRange(location: 0, length: m.length)) { match, _, _ in
            guard let match, let url = match.url,
                  m.attribute(.link, at: match.range.location, effectiveRange: nil) == nil else { return }
            m.addAttribute(.link, value: url, range: match.range)
            changed = true
        }
        // Only linkify text the user just typed, so opening a note never rewrites it.
        if changed && userEdited {
            textView.attributedText = m
            version += 1
            onChange?()
        }
    }

    // MARK: Images

    func insertImage(id: UUID, image: UIImage) {
        let m = NSMutableAttributedString(attributedString: textView.attributedText)
        var loc = textView.selectedRange.location
        if !textView.isFirstResponder { loc = m.length }
        let att = ImageAttachment(id: id, image: image, widthFraction: 1)
        att.layout(containerWidth: max(containerWidth, 200))
        let insert = NSMutableAttributedString()
        let body = NoteFonts.attributes(.init())
        // Photos sit on their own line, with an empty line after so you can keep typing.
        if loc > 0, (m.string as NSString).substring(with: NSRange(location: loc - 1, length: 1)) != "\n" {
            insert.append(NSAttributedString(string: "\n", attributes: body))
        }
        insert.append(NSAttributedString(attachment: att))
        insert.append(NSAttributedString(string: "\n", attributes: body))
        m.insert(insert, at: loc)
        textView.attributedText = m
        textView.selectedRange = NSRange(location: loc + insert.length, length: 0)
        textView.typingAttributes = body
        version += 1
        userEdited = true
        onChange?()
    }

    func resize(_ img: ImageAttachment, to fraction: CGFloat) {
        img.widthFraction = fraction
        img.layout(containerWidth: containerWidth)
        let m = NSMutableAttributedString(attributedString: textView.attributedText)
        textView.attributedText = m   // re-lay out with the new size
        version += 1
        userEdited = true
        onChange?()
    }

    func remove(_ img: ImageAttachment) {
        let m = NSMutableAttributedString(attributedString: textView.attributedText)
        var target: NSRange?
        m.enumerateAttribute(.attachment, in: NSRange(location: 0, length: m.length)) { v, r, stop in
            if (v as? ImageAttachment) === img { target = r; stop.pointee = true }
        }
        guard var r = target else { return }
        if NSMaxRange(r) < m.length, (m.string as NSString).substring(with: NSRange(location: NSMaxRange(r), length: 1)) == "\n" {
            r.length += 1
        }
        m.deleteCharacters(in: r)
        textView.attributedText = m
        version += 1
        userEdited = true
        onChange?()
    }
}

// MARK: - SwiftUI wrapper

struct NoteTextView: UIViewRepresentable {
    @ObservedObject var controller: NoteTextController

    func makeUIView(context: Context) -> UITextView { controller.textView }
    func updateUIView(_ uiView: UITextView, context: Context) { _ = controller.version }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        if abs(controller.containerWidth - width) > 0.5 {
            controller.containerWidth = width
            controller.relayoutImages()
        }
        let h = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: max(h, 44))
    }
}

/// Camera capture for "Take Photo".
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
