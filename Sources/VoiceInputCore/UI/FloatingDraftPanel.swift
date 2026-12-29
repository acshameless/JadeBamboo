import AppKit
import SwiftUI

/// Borderless panel subclass that allows keyboard input in its `TextEditor` when clicked (fixes UI-P1-13).
private final class EditableDraftPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Compact, always-available Atelier Draft Pad ("传音符笺").
/// Automatically appears when focus switches or paste fails (so text is NEVER lost),
/// preserves active user edits, pauses auto-dismiss while hovering or typing, and respects accessibility settings.
@MainActor
public final class FloatingDraftPanel {
    private var panel: NSPanel?
    private let viewModel = DraftPadViewModel()
    private var autoDismissTask: Task<Void, Never>?
    private var showGeneration: UInt64 = 0
    private var isHovering = false
    private var isEditingText = false
    private var isDirty = false
    private var originalTextShown = ""

    public init() {}

    public func show(
        text: String,
        notice: String,
        autoDismissSeconds: TimeInterval = 3.6,
        targetScreenFrame: NSRect? = nil
    ) {
        // Do not clobber unsaved edits if the user is actively typing inside the Draft Pad
        if panel?.isVisible == true && (isEditingText || isDirty) {
            viewModel.notice = notice
            cancelAutoDismiss()
            return
        }

        autoDismissTask?.cancel()
        showGeneration &+= 1

        originalTextShown = text
        isDirty = false
        viewModel.text = text
        viewModel.notice = notice
        viewModel.copied = false

        if panel == nil {
            let hosting = NSHostingController(rootView: DraftPadView(
                vm: viewModel,
                onHoverChanged: { [weak self] hovering in
                    guard let self = self else { return }
                    self.isHovering = hovering
                    if hovering || self.isEditingText {
                        self.cancelAutoDismiss()
                    } else {
                        self.scheduleAutoDismiss(after: 1.8)
                    }
                },
                onEditingChanged: { [weak self] editing in
                    guard let self = self else { return }
                    self.isEditingText = editing
                    if editing {
                        self.cancelAutoDismiss()
                        self.panel?.makeKey()
                    } else if !self.isHovering && !self.isDirty {
                        self.scheduleAutoDismiss(after: 2.0)
                    }
                },
                onTextMutated: { [weak self] newText in
                    guard let self = self else { return }
                    if newText != self.originalTextShown {
                        self.isDirty = true
                        self.cancelAutoDismiss()
                    }
                },
                onCopy: { [weak self] in self?.copyCurrentText() },
                onClear: { [weak self] in self?.clearAndHide() },
                onClose: { [weak self] in self?.hide() }
            ))

            let p = EditableDraftPanel(
                contentRect: NSRect(x: 0, y: 0, width: 430, height: 176),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.isMovableByWindowBackground = true
            p.contentViewController = hosting
            self.panel = p
        }

        positionBottomCenter(targetScreenFrame: targetScreenFrame)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            panel?.alphaValue = 1.0
            panel?.orderFrontRegardless()
        } else {
            panel?.alphaValue = 0
            panel?.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = AtelierTheme.Motion.standard
                panel?.animator().alphaValue = 1.0
            }
        }

