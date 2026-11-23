//
// DRCOMP ONE — พูดสั่งงาน: กดปุ่ม → พูดภาษาไทย → ข้อความขึ้นสดระหว่างพูด → ใส่ช่องพิมพ์ หรือส่งทันที
//   ถอดเสียงที่ server ของร้าน (OpenThai2.0-ASR-Streaming บน DGX) ผ่าน WebSocket wss://app.<server>/api/voice/stream
//   โปรโตคอลเดียวกับเว็บ/Windows/Android (drcomp-chat/bot/voice.mjs):
//     ส่ง {"openid": {...}} → รอ {"type":"ready"} → ส่ง PCM16 little-endian 16 kHz mono (binary)
//     ← {"type":"partial"|"final","text": ข้อความทั้งหมดถึงตอนนี้} → ส่ง "end" ← {"type":"done","text"}
//   ⚠️ เขียนบนเครื่อง Linux ยังไม่เคย build — เปิดบน Mac แล้ว `xcodegen` + build แก้ error ที่เหลือ (ดู aranchat/DRCOMP.md)
//
// SPDX-License-Identifier: AGPL-3.0-only
//

import AVFoundation
import Compound
import SwiftUI

@MainActor @Observable
final class AranVoiceDictation {
    enum Phase { case idle, connecting, listening, finishing }
    enum After { case insert, send, cancel }

    private(set) var phase: Phase = .idle
    private(set) var text = ""
    var error: String?

    /// ได้ข้อความสุดท้าย: (ข้อความ, ส่งทันทีไหม)
    var onResult: ((String, Bool) -> Void)?

    private var task: URLSessionWebSocketTask?
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var after: After = .insert
    private var ready = false
    private let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!

    func start() {
        guard phase == .idle else { return }
        error = nil
        text = ""
        after = .insert
        phase = .connecting
        Task {
            guard await AVAudioApplication.requestRecordPermission() else {
                fail("ต้องอนุญาตให้ใช้ไมโครโฟนก่อน (ตั้งค่า → DRCOMP ONE → ไมโครโฟน)")
                return
            }
            guard let client = AranSession.client else { return fail("ยังไม่ได้เข้าระบบ") }
            do {
                let server = try client.userId().split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
                guard let url = URL(string: "wss://app.\(server)/api/voice/stream") else { throw URLError(.badURL) }
                let token = try await client.requestOpenidToken()
                let hello: [String: Any] = ["openid": ["access_token": token.accessToken,
                                                       "token_type": token.tokenType,
                                                       "matrix_server_name": token.matrixServerName,
                                                       "expires_in": token.expiresIn]]
                let ws = URLSession.shared.webSocketTask(with: url)
                task = ws
                ws.resume()
                try await ws.send(.string(String(data: JSONSerialization.data(withJSONObject: hello), encoding: .utf8)!))
                receive(ws)
            } catch {
                fail("ต่อระบบถอดเสียงไม่ได้ — ตรวจอินเทอร์เน็ต หรือส่งข้อความเสียงแทน")
            }
        }
    }

    func stop(_ how: After) {
        guard phase != .idle else { return }
        after = how
        stopMic()
        if how == .cancel {
            finish(with: "")
            return
        }
        phase = .finishing
        task?.send(.string("end")) { [weak self] err in
            if err != nil { Task { @MainActor in self?.finish(with: self?.text ?? "") } }
        }
    }

    // MARK: - WebSocket

