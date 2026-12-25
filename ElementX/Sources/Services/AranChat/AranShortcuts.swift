//
// DRCOMP ONE — เมนูลัด จัดตามงานของพนักงาน ใช้คำที่ไม่ต้องรู้ศัพท์ช่าง
//   หน้าแรก       : แถวไอคอนเดียว 4 อัน = ลงชื่องาน · ถาม AI · เว็บ DRCOMP · งานช่าง (จะเพิ่มเมนูใหม่ให้ใส่ในกลุ่ม ไม่เพิ่มไอคอน)
//   แชท DRCOMP AI : ปุ่ม "เมนูลัด" เหนือช่องพิมพ์ เปิดกลุ่มเดียวกัน
//   ลงชื่องาน / งานช่าง : ยิง API ตรง (AranFieldTools.swift) ไม่ผ่านการพิมพ์คำสั่งในแชท
//   ถาม AI         : ส่งเป็นคำถามภาษาคน ไม่ใช้คำสั่ง ! จากเมนูของเซิร์ฟเวอร์ เพราะบางคำสั่ง (เช่น !สูตร) บอทไม่รับ
//   เว็บ DRCOMP   : เส้นทางเดียวกับหน้า /hub ของ DRCOMP Store
//
// SPDX-License-Identifier: AGPL-3.0-only
//

import Compound
import CoreLocation
import MatrixRustSDK
import SafariServices
import SwiftUI
import UIKit

/// แชทส่วนตัวกับ DRCOMP AI
enum AranBotChat {
    static var serverName: String {
        ((try? AranSession.client?.userId()) ?? "").split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
    }

    private static func room() async throws -> Room {
        guard let client = AranSession.client else { throw AranShortcutError("ยังไม่ได้เข้าสู่ระบบ") }
        // บางบัญชีมีแชทกับบอทหลายห้อง — ห้องที่เข้ารหัสบอทอ่านไม่ได้ (เหมือน AranTranscribeView)
        for room in try client.getDmRooms(userId: "@drcomp-ai:\(serverName)") where room.membership() == .joined {
            if await (try? room.latestEncryptionState()) != .encrypted { return room }
        }
        throw AranShortcutError("ยังไม่มีแชทกับ DRCOMP AI เปิดแชทกับ DRCOMP AI ก่อน แล้วลองใหม่")
    }

    static func roomID() async -> String? { try? await room().id() }

    /// ส่งข้อความหาบอท แล้วคืนรหัสห้องไว้เปิดดูคำตอบ
    static func send(_ text: String) async throws -> String {
        let room = try await room()
        let content = try JSONSerialization.data(withJSONObject: ["msgtype": "m.text", "body": text])
        _ = try await room.sendRaw(eventType: "m.room.message", content: String(decoding: content, as: UTF8.self), requestConfigOverride: nil)
        return room.id()
    }
}

struct AranShortcutError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// กลุ่มเมนู
enum AranShortcut: String, Identifiable, CaseIterable {
    case attendance, ask, web, tools

    var id: String { rawValue }

    var title: String {
        switch self {
        case .attendance: "ลงชื่องาน"
        case .ask: "ถาม AI"
        case .web: "เว็บ DRCOMP"
        case .tools: "งานช่าง"
        }
    }

    var icon: String {
        switch self {
        case .attendance: "clock.fill"
        case .ask: "text.bubble.fill"
        case .web: "safari.fill"
        case .tools: "wrench.and.screwdriver.fill"
        }
    }
}

/// แถวไอคอนบนหน้าแรก
struct AranShortcutRow: View {
    let onOpenRoom: (String) -> Void

    @State private var shortcut: AranShortcut?
    /// เปิดแชทหลังแผ่นปิดแล้ว — เปิดหน้าใหม่ระหว่างที่แผ่นยังปิดไม่เสร็จจะถูก iOS ทิ้ง
    @State private var roomToOpen: String?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(AranShortcut.allCases) { item in
                AranShortcutTile(shortcut: item) { shortcut = item }
            }
        }
        .padding(12)
        .sheet(item: $shortcut) {
            if let roomToOpen { onOpenRoom(roomToOpen) }
            roomToOpen = nil
        } content: { item in
            AranShortcutSheet(shortcut: item, onOpenRoom: { roomToOpen = $0 })
        }
    }
}