        scheduleAutoDismiss(after: autoDismissSeconds)
    }

    public func scheduleAutoDismiss(after seconds: TimeInterval) {
        guard !isHovering && !isEditingText && !isDirty else { return }
        autoDismissTask?.cancel()
        let capturedGen = showGeneration
        autoDismissTask = Task { @MainActor [weak self] in
            let nanos = UInt64(max(0.6, seconds) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard let self = self,
                  !Task.isCancelled,
                  self.showGeneration == capturedGen,
                  !self.isHovering,
                  !self.isEditingText,
                  !self.isDirty else { return }
            self.hide()
        }
    }

    public func cancelAutoDismiss() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
    }

    public func hide() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        isEditingText = false
        isDirty = false
        guard let p = panel, p.isVisible else { return }
        let capturedGen = showGeneration
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            p.orderOut(nil)
            p.alphaValue = 1.0
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = AtelierTheme.Motion.micro
            p.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                // Guard with showGeneration so a freshly re-shown panel is never ordered out by a stale completion!
                guard let self = self, self.showGeneration == capturedGen else { return }
                p.orderOut(nil)
                p.alphaValue = 1.0
            }
        })
    }

    private func copyCurrentText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(viewModel.text, forType: .string)
        viewModel.copied = true
        isDirty = false
        let capturedGen = showGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self = self, self.showGeneration == capturedGen else { return }
            self.hide()
        }
    }

    private func clearAndHide() {
        viewModel.text = ""
        isDirty = false
        hide()
    }

    private func positionBottomCenter(targetScreenFrame: NSRect?) {
        guard let p = panel else { return }
        let visible: NSRect
        if let target = targetScreenFrame {
            visible = target
        } else {
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
            visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        }
        let x = round(visible.midX - p.frame.width / 2.0)
        let y = round(visible.minY + 142)
        p.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

@MainActor
private final class DraftPadViewModel: ObservableObject {
    @Published var text: String = ""
    @Published var notice: String = ""
    @Published var copied: Bool = false
}

private struct DraftPadView: View {
    @ObservedObject var vm: DraftPadViewModel
    @FocusState private var editorFocused: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let onHoverChanged: (Bool) -> Void
    let onEditingChanged: (Bool) -> Void
    let onTextMutated: (String) -> Void
    let onCopy: () -> Void
    let onClear: () -> Void
    let onClose: () -> Void

    private let emerald = Color(red: 13/255, green: 53/255, blue: 46/255)
    private let goldBright = Color(red: 231/255, green: 201/255, blue: 131/255)
    private let ivory = Color(red: 248/255, green: 243/255, blue: 232/255)
    private let statusGreen = Color(red: 47/255, green: 168/255, blue: 102/255)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "scroll.fill")
                    .font(.caption)
                    .foregroundColor(goldBright)
                Text(L10n.t("brand_name"))
                    .font(.system(.caption, design: .serif).weight(.bold))
                    .foregroundColor(goldBright)
                Text("· \(vm.notice)")
                    .font(.caption)
                    .foregroundColor(ivory.opacity(0.78))
                    .lineLimit(1)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(ivory.opacity(0.8))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("btn_close"))
            }

            TextEditor(text: $vm.text)
                .font(.body)
                .foregroundColor(ivory)
                .scrollContentBackground(.hidden)
                .focused($editorFocused)
                .onChange(of: editorFocused) { _, focused in
                    onEditingChanged(focused)
                }
                .onChange(of: vm.text) { _, newValue in
                    onTextMutated(newValue)
                }
                .frame(height: 78)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(reduceTransparency ? 0.45 : 0.24))
                )

            HStack(spacing: 8) {
                Text(L10n.t("draft_hint"))
                    .font(.caption2)
                    .foregroundColor(ivory.opacity(0.68))
                Spacer()
                Button(action: onClear) {
                    Text(L10n.t("draft_delete"))
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                        .foregroundColor(ivory.opacity(0.9))
                }
                .buttonStyle(.plain)

                Button(action: onCopy) {
                    HStack(spacing: 4) {
                        Image(systemName: vm.copied ? "checkmark" : "doc.on.doc")
                        Text(vm.copied ? L10n.t("draft_copied") : L10n.t("draft_copy"))
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(vm.copied ? statusGreen : goldBright))
                    .foregroundColor(vm.copied ? ivory : emerald)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 430, height: 176)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(emerald.opacity(reduceTransparency ? 1.0 : 0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(goldBright.opacity(reduceTransparency ? 0.85 : 0.55), lineWidth: 1)
        )
        .onHover { hovering in
            onHoverChanged(hovering)
        }
    }
}
