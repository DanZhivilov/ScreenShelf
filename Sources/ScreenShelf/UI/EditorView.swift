import AppKit
import SwiftUI

/// Editor window: the screenshot in the center, a glass toolbar at the bottom.
struct EditorView: View {
    static let minSize = CGSize(width: 1120, height: 600)

    let model: EditorModel
    @Environment(AppState.self) private var state
    @FocusState private var textFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass

    var body: some View {
        VStack(spacing: 0) {
            canvas
            if let error = model.errorText {
                Text(error.text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(.bottom, 8)
            } else if let note = model.note {
                Label(note.text, systemImage: "checkmark.shield")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
            }
            // Settings of the tool are above the tools, so nothing jumps when the tool changes.
            GlassEffectContainer(spacing: 10) { options }
                .frame(height: 40)
                .padding(.bottom, 10)
            toolbar
        }
        .frame(minWidth: Self.minSize.width, minHeight: Self.minSize.height)
        .background(Color(nsColor: .underPageBackgroundColor))
        .onChange(of: model.isTyping) { _, typing in
            if typing {
                DispatchQueue.main.async { textFocused = true }
            } else {
                textFocused = false
            }
        }
    }

    // MARK: Canvas

    /// Layout on the canvas (in window points).
    private struct Layout {
        /// The whole composition (with the background, if shown).
        let frame: CGRect
        /// The visible part of the screenshot on screen.
        let image: CGRect
        /// Which part of the screenshot is visible (pixels).
        let visible: CGRect
        /// Window points per image pixel.
        let scale: CGFloat
        let cornerRadius: CGFloat
        let showsBackground: Bool

        /// Image pixel → window point.
        func point(_ pixel: CGPoint) -> CGPoint {
            CGPoint(x: image.minX + (pixel.x - visible.minX) * scale,
                    y: image.minY + (pixel.y - visible.minY) * scale)
        }
    }

    private func layout(in size: CGSize) -> Layout {
        let visible = model.visibleRect
        let showsBackground = model.background != nil && model.tool != .crop
        let padding = showsBackground ? Beautifier.padding(for: visible.size) : 0
        let total = CGSize(width: visible.width + padding * 2, height: visible.height + padding * 2)
        let natural = CGSize(width: total.width / model.density, height: total.height / model.density)
        guard natural.width > 0, natural.height > 0, size.width > 0, size.height > 0 else {
            return Layout(frame: .zero, image: .zero, visible: visible, scale: 0, cornerRadius: 0, showsBackground: false)
        }
        // Fit in the center, never larger than the real size.
        let factor = min(1, size.width / natural.width, size.height / natural.height)
        let frame = CGRect(
            x: (size.width - natural.width * factor) / 2,
            y: (size.height - natural.height * factor) / 2,
            width: natural.width * factor,
            height: natural.height * factor
        )
        let scale = frame.width / total.width
        let image = CGRect(
            x: frame.minX + padding * scale,
            y: frame.minY + padding * scale,
            width: visible.width * scale,
            height: visible.height * scale
        )
        let radius = showsBackground ? Beautifier.radius(for: visible.size) * scale : 0
        return Layout(frame: frame, image: image, visible: visible, scale: scale,
                      cornerRadius: radius, showsBackground: showsBackground)
    }

    private var canvas: some View {
        GeometryReader { geometry in
            let place = layout(in: geometry.size)
            let annotations = model.annotations
            let patches = model.patches
            let draft = model.draft
            let editingID = model.textEditing?.id
            let selectedBounds = model.tool == .select ? model.selected?.bounds : nil
            let cropDraft = model.tool == .crop ? model.cropDraft : nil
            let fullRect = model.fullRect
            let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)?.cgColor ?? CGColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
            let shadowPadding = Beautifier.padding(for: place.visible.size)

            ZStack(alignment: .topLeading) {
                if place.showsBackground, let style = model.background {
                    Rectangle()
                        .fill(LinearGradient(
                            colors: style.colors.map { Color(red: $0.0, green: $0.1, blue: $0.2) },
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: place.frame.width, height: place.frame.height)
                        .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
                        .offset(x: place.frame.minX, y: place.frame.minY)
                }

                Image(nsImage: model.baseImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: model.pixelSize.width * place.scale, height: model.pixelSize.height * place.scale)
                    .offset(x: -place.visible.minX * place.scale, y: -place.visible.minY * place.scale)
                    .frame(width: place.image.width, height: place.image.height, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: place.cornerRadius, style: .continuous))
                    .shadow(
                        color: .black.opacity(place.showsBackground ? 0.4 : 0.3),
                        radius: place.showsBackground ? shadowPadding * place.scale * 0.22 : 22,
                        y: place.showsBackground ? shadowPadding * place.scale * 0.12 : 8
                    )
                    .offset(x: place.image.minX, y: place.image.minY)

                Canvas { context, _ in
                    guard place.scale > 0 else { return }
                    context.withCGContext { cg in
                        cg.translateBy(x: place.image.minX, y: place.image.minY)
                        cg.scaleBy(x: place.scale, y: place.scale)
                        cg.translateBy(x: -place.visible.minX, y: -place.visible.minY)
                        let rounded = place.cornerRadius / place.scale
                        cg.addPath(CGPath(roundedRect: place.visible, cornerWidth: rounded,
                                          cornerHeight: rounded, transform: nil))
                        cg.clip()

                        for annotation in annotations where annotation.id != editingID {
                            if annotation.isBlur {
                                if let patch = patches[annotation.id] {
                                    AnnotationPainter.drawPatch(patch.image, at: patch.rect, in: cg)
                                } else if case let .blur(rect, _, _) = annotation.shape {
                                    AnnotationPainter.drawMarquee(rect, scale: place.scale, in: cg)
                                }
                            } else {
                                AnnotationPainter.draw(annotation, in: cg, shadowScale: place.scale)
                            }
                        }
                        if let draft {
                            if case let .blur(rect, _, _) = draft.shape {
                                AnnotationPainter.drawMarquee(rect, scale: place.scale, in: cg)
                            } else {
                                AnnotationPainter.draw(draft, in: cg, shadowScale: place.scale)
                            }
                        }
                        if let selectedBounds {
                            AnnotationPainter.drawSelection(selectedBounds, color: accent, scale: place.scale, in: cg)
                        }
                        if let cropDraft {
                            AnnotationPainter.drawCropOverlay(cropDraft, bounds: fullRect, scale: place.scale, in: cg)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard place.scale > 0, !model.saving else { return }
                        model.drag(
                            at: imagePoint(value.location, place: place),
                            start: imagePoint(value.startLocation, place: place),
                            tolerance: 8 / place.scale
                        )
                    }
                    .onEnded { _ in
                        model.dragEnded()
                    }
            )
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    cursor.set()
                case .ended:
                    NSCursor.arrow.set()
                }
            }
            .overlay(alignment: .topLeading) {
                if let editing = model.textEditing, place.scale > 0 {
                    textField(editing, place: place)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    /// Text field right on the screenshot, with the same font, color and size as the result.
    private func textField(_ editing: TextEditing, place: Layout) -> some View {
        let origin = place.point(editing.point)
        let font = AnnotationPainter.font(size: max(editing.size * place.scale, 6))
        return TextField(tr("Текст", "Text"), text: Binding(get: { model.textDraft }, set: { model.textDraft = $0 }))
            .textFieldStyle(.plain)
            .font(Font(font as CTFont))
            .foregroundStyle(Color(cgColor: editing.ink.cgColor))
            .shadow(color: .black.opacity(0.3), radius: editing.size * place.scale * 0.09)
            .fixedSize()
            .focused($textFocused)
            .onSubmit { model.commitText() }
            .onExitCommand { model.commitText() }
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            )
            .offset(x: origin.x - 4, y: origin.y)
    }

    private var cursor: NSCursor {
        switch model.tool {
        case .select: return .arrow
        case .text: return .iBeam
        default: return .crosshair
        }
    }

    /// Window point → image pixel (clamped to the edges).
    private func imagePoint(_ location: CGPoint, place: Layout) -> CGPoint {
        let x = (location.x - place.image.minX) / place.scale + place.visible.minX
        let y = (location.y - place.image.minY) / place.scale + place.visible.minY
        return CGPoint(
            x: min(max(x, place.visible.minX), place.visible.maxX),
            y: min(max(y, place.visible.minY), place.visible.maxY)
        )
    }

    // MARK: Toolbar

    /// Single-letter keys are off while typing text.
    private func shortcut(_ key: Character) -> KeyboardShortcut? {
        model.isTyping ? nil : KeyboardShortcut(KeyEquivalent(key), modifiers: [])
    }

    /// "Done" was pressed and still works. "Cancel" is available meanwhile.
    private var isSaving: Bool { model.saving || (model.isFinishing && model.tool != .crop) }

    private static let barHeight: CGFloat = 48

    private var toolbar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    ForEach(EditorTool.allCases) { tool in
                        EditorIconButton(
                            symbol: tool.symbol,
                            caption: tool.caption,
                            selected: model.tool == tool,
                            help: "\(tool.title) — \(String(tool.key).uppercased())",
                            highlight: glass
                        ) {
                            model.tool = tool
                        }
                        .keyboardShortcut(shortcut(tool.key))
                    }
                }
                .glassGroup("tools", in: glass, height: Self.barHeight)

                Button {
                    model.addPrivateBlurs()
                } label: {
                    Label {
                        Text(tr("Скрыть личное", "Hide Private Info"))
                    } icon: {
                        ZStack {
                            Image(systemName: "eye.slash").opacity(model.findingPrivate ? 0 : 1)
                            if model.findingPrivate { ProgressView().controlSize(.small) }
                        }
                    }
                }
                .buttonStyle(.glass)
                .fixedSize()
                .disabled(model.findingPrivate || model.saving)
                .help(tr("Найти и скрыть карты, телефоны, почты, суммы и токены", "Find and hide cards, phones, emails, amounts and tokens"))

                Spacer(minLength: 0)

                if model.tool != .crop {
                    backgroundPicker.glassGroup("background", in: glass, height: Self.barHeight)
                }

                HStack(spacing: 2) {
                    EditorIconButton(symbol: "arrow.uturn.backward", selected: false, help: tr("Отменить — ⌘Z", "Undo — ⌘Z")) {
                        model.undo()
                    }
                    .keyboardShortcut(model.isTyping ? nil : KeyboardShortcut("z", modifiers: .command))
                    .disabled(!model.canUndo)

                    EditorIconButton(symbol: "arrow.uturn.forward", selected: false, help: tr("Повторить — ⇧⌘Z", "Redo — ⇧⌘Z")) {
                        model.redo()
                    }
                    .keyboardShortcut(model.isTyping ? nil : KeyboardShortcut("z", modifiers: [.command, .shift]))
                    .disabled(!model.canRedo)
                }
                .glassGroup("history", in: glass, height: Self.barHeight)

                Button(tr("Отмена", "Cancel")) {
                    if model.tool == .crop {
                        model.cancelCrop()
                    } else {
                        state.cancelEditing(model)
                    }
                }
                .buttonStyle(.glass)
                .fixedSize()
                .keyboardShortcut(model.isTyping ? nil : KeyboardShortcut.cancelAction)

                Button {
                    if model.tool == .crop {
                        model.finishCrop()
                    } else {
                        state.finishEditing(model)
                    }
                } label: {
                    ZStack {
                        Text(model.tool == .crop ? tr("Обрезать", "Crop") : tr("Готово", "Done")).opacity(isSaving ? 0 : 1)
                        if isSaving {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .buttonStyle(.glassProminent)
                .fixedSize()
                .keyboardShortcut(model.isTyping ? nil : KeyboardShortcut.defaultAction)
                .disabled(isSaving)
                .help(model.isFinishing && model.findingPrivate ? tr("Ищу личное, потом сохраню", "Looking for private info, then saving") : "")
            }
            .buttonBorderShape(.capsule)
            .controlSize(.extraLarge)
        }
        // Capsules morph when the tool or the selected edit changes.
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: model.tool)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: model.selected?.id)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    /// Background right in the editor: none or one of four gradients, visible at once.
    private var backgroundPicker: some View {
        HStack(spacing: 4) {
            EditorBackgroundDot(style: nil, selected: model.background == nil) {
                model.setBackground(nil)
            }
            ForEach(BeautyStyle.allCases) { style in
                EditorBackgroundDot(style: style, selected: model.background == style) {
                    model.setBackground(style)
                }
            }
        }
    }

    /// Settings of the current tool (or the selected edit).
    @ViewBuilder
    private var options: some View {
        switch model.tool {
        case .blur:
            blurOptions.padding(.horizontal, 6).glassGroup("options", in: glass)
        case .crop:
            Button(tr("Сбросить", "Reset")) { model.resetCrop() }
                .buttonStyle(.glass)
                .glassEffectID("options", in: glass)
            hint(tr("Тяни углы и края. С Shift — квадрат.", "Drag the corners or edges. Hold Shift for a square."))
        case .select:
            if let selected = model.selected {
                HStack(spacing: 8) {
                    if selected.isBlur {
                        blurOptions
                    } else {
                        inkOptions(activeInk: selected.ink)
                    }
                    EditorIconButton(symbol: "trash", selected: false, help: tr("Удалить — ⌫", "Delete — ⌫")) {
                        model.deleteSelected()
                    }
                    .keyboardShortcut(model.isTyping ? nil : KeyboardShortcut(.delete, modifiers: []))
                }
                .padding(.leading, 6)
                .glassGroup("options", in: glass)
            }
        default:
            inkOptions(activeInk: model.textEditing?.ink ?? model.ink).glassGroup("options", in: glass)
        }
    }

    private var blurOptions: some View {
        HStack(spacing: 12) {
            Picker(tr("Как скрывать", "Hide style"), selection: Binding(get: { model.blurKind }, set: { model.blurKind = $0 })) {
                ForEach(BlurKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.regular)
            .labelsHidden()
            .fixedSize()

            HStack(spacing: 6) {
                Image(systemName: "circle.dotted")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { model.blurStrength }, set: { model.blurStrength = $0 }), in: 0...1) { Text(tr("Сила", "Strength")) }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(minWidth: 50, idealWidth: 100, maxWidth: 100)
                Image(systemName: "circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            // A cover hides everything, so it has no strength.
            .disabled(model.blurKind == .cover)
            .opacity(model.blurKind == .cover ? 0.35 : 1)
            .help(tr("Сила: на максимуме — гладкое пятно", "Strength: at maximum, a smooth blur"))
        }
    }

    private func inkOptions(activeInk: InkColor) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(InkColor.allCases) { ink in
                    EditorColorDot(ink: ink, selected: activeInk == ink) {
                        model.chooseInk(ink)
                    }
                }
            }

            separator

            HStack(spacing: 2) {
                ForEach(InkWidth.allCases) { width in
                    EditorWidthButton(width: width, selected: model.inkWidth == width) {
                        model.chooseWidth(width)
                    }
                }
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private var separator: some View {
        Divider().frame(height: 20)
    }
}

// MARK: Toolbar elements

private struct EditorIconButton: View {
    let symbol: String
    /// A word under the icon, for the main tools.
    var caption: String?
    let selected: Bool
    let help: String
    /// Shared namespace: the highlight slides between buttons of a group.
    var highlight: Namespace.ID?
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: caption == nil ? 13 : 14, weight: .medium))
                    .frame(height: caption == nil ? nil : 16)
                if let caption {
                    Text(caption).font(.system(size: 10, weight: .medium)).fixedSize()
                }
            }
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                .padding(.horizontal, caption == nil ? 0 : 8)
                .frame(minWidth: caption == nil ? 32 : 46, minHeight: caption == nil ? 28 : 38)
                .background {
                    if selected {
                        if let highlight {
                            RoundedRectangle(cornerRadius: 19, style: .continuous)
                                .fill(Color.accentColor.opacity(0.18))
                                .matchedGeometryEffect(id: "tool-highlight", in: highlight)
                        } else {
                            Capsule().fill(Color.accentColor.opacity(0.18))
                        }
                    }
                }
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.3)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct EditorColorDot: View {
    let ink: InkColor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(cgColor: ink.cgColor))
                .frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
                .padding(3)
                .overlay(
                    Circle().strokeBorder(selected ? Color.primary.opacity(0.85) : Color.clear, lineWidth: 2)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(ink.title)
        .accessibilityLabel(ink.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct EditorBackgroundDot: View {
    let style: BeautyStyle?
    let selected: Bool
    let action: () -> Void

    private var title: String {
        guard let style else { return tr("Без фона", "No background") }
        return tr("Фон: \(style.title)", "Background: \(style.title)")
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if let style {
                    Circle().fill(LinearGradient(
                        colors: style.colors.map { Color(red: $0.0, green: $0.1, blue: $0.2) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                } else {
                    Circle().fill(Color.primary.opacity(0.08))
                    Image(systemName: "slash.circle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 18, height: 18)
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
            .padding(3)
            .overlay(
                Circle().strokeBorder(selected ? Color.primary.opacity(0.85) : Color.clear, lineWidth: 2)
            )
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct EditorWidthButton: View {
    let width: InkWidth
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color.primary.opacity(selected ? 0.9 : 0.55))
                .frame(width: width.dot, height: width.dot)
                .frame(width: 28, height: 28)
                .background(
                    Capsule()
                        .fill(selected ? Color.accentColor.opacity(0.18) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tr("Размер: \(width.title.lowercased())", "Size: \(width.title.lowercased())"))
        .accessibilityLabel(tr("Размер: \(width.title.lowercased())", "Size: \(width.title.lowercased())"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