private struct AranShortcutTile: View {
    let shortcut: AranShortcut
    let action: () -> Void

    private var isProminent: Bool { shortcut == .attendance }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: shortcut.icon).font(.title2)
                    .foregroundStyle(isProminent ? .compound.iconOnSolidPrimary : .compound.iconAccentPrimary)
                    .frame(width: 56, height: 56)
                    .background(Color.compound.bgAccentRest.opacity(isProminent ? 1 : 0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityHidden(true)
                Text(shortcut.title).font(.compound.bodySM).foregroundStyle(.compound.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// ปุ่ม "เมนูลัด" ในแชทกับบอท
struct AranShortcutButton<ButtonLabel: View>: View {
    let onAsk: (String) -> Void
    @ViewBuilder let label: () -> ButtonLabel

    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: { label() }
            .sheet(isPresented: $isPresented) { AranShortcutSheet(onAsk: onAsk) }
    }
}

/// แผ่นเมนู: ระบุ shortcut = เปิดกลุ่มนั้นเลย · ไม่ระบุ = ให้เลือกกลุ่มก่อน
struct AranShortcutSheet: View {
    var shortcut: AranShortcut?
    /// ถูกเรียกก่อนแผ่นปิด
    var onOpenRoom: ((String) -> Void)?
    /// มีค่า = อยู่ในแชทกับบอทอยู่แล้ว ให้ห้องนั้นส่งเอง
    var onAsk: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let shortcut { destination(shortcut) } else { chooser }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("ปิด") { dismiss() } }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var chooser: some View {
        AranMenuList {
            // ในแชทกับบอทพิมพ์ถามได้อยู่แล้ว จึงไม่มี "ถาม AI" ซ้ำ
            ForEach(AranShortcut.allCases.filter { $0 != .ask }) { item in
                NavigationLink { destination(item) } label: {
                    AranMenuRow(title: item.title, icon: item.icon)
                }
            }
        }
        .navigationTitle("เมนูลัด")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func destination(_ item: AranShortcut) -> some View {
        switch item {
        case .attendance: AranAttendanceView()
        case .ask: AranAskView(onAsk: onAsk, onOpenRoom: openRoom, close: { dismiss() })
        case .web: AranWebMenuView()
        case .tools: AranToolsView(canOpenRoom: onOpenRoom != nil, onOpenRoom: openRoom)
        }
    }

    private func openRoom(_ roomID: String) {
        onOpenRoom?(roomID)
        dismiss()
    }
}

// MARK: - ส่วนประกอบร่วม

private struct AranMenuList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 8) { content }.padding(16)
        }
        .buttonStyle(.plain)
        .background(Color.compound.bgCanvasDefault)
    }
}

private struct AranMenuRow: View {
    let title: String
    var detail: String?
    let icon: String

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.body)
                .foregroundStyle(isEnabled ? .compound.iconAccentPrimary : .compound.iconDisabled)
                .frame(width: 40, height: 40)
                .background(Color.compound.bgAccentRest.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.compound.bodyLGSemibold)
                    .foregroundStyle(isEnabled ? .compound.textPrimary : .compound.textDisabled)
                if let detail { Text(detail).font(.compound.bodySM).foregroundStyle(.compound.textSecondary) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.compound.iconTertiary).accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }
}

