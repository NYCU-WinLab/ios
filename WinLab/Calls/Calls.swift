import AVFoundation
import OSLog
import CallKit
import LiveKit
import PushKit
import SwiftUI
import UserNotifications

/// Voice and video calls of Portal's chat, through LiveKit. A call is Portal's own: start_call opens it,
/// get_call_token joins it (and answers a ringing direct message), end_call ends it for everyone.
///
/// An incoming call arrives as a VoIP push (PushKit) even when the app is closed, and rings through CallKit like a
/// phone call. The simulator cannot show CallKit's screen (it ends every reported call at once), so there the app
/// rings on its own screen instead; everything after the answer is the same.
@Observable
final class Calls: NSObject {
    /// The call the member is in.
    struct Live: Identifiable {
        let id: String
        let channelID: String
        let title: String
        let isDM: Bool
        var connected = false
        var muted = false
        var camera = false
        var since: Date?
    }

    /// A call ringing on this phone that is not answered yet.
    struct Ringing: Identifiable {
        let id: String
        let channelID: String
        let from: String
        let uuid: UUID
    }

    private(set) var current: Live?
    private(set) var ringing: Ringing?
    var failed: String?
    /// The room of `current`, for the video views.
    private(set) var room: Room?
    /// Bumped when the room's people or tracks change, so the call screen redraws.
    private(set) var tick = 0

    weak var portal: Portal?
    /// Set when a call should open its channel in the app.
    var openChannel: ((String) -> Void)?

    static let log = Logger(subsystem: "tw.winlab.app", category: "calls")

    static let usesCallKit: Bool = {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }()

    private let provider: CXProvider = {
        let configuration = CXProviderConfiguration()
        configuration.supportsVideo = true
        configuration.maximumCallsPerCallGroup = 1
        configuration.supportedHandleTypes = [.generic]
        configuration.includesCallsInRecents = false
        return CXProvider(configuration: configuration)
    }()
    private let controller = CXCallController()
    private let voip = PKPushRegistry(queue: .main)
    /// CallKit's id for the call in `current` or `ringing`.
    private var callKitID: UUID?
    private var watch: Task<Void, Never>?
    private(set) var voipToken: String?
    var onVoipToken: ((String) -> Void)?

    override init() {
        super.init()
        provider.setDelegate(self, queue: nil)
        voip.delegate = self
        voip.desiredPushTypes = [.voIP]
    }

    /// Turns VoIP pushes on, or off when no one is signed in: off, PushKit drops this install's VoIP token.
    func takeVoipPushes(_ on: Bool) {
        voip.desiredPushTypes = on ? [.voIP] : []
        if !on { voipToken = nil }
    }

    // MARK: Start, join, leave

    /// Starts a call in the channel (or joins the one going on there).
    func start(_ channel: Channel, portal: Portal) async {
        struct Started: Decodable { let call_id: String }
        do {
            let started = try await portal.run("start_call", ["channel_id": channel.id], as: Started.self)
            await join(started.call_id, channelID: channel.id, title: channel.name, isDM: channel.isDM, portal: portal)
        } catch { failed = error.localizedDescription }
    }

    func join(_ id: String, channel: Channel, portal: Portal) async {
        await join(id, channelID: channel.id, title: channel.name, isDM: channel.isDM, portal: portal)
    }

    private func join(_ id: String, channelID: String, title: String, isDM: Bool, portal: Portal,
                      answering uuid: UUID? = nil) async
    {
        guard current?.id != id else { return }
        if current != nil { await hangUp() }
        current = Live(id: id, channelID: channelID, title: title, isDM: isDM)
        if Self.usesCallKit && uuid == nil {
            // A call this phone starts is a CallKit call too, so a GSM call or another app holds it properly.
            let uuid = UUID()
            callKitID = uuid
            let start = CXStartCallAction(call: uuid, handle: CXHandle(type: .generic, value: title))
            try? await controller.request(CXTransaction(action: start))
            provider.reportOutgoingCall(with: uuid, startedConnectingAt: nil)
        }
        struct Credentials: Decodable { let url: String; let token: String }
        do {
            let credentials = try await portal.run("get_call_token", ["call_id": id], as: Credentials.self)
            let room = Room(delegate: self)
            self.room = room
            try await room.connect(url: credentials.url, token: credentials.token)
            try await room.localParticipant.setMicrophone(enabled: true)
            current?.connected = true
            current?.since = .now
            if uuid == nil, let outgoing = callKitID { provider.reportOutgoingCall(with: outgoing, connectedAt: nil) }
        } catch {
            failed = (error as? PortalError)?.message ?? "加入通話失敗"
            Self.log.error("join failed: \(String(describing: error), privacy: .public)")
            await hangUp(end: false)
        }
    }

    /// Leaves the call. In a direct message hanging up ends it for both, as on the web.
    func hangUp(end: Bool = true) async {
        guard let live = current else { return }
        current = nil
        if let room {
            self.room = nil
            await room.disconnect()
        }
        if end && live.isDM { try? await portal?.send("end_call", ["call_id": live.id]) }
        if let uuid = callKitID {
            callKitID = nil
            try? await controller.request(CXTransaction(action: CXEndCallAction(call: uuid)))
        }
    }

    func toggleMute() async {
        guard let room, var live = current else { return }
        live.muted.toggle()
        try? await room.localParticipant.setMicrophone(enabled: !live.muted)
        current = live
    }

    func toggleCamera() async {
        guard let room, var live = current else { return }
        live.camera.toggle()
        do { try await room.localParticipant.setCamera(enabled: live.camera) }
        catch { live.camera = false; failed = "鏡頭打不開" }
        current = live
    }

