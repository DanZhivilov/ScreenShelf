import AppKit
import SwiftUI

/// Окно редактора: скрин по центру, снизу стеклянная панель инструментов.
struct EditorView: View {
    let model: EditorModel
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 0) {
            canvas
            if let error = model.errorText {
                Text(error)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(.bottom, 6)
            }
            toolbar
        }
        .frame(minWidth: 960, minHeight: 540)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    // MARK: Холст

    /// Расположение на холсте (в точках окна).
    private struct Layout {
        /// Вся композиция (с фоном, если он выбран).
        let frame: CGRect
        /// Сам скрин.
        let image: CGRect
        /// Точек окна на пиксель картинки.
        let scale: CGFloat
        let cornerRadius: CGFloat
    }

    private func layout(in size: CGSize) -> Layout {
        let pixel = model.pixelSize
        let padding = model.background == nil ? 0 : Beautifier.padding(for: pixel)
        let total = CGSize(width: pixel.width + padding * 2, height: pixel.height + padding * 2)
        let natural = CGSize(width: total.width / model.density, height: total.height / model.density)
        guard natural.width > 0, natural.height > 0, size.width > 0, size.height > 0 else {
            return Layout(frame: .zero, image: .zero, scale: 0, cornerRadius: 0)
        }
        // Вписываем по центру, не крупнее реального размера.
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
            width: pixel.width * scale,
            height: pixel.height * scale
        )
        let radius = model.background == nil ? 0 : Beautifier.radius(for: pixel) * scale
        return Layout(frame: frame, image: image, scale: scale, cornerRadius: radius)
    }

    private var canvas: some View {
        GeometryReader { geometry in
            let place = layout(in: geometry.size)
            let annotations = model.annotations
            let patches = model.patches
            let draft = model.draft
            let pixelSize = model.pixelSize
            let rounded = place.cornerRadius / max(place.scale, 0.0001)
            let shadowPadding = Beautifier.padding(for: pixelSize)

            ZStack(alignment: .topLeading) {
                if let style = model.background {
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
                    .frame(width: place.image.width, height: place.image.height)
                    .clipShape(RoundedRectangle(cornerRadius: place.cornerRadius, style: .continuous))
                    .shadow(
                        color: .black.opacity(model.background == nil ? 0.3 : 0.4),
                        radius: model.background == nil ? 22 : shadowPadding * place.scale * 0.22,
                        y: model.background == nil ? 8 : shadowPadding * place.scale * 0.12
                    )
                    .offset(x: place.image.minX, y: place.image.minY)

                Canvas { context, _ in
                    guard place.scale > 0 else { return }
                    context.withCGContext { cg in
                        cg.translateBy(x: place.image.minX, y: place.image.minY)
                        cg.scaleBy(x: place.scale, y: place.scale)
                        let bounds = CGRect(origin: .zero, size: pixelSize)
                        cg.addPath(CGPath(roundedRect: bounds, cornerWidth: rounded, cornerHeight: rounded, transform: nil))
                        cg.clip()

                        for annotation in annotations {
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
                        if model.draft == nil {
                            model.begin(at: imagePoint(value.startLocation, place: place))
                        }
                        model.move(to: imagePoint(value.location, place: place))
                    }
                    .onEnded { _ in
                        model.end()
                    }
            )
            .onHover { inside in
                if inside {
                    NSCursor.crosshair.push()
                } else {
                    NSCursor.pop()
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    /// Точка окна → пиксель картинки (с ограничением краями скрина).
    private func imagePoint(_ location: CGPoint, place: Layout) -> CGPoint {
        let x = (location.x - place.image.minX) / place.scale
        let y = (location.y - place.image.minY) / place.scale
        return CGPoint(
            x: min(max(x, 0), model.pixelSize.width),
            y: min(max(y, 0), model.pixelSize.height)
        )
    }

    // MARK: Панель

    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2) {
                ForEach(EditorTool.allCases) { tool in
                    EditorIconButton(
                        symbol: tool.symbol,
                        selected: model.tool == tool,
                        help: "\(tool.title) — \(String(tool.key).uppercased())"
                    ) {
                        model.tool = tool
                    }
                    .keyboardShortcut(KeyEquivalent(tool.key), modifiers: [])
                }
            }

            separator
            options
            Spacer(minLength: 12)

            backgroundPicker
            separator

            HStack(spacing: 2) {
                EditorIconButton(symbol: "arrow.uturn.backward", selected: false, help: "Отменить — ⌘Z") {
                    model.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.canUndo)

                EditorIconButton(symbol: "arrow.uturn.forward", selected: false, help: "Повторить — ⇧⌘Z") {
                    model.redo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
            }

            separator

            Button("Отмена") { state.closeEditor(model) }
                .keyboardShortcut(.cancelAction)

            Button {
                state.finishEditing(model)
            } label: {
                ZStack {
                    Text("Готово").opacity(model.saving ? 0 : 1)
                    if model.saving {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(minWidth: 56)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(model.saving)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassCard(cornerRadius: 16)
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    /// Фон прямо в редакторе: «без фона» и четыре градиента. Видно сразу.
    private var backgroundPicker: some View {
        HStack(spacing: 4) {
            EditorBackgroundDot(style: nil, selected: model.background == nil) {
                model.background = nil
            }
            ForEach(BeautyStyle.allCases) { style in
                EditorBackgroundDot(style: style, selected: model.background == style) {
                    model.background = style
                }
            }
        }
    }

    /// Настройки текущего инструмента.
    @ViewBuilder
    private var options: some View {
        if model.tool == .blur {
            Picker("", selection: Binding(get: { model.blurKind }, set: { model.blurKind = $0 })) {
                ForEach(BlurKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            HStack(spacing: 6) {
                Image(systemName: "circle.dotted")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { model.blurStrength }, set: { model.blurStrength = $0 }), in: 0...1)
                    .controlSize(.small)
                    .frame(width: 110)
                Image(systemName: "circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .help("Сила: на максимуме — гладкое пятно. Двигай сразу после выделения — область обновится")
        } else {
            HStack(spacing: 4) {
                ForEach(InkColor.allCases) { ink in
                    EditorColorDot(ink: ink, selected: model.ink == ink) {
                        model.ink = ink
                    }
                }
            }

            separator

            HStack(spacing: 2) {
                ForEach(InkWidth.allCases) { width in
                    EditorWidthButton(width: width, selected: model.inkWidth == width) {
                        model.inkWidth = width
                    }
                }
            }
        }
    }

    private var separator: some View {
        Divider().frame(height: 20)
    }
}

// MARK: Элементы панели

private struct EditorIconButton: View {
    let symbol: String
    let selected: Bool
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                .frame(width: 32, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Color.accentColor.opacity(0.18) : Color.clear)
                )
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.3)
        }
        .buttonStyle(.plain)
        .help(help)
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
    }
}

private struct EditorBackgroundDot: View {
    let style: BeautyStyle?
    let selected: Bool
    let action: () -> Void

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
        .help(style.map { "Фон: \($0.rawValue)" } ?? "Без фона")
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
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Color.accentColor.opacity(0.18) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Линия: \(width.title.lowercased())")
    }
}