private struct AranStatusRow: View {
    let text: String
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 12) {
            if isBusy { ProgressView() }
            Text(text).font(.compound.bodyMD).foregroundStyle(.compound.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - ถาม AI

/// พิมพ์ถามเองหรือแตะคำถามที่ใช้บ่อย → ส่งเข้าแชทส่วนตัวกับ DRCOMP AI แล้วเปิดแชทนั้นให้ดูคำตอบ
private struct AranAskView: View {
    let onAsk: ((String) -> Void)?
    let onOpenRoom: (String) -> Void
    let close: () -> Void

    @State private var question = ""
    @State private var isBusy = false
    @State private var errorText: String?
    @FocusState private var isFocused: Bool

    private static let examples = ["ยอดขายวันนี้เท่าไหร่", "งานซ่อมที่ยังค้างอยู่มีอะไรบ้าง", "สินค้าใกล้หมดมีอะไรบ้าง"]
    private var trimmed: String { question.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("พิมพ์คำถาม เช่น ร้านมีจอ 24 นิ้วไหม", text: $question, axis: .vertical)
                    .lineLimit(2...6)
                    .focused($isFocused)
                    .font(.compound.bodyLG)
                    .padding(12)
                    .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 12))
                    .disabled(isBusy)
                Button { send(trimmed) } label: { Text(isBusy ? "กำลังส่ง…" : "ส่งคำถาม").frame(maxWidth: .infinity) }
                    .buttonStyle(.compound(.primary))
                    .disabled(isBusy || trimmed.isEmpty)
                if let errorText {
                    Text(errorText).font(.compound.bodyMD).foregroundStyle(.compound.textCriticalPrimary)
                }
                Text("ถามบ่อย").font(.compound.bodySMSemibold).foregroundStyle(.compound.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Self.examples, id: \.self) { example in
                    Button { send(example) } label: {
                        Text(example).font(.compound.bodyLG).foregroundStyle(.compound.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.compound.bgCanvasDefault)
        .navigationTitle("ถาม DRCOMP AI")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isBusy)
        .onAppear { isFocused = true }
    }

    private func send(_ text: String) {
        guard !isBusy else { return }
        if let onAsk {
            onAsk(text)
            close()
            return
        }
        isBusy = true
        errorText = nil
        Task {
            do { onOpenRoom(try await AranBotChat.send(text)) } catch { errorText = "ส่งไม่สำเร็จ: \(error.localizedDescription)" }
            isBusy = false
        }
    }
}

// MARK: - เว็บ DRCOMP

/// งานที่ยังต้องทำบนเว็บ — เปิดในแอป (ล็อกอินให้อัตโนมัติผ่าน AranWebLogin)
private struct AranWebMenuView: View {
    private struct Page: Identifiable {
        let title: String, detail: String, icon: String, path: String
        var id: String { path }
    }

    private static let pages: [Page] = [
        .init(title: "ลางาน", detail: "ยื่นใบลาและดูผลอนุมัติ", icon: "calendar", path: "/leave/my-requests"),
        .init(title: "ค่าคอมและยอดขาย", detail: "บันทึกงานขาย งานช่าง และดูยอดของตัวเอง", icon: "banknote.fill", path: "/commission-report"),
        .init(title: "เบิกค่าใช้จ่าย", detail: "บันทึกค่าใช้จ่ายและติดตามผล", icon: "doc.text.fill", path: "/expenses"),
        .init(title: "ขอทำ OT", detail: "ส่งคำขอทำงานล่วงเวลา", icon: "moon.fill", path: "/employee-app/ot-requests"),
        .init(title: "เมนูทั้งหมด", detail: "เปิดหน้ารวมงานของเว็บ DRCOMP", icon: "square.grid.2x2.fill", path: "/hub")
    ]

    @State private var link: AranWebLink?
    @State private var isOpening = false

    var body: some View {
        AranMenuList {
            ForEach(Self.pages) { item in
                Button { open(item.path) } label: { AranMenuRow(title: item.title, detail: item.detail, icon: item.icon) }
            }
            if isOpening { AranStatusRow(text: "กำลังเปิดเว็บ…", isBusy: true) }
        }
        .navigationTitle("เว็บ DRCOMP")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isOpening)
        .fullScreenCover(item: $link) { AranSafariView(url: $0.url).ignoresSafeArea() }
    }

    private func open(_ path: String) {
        isOpening = true
        Task {
            link = await AranWebLogin.link(path: path)
            isOpening = false
        }
    }
}

