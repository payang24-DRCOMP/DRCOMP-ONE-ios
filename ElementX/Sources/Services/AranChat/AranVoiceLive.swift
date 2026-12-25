//
// DRCOMP ONE — คุยสดกับ DRCOMP AI ด้วยเสียง: พูด → เงียบ = จบคำถาม → AI ตอบเป็นเสียง → พูดต่อได้เลย
//   โปรโตคอล: drcomp-chat/bot/voice.mjs โหมด "live" (ชุดเดียวกับเว็บ AranVoiceLive.tsx / Android AranVoiceLive.kt)
//     → {"openid","mode":"live"} ← ready · ไมค์ PCM16 16 kHz → ← partial / user / thinking / say + binary PCM16 24 kHz / turn_end
//     "stop" = พูดแทรก · "end" = จบ (บทสนทนาขึ้นในแชทส่วนตัวกับ DRCOMP AI)
//   พูดทีละฝั่ง: ระหว่าง AI คิด/พูด ไมค์ไม่ส่งเสียง
//   ⚠️ เขียนบนเครื่อง Linux ยังไม่เคย build — แก้ error ที่เหลือบน Mac (ดู aranchat/DRCOMP.md)
//
// SPDX-License-Identifier: AGPL-3.0-only
//

@preconcurrency import AVFoundation
import Compound
import SwiftUI

@MainActor @Observable
final class AranVoiceLiveSession {
    enum Phase { case connecting, listening, thinking, speaking, stopped }
    struct Line: Identifiable { let id = UUID(); let me: Bool; var text: String }

    private(set) var phase: Phase = .connecting
    private(set) var partial = ""
    private(set) var lines: [Line] = []
    var error: String?

    private var task: URLSessionWebSocketTask?
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var converter: AVAudioConverter?
    private var turnEnded = true
    private var queued = 0 // ท่อนเสียงที่ยังเล่นไม่จบ
    private let micFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!

    func start() {
        error = nil
        lines = []
        partial = ""
        phase = .connecting
        Task {
            guard await AVAudioApplication.requestRecordPermission() else {
                return fail("ต้องอนุญาตให้ใช้ไมโครโฟนก่อน (ตั้งค่า → DRCOMP ONE → ไมโครโฟน)")
            }
            guard let client = AranSession.client else { return fail("ยังไม่ได้เข้าระบบ") }
            do {
                let server = try client.userId().split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
                guard let url = URL(string: "wss://app.\(server)/api/voice/stream") else { throw URLError(.badURL) }
                let token = try await client.requestOpenidToken()
                let hello: [String: Any] = ["mode": "live", "end_silence_ms": 800,
                                            "openid": ["access_token": token.accessToken, "token_type": token.tokenType,
                                                       "matrix_server_name": token.matrixServerName, "expires_in": token.expiresInSeconds]]
                let ws = URLSession.shared.webSocketTask(with: url)
                task = ws
                ws.resume()
                try await ws.send(.string(String(data: JSONSerialization.data(withJSONObject: hello), encoding: .utf8)!))
                receive(ws)
            } catch {
                fail("ต่อระบบเสียงไม่ได้ — ตรวจอินเทอร์เน็ต")
            }
        }
    }

    func interrupt() {
        player.stop()
        player.play()
        queued = 0
        turnEnded = true
        task?.send(.string("stop")) { _ in }
        partial = ""
        phase = .listening
    }

    func close() {
        task?.send(.string("end")) { _ in }
        let t = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { t?.cancel(with: .normalClosure, reason: nil) }
        task = nil
        stopAudio()
        phase = .stopped
    }

    // MARK: - WebSocket

    private func receive(_ ws: URLSessionWebSocketTask) {
        ws.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === ws else { return }
                switch result {
                case .failure:
                    if self.phase != .stopped { self.error = self.error ?? "การเชื่อมต่อหลุด — เริ่มใหม่ได้"; self.stopAudio(); self.phase = .stopped }
                case .success(.data(let data)):
                    self.play(data)
                    self.receive(ws)
                case .success(.string(let s)):
                    if let ev = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] { self.handle(ev) }
                    if self.phase != .stopped { self.receive(ws) }
                @unknown default:
                    self.receive(ws)
                }
            }
        }
    }

    private func handle(_ ev: [String: Any]) {
        let text = ev["text"] as? String ?? ""
        switch ev["type"] as? String {
        case "ready":
            do { try startAudio(); phase = .listening } catch { fail("เปิดไมโครโฟนไม่ได้") }
        case "partial":
            if phase == .listening { partial = text }
        case "user":
            partial = ""
            lines.append(Line(me: true, text: text))
            turnEnded = false
            phase = .thinking
        case "say":
            if let i = lines.indices.last, !lines[i].me { lines[i].text += " " + text } else { lines.append(Line(me: false, text: text)) }
        case "turn_end":
            if ev["interrupted"] as? Bool != true { turnEnded = true; maybeListen() }
        case "error", "notice":
            error = ev["detail"] as? String ?? "เกิดข้อผิดพลาด"
        default:
            break
        }
    }

    private func maybeListen() {
        if turnEnded, queued == 0, phase == .thinking || phase == .speaking { partial = ""; phase = .listening }
    }

    // MARK: - Audio

    private func play(_ data: Data) {
        guard phase == .thinking || phase == .speaking else { return }
        let frames = data.count / 2
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buf.frameLength = AVAudioFrameCount(frames)
        data.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Int16.self)
            let dst = buf.floatChannelData![0]
            for i in 0..<frames { dst[i] = Float(Int16(littleEndian: src[i])) / 32768 }
        }
        queued += 1
        phase = .speaking
        player.scheduleBuffer(buf) { @Sendable [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.queued = max(0, self.queued - 1)
                self.maybeListen()
            }
        }
        if !player.isPlaying { player.play() }
    }

    private func startAudio() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: outFormat)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // ไม่มีไมค์ (เช่น Mac ที่ไม่ได้ต่อไมค์) = 0 Hz ซึ่งทำให้ installTap ปิดแอป
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AVError(.deviceNotConnected) }
        converter = AVAudioConverter(from: format, to: micFormat)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable [weak self] buffer, _ in // เรียกจากเธรดเสียง ห้ามเป็น MainActor
            self?.forward(buffer)
        }
        engine.prepare()
        try engine.start()
        player.play()
    }

    private nonisolated func forward(_ buffer: AVAudioPCMBuffer) {
        Task { @MainActor in
            guard self.phase == .listening, let converter = self.converter, let task = self.task else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * self.micFormat.sampleRate / buffer.format.sampleRate) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: self.micFormat, frameCapacity: capacity) else { return }
            var fed = false
            var err: NSError?
            converter.convert(to: out, error: &err) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            guard err == nil, out.frameLength > 0, let ch = out.int16ChannelData else { return }
            task.send(.data(Data(bytes: ch[0], count: Int(out.frameLength) * 2))) { _ in }
        }
    }

    private func stopAudio() {
        player.stop()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func fail(_ message: String) {
        error = message
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        stopAudio()
        phase = .stopped
    }
}

