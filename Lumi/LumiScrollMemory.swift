import SwiftUI

/// Remembers one scroll offset per bottom tab while the app stays alive and
/// across launches. It deliberately has no @Published properties: scroll
/// offsets change every frame, and invalidating the whole root view for them
/// would make scrolling janky again.
@MainActor
final class LumiScrollMemory: ObservableObject {
    private let defaultsKey = "LumiTabScrollOffsetsV1"
    private var offsets: [String: CGFloat]
    private var persistTask: Task<Void, Never>?

    init() {
        let stored = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Double] ?? [:]
        offsets = stored.mapValues { CGFloat($0) }
    }

    func offset(for key: String) -> CGFloat {
        max(0, offsets[key] ?? 0)
    }

    func save(_ offset: CGFloat, for key: String) {
        let value = max(0, offset)
        if let old = offsets[key], abs(old - value) < 0.5 { return }
        offsets[key] = value
        // Geometry changes arrive on every display frame. Never cancel and
        // recreate a Task for each one: the already-pending debounce will
        // persist the latest value in `offsets` when it wakes.
        guard persistTask == nil else { return }
        persistTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 240_000_000)
            guard !Task.isCancelled, let self else { return }
            self.persistTask = nil
            self.persistNow()
        }
    }

    func persistNow() {
        persistTask?.cancel()
        persistTask = nil
        let plain = offsets.mapValues { Double($0) }
        UserDefaults.standard.set(plain, forKey: defaultsKey)
    }
}

@available(iOS 18.0, *)
private struct LumiScrollMemoryModifier: ViewModifier {
    let key: String
    var ready: Bool = true
    @EnvironmentObject private var memory: LumiScrollMemory
    @State private var position = ScrollPosition(edge: .top)
    @State private var restoring = false
    @State private var didRequestRestore = false

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y
            } action: { _, newValue in
                guard !restoring else { return }
                memory.save(newValue, for: key)
            }
            .onAppear {
                restoreOffsetIfReady()
            }
            .onChange(of: ready) { _, _ in
                restoreOffsetIfReady()
            }
            .onDisappear {
                // The scroll geometry already reported the current offset to
                // `memory`; persisting here also catches a final sub-0.5px move.
                memory.persistNow()
            }
            .opacity(restoring ? 0 : 1)
            .allowsHitTesting(!restoring)
    }

    private func restoreOffsetIfReady() {
        guard ready, !didRequestRestore else { return }
        didRequestRestore = true
        let saved = memory.offset(for: key)
        guard saved > 0.5 else {
            restoring = false
            return
        }
        restoring = true
        // Give the lazy stack one layout pass to know its real content height
        // before asking ScrollPosition to jump back to the remembered offset.
        // Keep the list hidden during that short layout pass so the user never
        // sees a flash of row 0 followed by a jump.
        Task { @MainActor in
            await Task.yield()
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !Task.isCancelled else { return }
            position.scrollTo(y: saved)
            try? await Task.sleep(nanoseconds: 24_000_000)
            guard !Task.isCancelled else { return }
            restoring = false
        }
    }
}

extension View {
    /// Persist this ScrollView's vertical offset under a tab key on iOS 18+.
    /// iOS 17 keeps its previous behavior rather than pretending to restore.
    @ViewBuilder
    func lumiScrollMemory(_ key: String?, ready: Bool = true) -> some View {
        if #available(iOS 18.0, *), let key {
            modifier(LumiScrollMemoryModifier(key: key, ready: ready))
        } else {
            self
        }
    }
}