    private func receive(_ ws: URLSessionWebSocketTask) {
        ws.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === ws else { return }
                switch result {
                case .failure:
                    if self.phase != .idle { self.finish(with: self.text) }
                case .success(let message):
                    if case .string(let s) = message,
                       let ev = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] {
                        self.handle(ev)
                    }
                    if self.phase != .idle { self.receive(ws) }
                }
            }
        }
    }

    private func handle(_ ev: [String: Any]) {
        switch ev["type"] as? String {
        case "ready":
            ready = true
            do {
                try startMic()
                phase = .listening
            } catch {
                fail("เปิดไมโครโฟนไม่ได้")
            }
        case "partial", "final":
            text = ev["text"] as? String ?? text
        case "done":
            finish(with: ev["text"] as? String ?? text)
        case "error", "notice":
            error = ev["detail"] as? String ?? "ถอดเสียงไม่สำเร็จ"
        default:
            break
        }
    }

    private func finish(with final: String) {
        let how = after
        stopMic()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        phase = .idle
        text = ""
        let body = final.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty, how != .cancel { onResult?(body, how == .send) }
    }

    private func fail(_ message: String) {
        error = message
        stopMic()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        phase = .idle
    }

    // MARK: - Microphone → PCM16 16 kHz

    private func startMic() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        converter = AVAudioConverter(from: format, to: target)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            self?.forward(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    /// เรียกจากเธรดเสียง → ย้ายไป main actor แล้วแปลง/ส่ง (ก้อนละ ~90 ms งานเบา)
    private nonisolated func forward(_ buffer: AVAudioPCMBuffer) {
        Task { @MainActor in
            guard self.ready, let converter = self.converter, let task = self.task else { return }
            let ratio = self.target.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: self.target, frameCapacity: capacity) else { return }
            var fed = false
            var err: NSError?
            converter.convert(to: out, error: &err) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            guard err == nil, out.frameLength > 0, let ch = out.int16ChannelData else { return }
            let data = Data(bytes: ch[0], count: Int(out.frameLength) * 2)
            task.send(.data(data)) { _ in }
        }
    }

    private func stopMic() {
        ready = false
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// แถบ "พูดสั่งงาน" เหนือช่องพิมพ์ (ComposerToolbar) — ปุ่มเล็กด้านขวา · ระหว่างพูดขยายเป็นกล่องข้อความสด
struct AranVoiceDictateBar: View {
    @State private var dictation = AranVoiceDictation()
    @State private var showLive = false
    /// ใส่ข้อความลงช่องพิมพ์ · send = true คือผู้ใช้กด "ส่งเลย"
    let onResult: (String, Bool) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if dictation.phase != .idle || dictation.error != nil {
                VStack(alignment: .leading, spacing: 6) {
                    if let status {
                        Text(status).font(.compound.bodyXS).foregroundStyle(.compound.textSecondary)
                    }
                    if dictation.phase != .idle {
                        Text(dictation.text.isEmpty ? "…" : dictation.text)
                            .font(.compound.bodyLG)
                            .foregroundStyle(.compound.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let error = dictation.error {
                        Text(error).font(.compound.bodySM).foregroundStyle(.compound.textCriticalPrimary)
                    }
                    HStack(spacing: 16) {
                        Spacer()
                        if dictation.phase != .idle {
                            Button("ยกเลิก") { dictation.stop(.cancel) }
                                .foregroundStyle(.compound.textSecondary)
                            Button("ใส่ช่องพิมพ์") { dictation.stop(.insert) }
                                .foregroundStyle(.compound.textPrimary)
                            Button("ส่งเลย") { dictation.stop(.send) }
                                .bold()
                                .foregroundStyle(.compound.textActionAccent)
                        } else {
                            Button("ปิด") { dictation.error = nil }
                                .foregroundStyle(.compound.textSecondary)
                        }
                    }
                    .font(.compound.bodyMDSemibold)
                }
                .padding(12)
                .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 12))
            }
            if dictation.phase == .idle {
                HStack(spacing: 16) {
                    // คุยสดกับ DRCOMP AI ด้วยเสียง (AranVoiceLive.swift)
                    Button { showLive = true } label: {
                        Text("🎧 คุยสด").font(.compound.bodySMSemibold).foregroundStyle(.compound.textActionAccent)
                    }
                    .accessibilityHint("คุยกับ DRCOMP AI ด้วยเสียง AI ตอบเป็นเสียง")
                    Button {
                        dictation.start()
                    } label: {
                        Text("🎙️ พูดสั่งงาน")
                            .font(.compound.bodySMSemibold)
                            .foregroundStyle(.compound.textActionAccent)
                    }
                    .accessibilityHint("พูดภาษาไทย ข้อความขึ้นระหว่างพูด")
                }
            }
        }
        .sheet(isPresented: $showLive) { AranVoiceLiveView() }
        .onAppear { dictation.onResult = onResult }
        .onDisappear { dictation.stop(.cancel) }
    }

    private var status: String? {
        switch dictation.phase {
        case .connecting: "กำลังเตรียมไมค์…"
        case .listening: "🔴 กำลังฟัง… พูดได้เลย"
        case .finishing: "กำลังถอดคำสุดท้าย…"
        case .idle: nil
        }
    }
}
