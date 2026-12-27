import SwiftUI

/// "Release an Update": what's new, the steps and one button.
struct ReleaseView: View {
    private let run = ReleaseRun.shared

    var body: some View {
        @Bindable var run = run
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(tr("Версия", "Version")).font(.headline)
                if let plan = run.plan {
                    if plan.versions.count > 1 {
                        Picker("", selection: $run.version) {
                            ForEach(plan.versions, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                        Text(tr("сейчас \(plan.current)", "now \(plan.current)")).foregroundStyle(.secondary)
                    } else {
                        Text(tr("\(plan.resume): выпуск начат, но не закончен", "\(plan.resume): started but not finished"))
                    }
                } else if run.loading {
                    ProgressView().controlSize(.small)
                }
            }
            .disabled(run.running)

            notes(tr("Что нового, по-английски", "What’s new, in English"), text: $run.english)
            notes(tr("Что нового, по-русски", "What’s new, in Russian"), text: $run.russian)

            if let plan = run.plan, !plan.dirty.isEmpty {
                files(tr("Сначала закоммить эти изменения:", "Commit these changes first:"), plan.dirty).foregroundStyle(.orange)
            } else if let plan = run.plan, !plan.newFiles.isEmpty {
                files(tr("Новые файлы, которые уйдут на GitHub:", "New files that will go to GitHub:"), plan.newFiles)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(ReleaseRun.Step.allCases, id: \.self) { step in
                    if step != .install || !run.isTrial { row(step) }
                }
            }

            if let released = run.released {
                Label(run.isTrial
                        ? tr("Пробный выпуск \(released) прошёл. На GitHub ничего не отправлено.", "The trial of \(released) went well. Nothing was sent to GitHub.")
                        : tr("Версия \(released) выпущена, твоя сборка обновлена.", "Version \(released) is released, and your build is updated."),
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            } else if let problem = run.problem {
                VStack(alignment: .leading, spacing: 4) {
                    Label(problem.text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    if !run.marks.isEmpty {
                        Text(tr("Шаги с галочкой сделаны. Исправь причину и нажми «Продолжить»: второй версии или релиза не будет.",
                                "Steps with a check mark are done. Fix the cause and click Continue: there won’t be a second version or release."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button(tr("Лог", "Log")) { run.openLog() }
                Button(tr("Обновить данные", "Refresh")) { run.refresh() }.disabled(run.running || run.loading)
                Spacer()
                Button(tr("Пробный запуск", "Trial Run")) { run.start(trial: true) }.disabled(!run.canStart)
                Button(goes ? tr("Продолжить", "Continue") : tr("Выпустить \(run.version)", "Release \(run.version)")) { run.start(trial: false) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!run.canStart)
            }
        }
        .padding(20)
        .padding(.top, 16)
        .frame(width: 520)
    }

    private var goes: Bool { run.plan?.resume.isEmpty == false || (run.problem != nil && !run.marks.isEmpty && !run.isTrial) }

    private func notes(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(.callout)
                .frame(height: 90)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .disabled(run.running)
        }
    }

    private func files(_ title: String, _ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            ScrollView {
                Text(names.joined(separator: "\n")).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .frame(height: min(CGFloat(names.count) * 14, 56))
        }
        .font(.caption)
    }

    private func row(_ step: ReleaseRun.Step) -> some View {
        HStack(spacing: 8) {
            Group {
                switch run.marks[step] ?? .waiting {
                case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
                case .running: ProgressView().controlSize(.small)
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                }
            }
            .frame(width: 18, height: 18)
            Text(step.title.text)
        }
    }
}