    // MARK: Ringing

    /// A VoIP push said a call is ringing for this member.
    private func ring(callID: String, channelID: String, from: String) {
        let uuid = UUID()
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: from)
        update.localizedCallerName = from
        update.hasVideo = false
        // Reported at once, always: iOS ends an app that takes a VoIP push without reporting a call.
        provider.reportNewIncomingCall(with: uuid, update: update) { _ in }
        guard current?.id != callID, ringing?.id != callID else { return }
        ringing = Ringing(id: callID, channelID: channelID, from: from, uuid: uuid)
        callKitID = Self.usesCallKit ? uuid : nil
        watchRinging(callID, channelID: channelID)
        if !Self.usesCallKit { notifyRinging(callID: callID, from: from) }
    }

    /// Stops ringing when the call ends or the member answers it on another device; gives up after 60 seconds.
    private func watchRinging(_ id: String, channelID: String) {
        watch?.cancel()
        watch = Task { [weak self] in
            let deadline = Date.now.addingTimeInterval(60)
            while !Task.isCancelled, Date.now < deadline {
                try? await Task.sleep(for: .seconds(2))
                guard let self, self.ringing?.id == id, let portal = self.portal else { return }
                struct List: Decodable { let calls: [Call] }
                struct Call: Decodable { let id: String; let state: String; let ended_at: String? }
                guard let list = try? await portal.run("list_calls", ["channel_id": channelID], as: List.self)
                else { continue }
                let call = list.calls.first { $0.id == id }
                if call == nil || call?.ended_at != nil || call?.state != "ringing" { break }
            }
            guard let self, self.ringing?.id == id else { return }
            self.stopRinging(reason: .remoteEnded)
        }
    }

    /// The simulator's stand-in for CallKit's screen while the app is in the background: a notification that opens
    /// the app on its ringing screen.
    private func notifyRinging(callID: String, from: String) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = from
        content.body = "來電"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let request = UNNotificationRequest(identifier: "call-\(callID)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func stopRinging(reason: CXCallEndedReason) {
        guard let ringing else { return }
        self.ringing = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["call-\(ringing.id)"])
        watch?.cancel()
        provider.reportCall(with: ringing.uuid, endedAt: nil, reason: reason)
        if callKitID == ringing.uuid { callKitID = nil }
    }

    func answer() async {
        guard let ringing, let portal else { return }
        self.ringing = nil
        watch?.cancel()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["call-\(ringing.id)"])
        openChannel?(ringing.channelID)
        await join(ringing.id, channelID: ringing.channelID, title: ringing.from, isDM: true, portal: portal,
                   answering: ringing.uuid)
    }

    func decline() async {
        guard let ringing else { return }
        stopRinging(reason: .declinedElsewhere)
        try? await portal?.send("end_call", ["call_id": ringing.id])
    }
}

// MARK: - CallKit

extension Calls: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        MainActor.assumeIsolated { Task { await self.hangUp(end: false) } }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        Self.prepareAudio()
        action.fulfill()
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        Self.prepareAudio()
        MainActor.assumeIsolated { Task { await self.answer() } }
        action.fulfill()
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        let id = action.callUUID
        MainActor.assumeIsolated {
            // The simulator ends every reported call at once: its own ringing screen stays up.
            guard Self.usesCallKit else { return }
            if ringing?.uuid == id { Task { await self.decline() } }
            else if callKitID == id {
                callKitID = nil
                Task { await self.hangUp() }
            }
        }
        action.fulfill()
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        let muted = action.isMuted
        MainActor.assumeIsolated {
            if current?.muted != muted { Task { await self.toggleMute() } }
        }
        action.fulfill()
    }

    /// CallKit activates the audio session; it must already be a voice chat session when it does.
    nonisolated private static func prepareAudio() {
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat,
                                                         options: [.allowBluetoothHFP, .defaultToSpeaker])
    }
}

// MARK: - PushKit

extension Calls: PKPushRegistryDelegate {
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials,
                                  for type: PKPushType)
    {
        let token = credentials.token.map { String(format: "%02x", $0) }.joined()
        MainActor.assumeIsolated {
            voipToken = token
            onVoipToken?(token)
        }
    }

    nonisolated func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                                  for type: PKPushType, completion: @escaping () -> Void)
    {
        let data = payload.dictionaryPayload
        let call = data["call_id"] as? String ?? ""
        let channel = data["channel_id"] as? String ?? ""
        let from = data["from"] as? String ?? "WinLab"
        MainActor.assumeIsolated { ring(callID: call, channelID: channel, from: from) }
        completion()
    }
}

// MARK: - LiveKit

extension Calls: RoomDelegate {
    nonisolated func room(_ room: Room, participantDidConnect participant: RemoteParticipant) { bump() }

    nonisolated func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) {
        bump()
        Task { @MainActor in
            // The other person left a direct message: the call is over.
            if current?.isDM == true, room.remoteParticipants.isEmpty { await hangUp() }
        }
    }

    nonisolated func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        bump()
    }

    nonisolated func room(_ room: Room, participant: RemoteParticipant, didUnsubscribeTrack publication: RemoteTrackPublication) {
        bump()
    }

    nonisolated func room(_ room: Room, participant: LocalParticipant, didPublishTrack publication: LocalTrackPublication) {
        bump()
    }

    nonisolated func room(_ room: Room, didDisconnectWithError error: LiveKitError?) {
        Task { @MainActor in if self.room === room { await hangUp(end: false) } }
    }

    nonisolated private func bump() { Task { @MainActor in tick += 1 } }
}