/// ลิงก์เข้าเว็บ DRCOMP แบบไม่ต้องล็อกอินซ้ำ: เซิร์ฟเวอร์แชทออกตั๋วอายุ 60 วินาที ใช้ได้ครั้งเดียว (ไม่มีรหัสผ่านหรือ token ของแชทในลิงก์)
/// ขอตั๋วไม่ได้ = เปิดหน้าเว็บตามปกติ ให้ล็อกอินเอง
private enum AranWebLogin {
    static func link(path: String) async -> AranWebLink? {
        let server = AranBotChat.serverName
        if let body = try? JSONSerialization.data(withJSONObject: ["path": path]),
           let json = try? await AranFieldAPI.post("weblogin", body: body, type: "application/json", timeout: 6),
           let url = (json["url"] as? String).flatMap(URL.init(string:)), url.scheme == "https", url.host() == server {
            return AranWebLink(url: url)
        }
        return URL(string: "https://\(server)\(path)").map(AranWebLink.init)
    }
}

private struct AranSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) { }
}

// MARK: - งานช่าง

private struct AranToolsView: View {
    /// false = อยู่ในแชทกับบอทแล้ว ผลขึ้นในห้องนั้นเอง
    let canOpenRoom: Bool
    let onOpenRoom: (String) -> Void

    @State private var isBusy = false
    @State private var status: String?
    @State private var resultRoomID: String?
    @State private var isShowingCamera = false
    @State private var repairURL: AranWebLink?

    var body: some View {
        AranMenuList {
            Button { isShowingCamera = true } label: {
                AranMenuRow(title: "อ่านฉลากสินค้า", detail: "ถ่ายรูปฉลาก แล้วได้ยี่ห้อ รุ่น ซีเรียล และประกัน", icon: "text.viewfinder")
            }
            Button { scan() } label: {
                AranMenuRow(title: "ค้นหาอุปกรณ์ใน Wi-Fi", detail: "ดูว่ามีกล้อง เครื่องบันทึก หรือเครื่องพิมพ์ต่ออยู่ที่ไหนบ้าง", icon: "wifi")
            }
            Button { Task { repairURL = await AranWebLogin.link(path: "/repair") } } label: {
                AranMenuRow(title: "ใบงานซ่อม", detail: "เปิดงานซ่อมบนเว็บ DRCOMP", icon: "list.clipboard.fill")
            }
            if let status { AranStatusRow(text: status, isBusy: isBusy) }
            if let resultRoomID, canOpenRoom {
                Button { onOpenRoom(resultRoomID) } label: { Text("ดูผลในแชท").frame(maxWidth: .infinity) }
                    .buttonStyle(.compound(.primary))
            }
        }
        .disabled(isBusy)
        .navigationTitle("งานช่าง")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isBusy)
        .fullScreenCover(isPresented: $isShowingCamera) {
            AranCameraPicker { image in
                isShowingCamera = false
                if let image { readLabel(image) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $repairURL) { AranSafariView(url: $0.url).ignoresSafeArea() }
    }

    private func run(_ start: String, _ work: @escaping () async throws -> String) {
        isBusy = true
        resultRoomID = nil
        status = start
        Task {
            do {
                status = try await work()
                resultRoomID = await AranBotChat.roomID()
            } catch {
                status = "ไม่สำเร็จ: \(error.localizedDescription)"
            }
            isBusy = false
        }
    }

    private func readLabel(_ image: UIImage) {
        guard let data = AranFieldAPI.jpeg(image) else { status = "อ่านรูปนี้ไม่ได้ ลองถ่ายใหม่"; return }
        run("กำลังอ่านฉลาก…") {
            _ = try await AranFieldAPI.post("label", body: data, type: "image/jpeg")
            return "อ่านฉลากแล้ว ผลอยู่ในแชท DRCOMP AI"
        }
    }

    private func scan() {
        run("กำลังค้นหา ใช้เวลาสักครู่…") {
            let result = try await AranLanScan.run { _ in }
            let response = try await AranFieldAPI.post("lanscan", body: JSONSerialization.data(withJSONObject: result), type: "application/json")
            return "พบ \(response["devices"] as? Int ?? 0) อุปกรณ์ รายละเอียดอยู่ในแชท DRCOMP AI"
        }
    }
}

private struct AranWebLink: Identifiable {
    let url: URL
    var id: URL { url }
}

// MARK: - ลงชื่องาน

/// หน้าลงชื่อเข้า-ออกงาน (ระบบลงเวลาเดิมของร้าน — เงื่อนไขรัศมีสาขา/สาย ตรวจที่เซิร์ฟเวอร์)
struct AranAttendanceView: View {
    private struct Today {
        var name = "", code = "", place = ""
        var checkedIn: String?
        var checkedOut: String?
        var isLate = false
        var jobs: [String] = []

