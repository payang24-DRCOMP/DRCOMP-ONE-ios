//
// AranChat — บอทแจ้งเตือน: ปุ่มเมนูลัดและปุ่มตอบด่วนเหนือช่องพิมพ์ — เทียบ Android aranchat/AranBot.kt
//   เมนูแบบข้อความจาก /api/notify/bot ไม่นำมาแสดงบน iOS แล้ว (บางคำสั่งบอทไม่รับ) — ดู AranShortcuts.swift
//   ใช้เฉพาะห้องที่บอท @drcomp-ai:<เซิร์ฟเวอร์> เป็นสมาชิก (ห้องเหล่านี้ไม่เข้ารหัส บอทจึงอ่านคำสั่งได้)
//   คำสั่ง /lab 0012345: Element X iOS ตีความเองแค่ /join กับ /me → ที่เหลือส่งเป็นข้อความธรรมดาอยู่แล้ว
//
// SPDX-License-Identifier: AGPL-3.0-only
//

import Combine
import Compound
import Foundation
import MatrixRustSDK
import SwiftUI

nonisolated struct AranQuickReply: Hashable {
    let label: String
    let text: String
    let prefill: Bool
}

/// client ของ session ปัจจุบัน (ตั้งจาก ClientProxy.init) — ใช้ขอ OpenID token และส่งข้อความหาบอท
nonisolated enum AranSession {
    nonisolated(unsafe) static var client: ClientProtocol?
}

nonisolated enum AranBotAPI {
    /// ปุ่มตอบด่วนจาก JSON ของข้อความ (content["com.arankub.quick_replies"])
    static func quickReplies(eventJSON: String?) -> [AranQuickReply] {
        guard let data = eventJSON?.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = (json["content"] as? [String: Any])?["com.arankub.quick_replies"] as? [[String: Any]] else { return [] }
        return list.prefix(6).compactMap { q in
            let label = String((q["label"] as? String ?? "").prefix(24))
            let text = String((q["text"] as? String ?? "").prefix(200))
            guard !label.trimmingCharacters(in: .whitespaces).isEmpty, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return AranQuickReply(label: label, text: text, prefill: q["prefill"] as? Bool ?? false)
        }
    }

    /// ที่อยู่มินิแอป + OpenID token ใน fragment (#aranchat_openid=…&aranchat_server=…) — fragment ไม่ถูกส่งไปกับคำขอ HTTP
    static func miniAppURL(_ url: URL) async throws -> URL {
        guard url.scheme == "https", let client = AranSession.client,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw URLError(.unsupportedURL) }
        let token = try await client.requestOpenidToken()
        let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: "-._~"))
        let extra = "aranchat_openid=\(token.accessToken.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
            + "&aranchat_server=\(token.matrixServerName.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        components.percentEncodedFragment = [components.percentEncodedFragment, extra].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: "&")
        guard let result = components.url else { throw URLError(.badURL) }
        return result
    }
}

/// สถานะแถบบอทของห้องหนึ่ง (สร้างใน RoomScreenCoordinator)
@MainActor @Observable
final class AranBotBarModel {
    private(set) var isBotRoom = false
    private(set) var quickReplies: [AranQuickReply] = []

    @ObservationIgnored private let roomProxy: JoinedRoomProxyProtocol
    @ObservationIgnored private let prefill: @MainActor (String) -> Void
    @ObservationIgnored private var cancellable: AnyCancellable?
    @ObservationIgnored private var botUserID: String

    init(roomProxy: JoinedRoomProxyProtocol, prefill: @escaping @MainActor (String) -> Void) {
        self.roomProxy = roomProxy
        self.prefill = prefill
        let server = roomProxy.ownUserID.split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
        botUserID = "@drcomp-ai:\(server)"
        Task { await load() }
    }