/// ปุ่มไอคอน AI (ประกายดาว ไล่สีน้ำเงิน→ม่วง) ข้างปุ่มไมค์ในช่องแชท → เปิดหน้าคุยสด
struct AranVoiceLiveButton: View {
    @State private var show = false

    var body: some View {
        Button { show = true } label: {
            Image(systemName: "sparkles")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(LinearGradient(colors: [Color(red: 0.078, green: 0.278, blue: 0.902), Color(red: 0.486, green: 0.227, blue: 0.929)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
        }
        .accessibilityLabel("คุยสดกับ DRCOMP AI ด้วยเสียง")
        .sheet(isPresented: $show) { AranVoiceLiveView() }
    }
}

/// หน้าต่างคุยสด (เปิดจาก AranVoiceLiveButton ข้างปุ่มไมค์)
struct AranVoiceLiveView: View {
    @State private var live = AranVoiceLiveSession()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Circle().stroke(ring, lineWidth: 4).frame(width: 56, height: 56)
                    .overlay(Image(systemName: "sparkles").font(.system(size: 24, weight: .semibold)).foregroundStyle(ring))
                VStack(alignment: .leading) {
                    Text("คุยสดกับ DRCOMP AI").font(.compound.bodyLGSemibold)
                    Text(status).font(.compound.bodySM).foregroundStyle(.compound.textSecondary)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 8) {
                        if live.lines.isEmpty, live.partial.isEmpty {
                            Text("ถามได้ทุกเรื่อง เช่น \"วันนี้มีงานซ่อมค้างกี่งาน\" · พูดจบแล้วเงียบสักครู่ AI จะตอบเป็นเสียง")
                                .font(.compound.bodyMD).foregroundStyle(.compound.textSecondary)
                        }
                        ForEach(live.lines) { line in
                            Text(line.text)
                                .font(.compound.bodyLG)
                                .foregroundStyle(line.me ? Color.white : Color.compound.textPrimary)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(line.me ? Color(red: 0.078, green: 0.278, blue: 0.902) : Color.compound.bgSubtleSecondary,
                                            in: RoundedRectangle(cornerRadius: 14))
                                .frame(maxWidth: .infinity, alignment: line.me ? .trailing : .leading)
                        }
                        if !live.partial.isEmpty {
                            Text(live.partial).font(.compound.bodyLG).foregroundStyle(.compound.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                }
                .onChange(of: live.lines.last?.text) { proxy.scrollTo("end") }
            }
            if let error = live.error {
                Text(error).font(.compound.bodySM).foregroundStyle(.compound.textCriticalPrimary)
            }
            HStack(spacing: 12) {
                Spacer()
                if live.phase == .thinking || live.phase == .speaking {
                    Button("✋ พูดแทรก") { live.interrupt() }.buttonStyle(.bordered)
                }
                if live.phase == .stopped {
                    Button("เริ่มใหม่") { live.start() }.buttonStyle(.bordered)
                }
                Button("จบการคุย") { live.close(); dismiss() }.buttonStyle(.borderedProminent).tint(.red)
            }
        }
        .padding(20)
        .onAppear { live.start() }
        .onDisappear { live.close() }
        .presentationDetents([.medium, .large])
    }

    private var ring: Color {
        switch live.phase {
        case .listening: .red
        case .speaking: Color(red: 0.078, green: 0.278, blue: 0.902)
        default: .gray
        }
    }

    private var status: String {
        switch live.phase {
        case .connecting: "กำลังเชื่อมต่อ…"
        case .listening: "🔴 กำลังฟัง… พูดได้เลย"
        case .thinking: "💭 กำลังคิด…"
        case .speaking: "🔊 DRCOMP AI กำลังพูด"
        case .stopped: "หยุดแล้ว"
        }
    }
}