        init(_ json: [String: Any]) {
            func text(_ key: String) -> String? { (json[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            name = text("name") ?? ""
            code = text("employee_code") ?? ""
            // ตอบกลับหลังลงเวลา: "where" คือที่เพิ่งลง ส่วน "place" ยังเป็นค่าก่อนลง
            place = text("where") ?? text("place") ?? ""
            checkedIn = text("checked_in")
            checkedOut = text("checked_out")
            isLate = json["late"] as? Bool ?? false
            jobs = json["jobs"] as? [String] ?? []
        }
    }

    /// ผลลงเวลาที่สำเร็จ → หน้าต่างแจ้งพร้อมรายละเอียด
    private struct Receipt {
        let title: String
        let details: String

        init(_ json: [String: Any], today: Today, isCheckOut: Bool) {
            title = isCheckOut ? "ลงชื่อออกงานสำเร็จ" : "ลงชื่อเข้างานสำเร็จ"
            let time = json["time"] as? String ?? ""
            var lines = [today.code.isEmpty ? today.name : "\(today.name) (\(today.code))", Self.dateText]
            if isCheckOut {
                lines.append("เข้างาน \(today.checkedIn ?? "-") น. · ออกงาน \(time) น.")
                let hours = (json["hours"] as? NSNumber)?.doubleValue ?? (json["hours"] as? String).flatMap(Double.init)
                if let hours { lines.append("รวมเวลาทำงาน \(String(format: "%.1f", hours)) ชม.") }
            } else {
                lines.append("เวลา \(time) น.\(today.isLate ? " (สาย)" : "")")
                if !today.place.isEmpty { lines.append(today.place.hasPrefix("นอกสถานที่") ? today.place : "สถานที่: \(today.place)") }
            }
            details = lines.filter { !$0.isEmpty }.joined(separator: "\n")
        }

        private static var dateText: String {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .buddhist)
            formatter.locale = Locale(identifier: "th_TH")
            formatter.timeZone = TimeZone(identifier: "Asia/Bangkok")
            formatter.dateFormat = "EEEE d MMM yyyy"
            return formatter.string(from: Date())
        }
    }

    @Environment(\.openURL) private var openURL
    @State private var receipt: Receipt?
    @State private var isShowingReceipt = false
    @State private var today: Today?
    @State private var progress: String?
    @State private var message: String?
    @State private var isError = false
    @State private var needsLocation = false
    @State private var isOutside = false
    @State private var outsideName = ""
    @State private var photo: UIImage?
    @State private var isShowingCamera = false
    @State private var isConfirmingCheckOut = false
    @State private var locator = AranOneShotLocation()

    private var isBusy: Bool { progress != nil }
    private var trimmedOutsideName: String { outsideName.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let today {
                    todayCard(today)
                    if today.checkedIn == nil { checkInForm(today) } else if today.checkedOut == nil { checkOutButton }
                }
                if let progress {
                    HStack(spacing: 12) { ProgressView(); Text(progress) }.font(.compound.bodyMD)
                }
                if let message { messageView(message) }
            }
            .padding(16)
        }
        .background(Color.compound.bgCanvasDefault)
        .navigationTitle("ลงชื่อเข้า-ออกงาน")
        .navigationBarTitleDisplayMode(.inline)
        // ปิดระหว่างบันทึกแล้วพนักงานจะไม่รู้ว่าลงเวลาสำเร็จหรือไม่
        .interactiveDismissDisabled(isBusy)
        .navigationBarBackButtonHidden(isBusy)
        .task { if today == nil { await load() } }
        .fullScreenCover(isPresented: $isShowingCamera) {
            AranCameraPicker { image in
                isShowingCamera = false
                if let image { photo = image }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("ลงชื่อออกงานตอนนี้?", isPresented: $isConfirmingCheckOut, titleVisibility: .visible) {
            Button("ลงชื่อออกงาน") { submit(isCheckOut: true) }
            Button("ยกเลิก", role: .cancel) { }
        } message: {
            Text("ลงได้วันละครั้ง")
        }
        .alert(receipt?.title ?? "", isPresented: $isShowingReceipt, presenting: receipt) { _ in
            Button("ตกลง") { }
        } message: { Text($0.details) }
    }

    // MARK: ส่วนประกอบ

    private func todayCard(_ today: Today) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(today.code.isEmpty ? today.name : "\(today.name) (\(today.code))").font(.compound.bodyLGSemibold)
            HStack(alignment: .top) {
                timeColumn("เข้างาน", today.checkedIn, note: today.isLate ? "สาย" : nil)
                timeColumn("ออกงาน", today.checkedOut, note: nil)
            }
            if !today.place.isEmpty { Text(today.place).font(.compound.bodySM).foregroundStyle(.compound.textSecondary) }
            if !today.jobs.isEmpty {
                Text("งานวันนี้: " + today.jobs.joined(separator: " · ")).font(.compound.bodySM).foregroundStyle(.compound.textSecondary)
            }
        }
        .foregroundStyle(.compound.textPrimary)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 16))
    }

    private func timeColumn(_ title: String, _ time: String?, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.compound.bodySM).foregroundStyle(.compound.textSecondary)
            Text(time.map { "\($0) น." } ?? "ยังไม่ลง").font(.compound.headingMDBold)
            if let note { Text(note).font(.compound.bodySMSemibold).foregroundStyle(.compound.textCriticalPrimary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func checkInForm(_ today: Today) -> some View {
        Picker("สถานที่ทำงาน", selection: $isOutside) {
            Text("ที่สาขา").tag(false)
            Text("นอกสถานที่").tag(true)
        }
        .pickerStyle(.segmented)
        .disabled(isBusy)

        if isOutside {
            TextField("ชื่อลูกค้าหรือหน้างาน", text: $outsideName)
                .textFieldStyle(.roundedBorder)
                .disabled(isBusy)
            Button { isShowingCamera = true } label: {
                Label(photo == nil ? "ถ่ายรูปหน้างาน (ไม่บังคับ)" : "มีรูปแล้ว แตะเพื่อถ่ายใหม่",
                      systemImage: photo == nil ? "camera" : "checkmark.circle.fill")
            }
            .disabled(isBusy)
        }
        Button { submit(isCheckOut: false) } label: { Text("ลงชื่อเข้างาน").frame(maxWidth: .infinity) }
            .buttonStyle(.compound(.primary))
            .disabled(isBusy || (isOutside && trimmedOutsideName.isEmpty))
    }

    private var checkOutButton: some View {
        Button { isConfirmingCheckOut = true } label: { Text("ลงชื่อออกงาน").frame(maxWidth: .infinity) }
            .buttonStyle(.compound(.primary))
            .disabled(isBusy)
    }

    private func messageView(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(text, systemImage: isError ? "exclamationmark.triangle" : "checkmark.circle")
                .font(.compound.bodyMD)
                .foregroundStyle(isError ? .compound.textCriticalPrimary : .compound.textSuccessPrimary)
            if needsLocation, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("เปิดการตั้งค่าตำแหน่ง") { openURL(url) }
            } else if today == nil, !isBusy {
                Button("ลองใหม่") { Task { await load() } }
            }
        }
    }

    // MARK: การทำงาน

    private func show(_ text: String, isError: Bool) {
        message = text
        self.isError = isError
    }

    private func post(_ body: [String: Any]) async throws -> [String: Any] {
        try await AranFieldAPI.post("attendance", body: JSONSerialization.data(withJSONObject: body), type: "application/json")
    }

    private func load() async {
        progress = "กำลังดูเวลาวันนี้…"
        message = nil
        defer { progress = nil }
        do {
            let json = try await post(["action": "status"])
            today = Today(json)
            if outsideName.isEmpty { outsideName = json["suggestion"] as? String ?? "" }
        } catch {
            show(error.localizedDescription, isError: true)
        }
    }

    private func submit(isCheckOut: Bool) {
        guard !isBusy else { return }
        let isOutside = isOutside && !isCheckOut
        message = nil
        needsLocation = false
        progress = "กำลังหาตำแหน่ง…"
        Task {
            defer { progress = nil }
            let location = await locator.get()
            if location == nil, !isCheckOut {
                needsLocation = [.denied, .restricted].contains(CLLocationManager().authorizationStatus)
                show(needsLocation ? "แอปยังไม่ได้รับสิทธิ์ใช้ตำแหน่ง จึงลงชื่อเข้างานไม่ได้" : "หาตำแหน่งไม่ได้ ลองออกไปที่โล่งแล้วกดใหม่", isError: true)
                return
            }
            progress = isCheckOut ? "กำลังลงชื่อออกงาน…" : "กำลังลงชื่อเข้างาน…"
            do {
                let json = try await post(body(isCheckOut: isCheckOut, isOutside: isOutside, location: location))
                let result = Today(json)
                today = result
                guard json["ok"] as? Bool == true else {
                    if json["needs_outside"] as? Bool == true { self.isOutside = true }
                    show(json["error"] as? String ?? "ลงเวลาไม่สำเร็จ", isError: true)
                    return
                }
                show("\(isCheckOut ? "ลงชื่อออกงาน" : "ลงชื่อเข้างาน")แล้ว \(json["time"] as? String ?? "") น.", isError: false)
                receipt = Receipt(json, today: result, isCheckOut: isCheckOut)
                isShowingReceipt = true
            } catch {
                // เน็ตหลุดหลังส่ง = เซิร์ฟเวอร์อาจบันทึกไปแล้ว → ดึงสถานะจริงมาแสดงก่อนให้กดซ้ำ
                let reason = error.localizedDescription
                if let json = try? await post(["action": "status"]) { today = Today(json) }
                show("\(reason) ตรวจเวลาด้านบนก่อนกดอีกครั้ง", isError: true)
            }
        }
    }

    private func body(isCheckOut: Bool, isOutside: Bool, location: CLLocation?) -> [String: Any] {
        let device = UIDevice.current
        var body: [String: Any] = ["action": isCheckOut ? "out" : "in",
                                   "mode": isOutside ? "outside" : "branch",
                                   "device": ["platform": "iOS \(device.systemVersion) \(device.model)",
                                              "fingerprint": "ios-" + (device.identifierForVendor?.uuidString ?? "x"),
                                              "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""]]
        if let location {
            body["lat"] = location.coordinate.latitude
            body["lng"] = location.coordinate.longitude
            body["accuracy"] = location.horizontalAccuracy
        }
        if isOutside {
            body["outside_name"] = trimmedOutsideName
            if let photo, let data = AranFieldAPI.jpeg(photo) { body["photo"] = data.base64EncodedString() }
        }
        return body
    }
}

struct AranShortcuts_Previews: PreviewProvider {
    static var previews: some View {
        AranShortcutRow { _ in }.previewDisplayName("หน้าแรก")
        ForEach(AranShortcut.allCases.filter { $0 != .attendance }) { AranShortcutSheet(shortcut: $0).previewDisplayName($0.title) }
    }
}