    /// ห้องบอทที่เคยยืนยันแล้ว (จำในเครื่อง) — ปุ่มคุยสด/เมนูขึ้นทันที ไม่หายเมื่อเน็ตสะดุดหรือรายชื่อสมาชิกยังโหลดไม่เสร็จ
    private static let knownKey = "aranchat_bot_rooms"
    private static var known: Set<String> { Set(UserDefaults.standard.stringArray(forKey: knownKey) ?? []) }
    private static func remember(_ roomID: String) {
        var s = known
        guard s.insert(roomID).inserted else { return }
        UserDefaults.standard.set(Array(s.suffix(200)), forKey: knownKey)
    }

    private func isBotMember() async -> Bool {
        for attempt in 0..<3 {
            switch await roomProxy.getMember(userID: botUserID) {
            case .success(let member): return member.membership == .join
            case .failure: try? await Task.sleep(for: .seconds(attempt + 1))
            }
        }
        return false
    }

    private func load() async {
        let roomID = roomProxy.id
        if !Self.known.contains(roomID) {
            guard await isBotMember() else { return }
            // แถบเมนู/ปุ่มตอบด่วนเฉพาะแชทส่วนตัวกับบอท (สมาชิก 2 คน) — ห้องแจ้งเตือนกลุ่มมีแค่รายงาน
            // (คำสั่งที่พิมพ์ในห้องกลุ่ม บอทลบออกแล้วตอบในแชทส่วนตัว — ฝั่ง server)
            guard roomProxy.infoPublisher.value.joinedMembersCount <= 2 else { return }
            Self.remember(roomID)
        }
        isBotRoom = true
        cancellable = roomProxy.timeline.timelineItemProvider.updatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] items, _ in self?.updateQuickReplies(items) }
        updateQuickReplies(roomProxy.timeline.timelineItemProvider.itemProxies)
    }

    /// ปุ่มตอบด่วนแสดงเฉพาะเมื่อข้อความล่าสุดในห้องมาจากบอท
    private func updateQuickReplies(_ items: [TimelineItemProxy]) {
        let newest = items.reversed().lazy.compactMap { item -> EventTimelineItemProxy? in
            if case let .event(event) = item { return event }
            return nil
        }.first
        guard let newest, newest.sender.id == botUserID else {
            if !quickReplies.isEmpty { quickReplies = [] }
            return
        }
        let replies = AranBotAPI.quickReplies(eventJSON: newest.item.lazyProvider.debugInfo().originalJson)
        if replies != quickReplies { quickReplies = replies }
    }

    func run(text: String?, prefill isPrefill: Bool) {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if isPrefill {
            prefill(text)
            return
        }
        // ส่งผ่านคิวของ timeline (ไม่ใช่ sendRaw) → ข้อความขึ้นทันที ไม่ต้องรอ sync รอบถัดไป
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            if case let .failure(error) = await roomProxy.timeline.sendMessage(body, html: nil, inReplyToEventID: nil, intentionalMentions: .empty) {
                MXLog.warning("AranBot: send failed: \(error)")
            }
        }
    }
}

/// แถบเหนือช่องพิมพ์ในห้องบอท: ปุ่มเมนูลัด + ปุ่มตอบด่วนจากข้อความล่าสุดของบอท (แถวเดียวเลื่อนซ้าย-ขวา)
struct AranBotBar: View {
    @Bindable var model: AranBotBarModel

    var body: some View {
        if model.isBotRoom {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    AranShortcutButton(onAsk: { model.run(text: $0, prefill: false) }) {
                        Label("เมนูลัด", systemImage: "plus")
                            .font(.compound.bodySMSemibold)
                            .foregroundStyle(.compound.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.compound.bgSubtleSecondary, in: Capsule())
                    }
                    ForEach(model.quickReplies, id: \.self) { reply in
                        Button { model.run(text: reply.text, prefill: reply.prefill) } label: { chip(reply.label) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 1)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .padding(.bottom, 2)
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.compound.bodySMSemibold)
            .foregroundStyle(.compound.textActionAccent)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay { Capsule().stroke(Color.compound.textActionAccent, lineWidth: 1) }
    }
}
