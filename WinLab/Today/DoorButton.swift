import SwiftUI
import ZyxUI

/// Opens the lab door, which acts on the lab: the member holds the button while it fills from the leading edge, and
/// the door opens only when it is full (Metrics.doorHold). Letting go early empties it and sends nothing; a tap only
/// says to hold. With VoiceOver or Reduce Motion the button asks in an alert instead. After a try the button shows
/// the result and rests for Metrics.doorRest, so a second press cannot follow at once.
struct DoorButton: View {
    @Environment(Portal.self) private var portal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let online: Bool

    enum Phase: Equatable { case idle, hint, sending, opened, failed(String) }
    @State private var phase = Phase.idle
    @State private var progress: CGFloat = 0
    @State private var asking = false
    @State private var sent = 0

    var body: some View {
        Group {
            if reduceMotion || voiceOver || Self.confirmInstead {
                Button { asking = true } label: { face }
                    .buttonStyle(.plain)
            } else {
                face
                    .onLongPressGesture(minimumDuration: Metrics.doorHold, maximumDistance: Metrics.tap) {
                        open()
                    } onPressingChanged: { pressing in
                        guard ready else { return }
                        if pressing {
                            withAnimation(.linear(duration: Metrics.doorHold)) { progress = 1 }
                        } else if phase == .idle || phase == .hint {
                            // Let go before it filled: back to empty, and say how it works.
                            withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
                            withAnimation { phase = .hint }
                        }
                    }
                    // VoiceOver's double tap and Switch Control still reach it, through the question.
                    .accessibilityAction { asking = true }
            }
        }
        .disabled(!online || !ready)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("door")
        .accessibilityValue(phase == .hint ? "按住開門" : "")
        .sensoryFeedback(.success, trigger: sent)
        .alert("打開實驗室的門？", isPresented: $asking) {
            Button("取消", role: .cancel) {}
            Button("開門") { open() }
        }
        .onAppear {
            #if DEBUG
            // Screenshots of the button half way (`-doorProgress 0.5`).
            if let given = DebugLaunch.value("doorProgress"), let value = Double(given) { progress = value }
            #endif
        }
    }

    /// The capsule: the WinLab colour, faint, filling with the full colour from the leading edge.
    private var face: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color("Brand").opacity(0.35))
            GeometryReader { size in
                Capsule().fill(Color("Brand"))
                    .frame(width: max(size.size.height, size.size.width * progress))
                    .opacity(progress > 0 ? 1 : 0)
            }
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
        }
        .frame(minHeight: Metrics.doorButton)
        .contentShape(.capsule)
        .opacity(online ? 1 : 0.5)
    }

    private var title: String {
        switch phase {
        case .idle: "開門"
        case .hint: "按住開門"
        case .sending: "開門中…"
        case .opened: "門已打開"
        case .failed(let why): why
        }
    }

    private var symbol: String {
        phase == .opened ? "door.left.hand.open" : "door.left.hand.closed"
    }

    /// Not sending, and not resting after a try.
    private var ready: Bool { phase == .idle || phase == .hint }

    private func open() {
        guard ready else { return }
        phase = .sending
        progress = 1
        Task {
            do {
                try await portal.send("open_door")
                sent += 1
                withAnimation { phase = .opened }
            } catch {
                withAnimation { phase = .failed(error.localizedDescription) }
            }
            try? await Task.sleep(for: Metrics.doorRest)
            withAnimation {
                phase = .idle
                progress = 0
            }
        }
    }

    /// Debug builds can take the VoiceOver and Reduce Motion way in a UI test (`-doorConfirm 1`).
    private static var confirmInstead: Bool {
        #if DEBUG
        DebugLaunch.value("doorConfirm") == "1"
        #else
        false
        #endif
    }
}
