//
// DRCOMP ONE — เมนูลัด จัดตามงานของพนักงาน ใช้คำที่ไม่ต้องรู้ศัพท์ช่าง
//   หน้าแรก       : ไอคอน 8 อัน สองแถว · ขายสินค้า / Staff Analytics / บันทึกค่าคอม เปิดหน้าเว็บ DRCOMP ตรง (เมนูเพิ่มให้ใส่ในกลุ่ม ไม่เพิ่มไอคอน)
//   แชท DRCOMP AI : ปุ่ม "เมนูลัด" เหนือช่องพิมพ์ เปิดกลุ่มเดียวกัน
//   ลงชื่องาน / งานช่าง : ยิง API ตรง (AranFieldTools.swift) ไม่ผ่านการพิมพ์คำสั่งในแชท
//   ถาม AI         : ส่งเป็นคำถามภาษาคน ไม่ใช้คำสั่ง ! จากเมนูของเซิร์ฟเวอร์ เพราะบางคำสั่ง (เช่น !สูตร) บอทไม่รับ
//   รวม DRCOMP    : เส้นทางเดียวกับหน้า /hub ของ DRCOMP Store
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

/// ไอคอนพื้นสี ไอคอนขาว — ชุดและสีเดียวกับ Android / Windows
/// Phosphor Icons แบบ fill (MIT, © 2023 Phosphor Icons) อยู่ใน Assets.xcassets/images/aran
enum AranIcon: String {
    case attendance, ask, products, pos, tools, analytics, content, documents, web
    case profile, leave, commission, expenses, delivery, receipt, overtime, label, wifi, repair

    var color: Color {
        switch self {
        case .attendance, .products, .overtime, .wifi, .profile: Color(red: 0x14 / 255, green: 0x47 / 255, blue: 0xE6 / 255)
        case .ask, .label: Color(red: 0x0B / 255, green: 0x7F / 255, blue: 0x94 / 255)
        case .pos, .commission, .receipt: Color(red: 0x0C / 255, green: 0x83 / 255, blue: 0x46 / 255)
        case .tools, .expenses, .repair, .delivery: Color(red: 0xC2 / 255, green: 0x54 / 255, blue: 0x0A / 255)
        case .analytics: Color(red: 0x6A / 255, green: 0x3F / 255, blue: 0xB8 / 255)
        case .content: Color(red: 0xC0 / 255, green: 0x2A / 255, blue: 0x6B / 255)
        case .documents, .leave: Color(red: 0xC7 / 255, green: 0x36 / 255, blue: 0x2F / 255)
        case .web: Color(red: 0x48 / 255, green: 0x56 / 255, blue: 0x6B / 255)
        }
    }
}

private struct AranIconTile: View {
    let icon: AranIcon
    let size: CGFloat
    var isBusy = false

    var body: some View {
        ZStack {
            if isBusy {
                ProgressView().tint(.white)
            } else {
                Image("images/aran-\(icon.rawValue)").resizable().scaledToFit().frame(width: size / 2, height: size / 2)
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(icon.color, in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// เมนูหน้าแรก เรียงตามนี้ (products เป็นแถบค้นหาใต้ไอคอน)
enum AranShortcut: String, Identifiable, CaseIterable {
    case attendance, ask, products, pos, tools, analytics, commission, documents, web

    var id: String { rawValue }

    var title: String {
        switch self {
        case .attendance: "ลงชื่องาน"
        case .ask: "ถาม AI"
        case .products: "ค้นหาสินค้า"
        case .pos: "ขายสินค้า"
        case .tools: "งานช่าง"
        case .analytics: "Staff Analytics"
        case .commission: "บันทึกค่าคอม"
        case .documents: "เอกสารขาย"
        case .web: "รวม DRCOMP"
        }
    }

    var detail: String? {
        switch self {
        case .products: "ดูราคาและจำนวนที่เหลือ"
        case .pos: "ระบบ POS ขายหน้าร้าน"
        case .analytics: "ผลงานทีมและปฏิทินงาน"
        case .commission: "บันทึกงานขาย งานช่าง และดูยอดของตัวเอง"
        default: nil
        }
    }

    var icon: AranIcon {
        switch self {
        case .attendance: .attendance
        case .ask: .ask
        case .products: .products
        case .pos: .pos
        case .tools: .tools
        case .analytics: .analytics
        case .commission: .commission
        case .documents: .documents
        case .web: .web
        }
    }

    /// มีค่า = แตะแล้วเปิดหน้านี้ของเว็บ DRCOMP เลย ไม่ผ่านแผ่นเมนู
    var path: String? {
        switch self {
        case .pos: "/pos"
        case .analytics: "/staff-analytics"
        case .commission: "/commission-report"
        default: nil
        }
    }
}

/// ไอคอนเมนูลัดบนหน้าแรก
struct AranShortcutRow: View {
    let onOpenRoom: (String) -> Void

    @State private var shortcut: AranShortcut?
    /// เปิดแชทหลังแผ่นปิดแล้ว — เปิดหน้าใหม่ระหว่างที่แผ่นยังปิดไม่เสร็จจะถูก iOS ทิ้ง
    @State private var roomToOpen: String?
    @State private var opening: AranShortcut?
    @State private var link: AranWebLink?

    var body: some View {
        VStack(spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4), spacing: 16) {
                ForEach(AranShortcut.allCases.filter { $0 != .products }) { item in
                    AranShortcutTile(shortcut: item, isBusy: opening == item) { select(item) }
                }
            }
            Button { select(.products) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.compound.iconAccentPrimary).accessibilityHidden(true)
                    Text("ค้นหาสินค้า ดูราคาและของเหลือ").font(.compound.bodyMD).foregroundStyle(.compound.textSecondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color.compound.bgSubtleSecondary, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .fullScreenCover(item: $link) { AranSafariView(url: $0.url).ignoresSafeArea() }
        .sheet(item: $shortcut) {
            if let roomToOpen { onOpenRoom(roomToOpen) }
            roomToOpen = nil
        } content: { item in
            AranShortcutSheet(shortcut: item, onOpenRoom: { roomToOpen = $0 })
        }
    }

    private func select(_ item: AranShortcut) {
        guard opening == nil else { return }
        guard let path = item.path else {
            shortcut = item
            return
        }
        opening = item
        Task {
            link = await AranWebLogin.link(path: path)
            opening = nil
        }
    }
}

private struct AranShortcutTile: View {
    let shortcut: AranShortcut
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                AranIconTile(icon: shortcut.icon, size: 56, isBusy: isBusy)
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
    @State private var link: AranWebLink?
    @State private var isOpening = false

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
                if let path = item.path {
                    Button { openWeb(path) } label: { AranMenuRow(title: item.title, detail: item.detail, icon: item.icon) }
                } else {
                    NavigationLink { destination(item) } label: {
                        AranMenuRow(title: item.title, detail: item.detail, icon: item.icon)
                    }
                }
            }
            if isOpening { AranStatusRow(text: "กำลังเปิดเว็บ…", isBusy: true) }
        }
        .disabled(isOpening)
        .fullScreenCover(item: $link) { AranSafariView(url: $0.url).ignoresSafeArea() }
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
        case .products: AranProductSearchView()
        case .documents: AranDocumentsMenuView()
        case .pos, .analytics, .commission: EmptyView() // เปิดหน้าเว็บตรง (path)
        }
    }

    private func openWeb(_ path: String) {
        isOpening = true
        Task {
            link = await AranWebLogin.link(path: path)
            isOpening = false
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
    let icon: AranIcon

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 12) {
            AranIconTile(icon: icon, size: 40).opacity(isEnabled ? 1 : 0.5)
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

// MARK: - ค้นหาสินค้า

struct AranProduct: Identifiable {
    let id: String, name: String, code: String, unit: String
    let price: Double, salePrice: Double?, stock: Double?
    let isByOrder: Bool
    let image: URL?

    init?(_ json: [String: Any]) {
        guard let id = json["id"] as? String, let name = json["name"] as? String else { return nil }
        self.id = id
        self.name = name
        code = json["code"] as? String ?? ""
        unit = json["unit"] as? String ?? "ชิ้น"
        price = json["price"] as? Double ?? 0
        salePrice = json["sale_price"] as? Double
        stock = json["stock"] as? Double
        isByOrder = json["by_order"] as? Bool ?? false
        image = (json["image"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US")))
    }

    var priceText: String {
        let current = salePrice ?? price
        return current > 0 ? "\(Self.number(current)) บาท" : "ยังไม่ตั้งราคา"
    }

    /// nil = สินค้านี้ร้านไม่นับสต็อก
    var stockText: String? {
        guard let stock else { return nil }
        if stock > 0 { return "มี \(Self.number(stock)) \(unit)" }
        return isByOrder ? "สั่งได้" : "หมด"
    }
}

/// พิมพ์แล้วค้นให้เองจากระบบร้าน (สะกดเพี้ยนหรือพิมพ์ชื่อยี่ห้อเป็นไทยก็เจอ) · แตะเพื่อคัดลอกชื่อและราคาไปตอบลูกค้า
private struct AranProductSearchView: View {
    @State private var query = ""
    @State private var products: [AranProduct] = []
    @State private var message: String?
    @State private var isSearching = false
    @State private var copiedID: String?
    @FocusState private var isFocused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.compound.iconTertiary).accessibilityHidden(true)
                TextField("ชื่อ ยี่ห้อ หรือรุ่น เช่น epson l3250", text: $query)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if isSearching {
                    ProgressView()
                } else if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.compound.iconTertiary).frame(width: 44, height: 44) }
                        .accessibilityLabel("ล้างคำค้น")
                }
            }
            .frame(minHeight: 48)
            .padding(.horizontal, 16)
            .background(Color.compound.bgSubtleSecondary, in: Capsule())
            .padding(16)
            ScrollView {
                LazyVStack(spacing: 8) {
                    if let message { Text(message).font(.compound.bodyMD).foregroundStyle(.compound.textSecondary).multilineTextAlignment(.center).padding(24) }
                    ForEach(products) { product in
                        Button { copy(product) } label: { AranProductRow(product: product, isCopied: copiedID == product.id) }
                            .accessibilityHint("คัดลอกชื่อและราคา")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .buttonStyle(.plain)
        .background(Color.compound.bgCanvasDefault)
        .navigationTitle(AranShortcut.products.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isFocused = true }
        .task(id: trimmed) { await search(trimmed) }
    }

    private func search(_ text: String) async {
        guard text.count >= 2 else {
            products = []
            isSearching = false
            message = "พิมพ์อย่างน้อย 2 ตัวอักษร แตะสินค้าเพื่อคัดลอกชื่อและราคา"
            return
        }
        // รอให้หยุดพิมพ์ก่อน — พิมพ์ต่อ = งานนี้ถูกยกเลิก
        guard await (try? Task.sleep(for: .milliseconds(300))) != nil else { return }
        isSearching = true
        do {
            let body = try JSONSerialization.data(withJSONObject: ["query": text])
            let json = try await AranFieldAPI.post("products", body: body, type: "application/json", timeout: 15)
            guard !Task.isCancelled else { return }
            products = (json["items"] as? [[String: Any]] ?? []).compactMap(AranProduct.init)
            message = products.isEmpty ? "ไม่พบ \"\(text)\" ลองพิมพ์สั้นลง เช่น แค่ยี่ห้อหรือรุ่น" : nil
        } catch {
            guard !Task.isCancelled else { return }
            products = []
            message = "ค้นหาไม่สำเร็จ: \(error.localizedDescription)"
        }
        isSearching = false
    }

    private func copy(_ product: AranProduct) {
        UIPasteboard.general.string = "\(product.name) \(product.priceText)"
        copiedID = product.id
    }
}

struct AranProductRow: View {
    let product: AranProduct
    let isCopied: Bool

    private var stockColor: Color {
        (product.stock ?? 0) > 0 ? .compound.textSuccessPrimary : product.isByOrder ? .compound.textSecondary : .compound.textCriticalPrimary
    }

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: product.image) { $0.resizable().scaledToFit() } placeholder: {
                Image("images/aran-pos").foregroundStyle(.compound.iconTertiary)
            }
            .frame(width: 64, height: 64)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(product.name).font(.compound.bodyMD).foregroundStyle(.compound.textPrimary).lineLimit(2)
                HStack(spacing: 8) {
                    Text(product.priceText).font(.compound.bodyLGSemibold).foregroundStyle(.compound.textPrimary)
                    if product.salePrice != nil {
                        Text(AranProduct.number(product.price)).font(.compound.bodySM).strikethrough().foregroundStyle(.compound.textSecondary)
                    }
                }
                if isCopied {
                    Text("คัดลอกแล้ว").font(.compound.bodySMSemibold).foregroundStyle(.compound.textSecondary)
                } else if let stock = product.stockText {
                    Text(stock).font(.compound.bodySMSemibold).foregroundStyle(stockColor)
                }
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }
}

// MARK: - เว็บ DRCOMP

/// เอกสารขาย: หน้าเดียวกันบนเว็บ เลือกชนิดเอกสารด้วย ?type=
private struct AranDocumentsMenuView: View {
    var body: some View {
        AranWebPagesView(title: AranShortcut.documents.title, pages: [
            .init(title: "ใบเสนอราคา", detail: "ทำใบเสนอราคาและดูที่ส่งไปแล้ว", icon: .documents, path: "/documents?type=quotation"),
            .init(title: "ใบส่งของ", detail: "ออกใบส่งของและดูรายการเดิม", icon: .delivery, path: "/documents?type=delivery"),
            .init(title: "ใบเสร็จ", detail: "ออกใบเสร็จและดูรายการเดิม", icon: .receipt, path: "/documents?type=receipt")
        ])
    }
}

/// งานที่ยังต้องทำบนเว็บ
private struct AranWebMenuView: View {
    var body: some View {
        AranWebPagesView(title: AranShortcut.web.title, hasProfile: true, pages: [
        .init(title: "ลางาน", detail: "ยื่นใบลาและดูผลอนุมัติ", icon: .leave, path: "/leave/my-requests"),
        .init(title: "คอนเทนต์", detail: "คอนเทนต์ออนไลน์ที่รออนุมัติและลงแล้ว", icon: .content, path: "/growth"),
        .init(title: "เบิกค่าใช้จ่าย", detail: "บันทึกค่าใช้จ่ายและติดตามผล", icon: .expenses, path: "/expenses"),
        .init(title: "ขอทำ OT", detail: "ส่งคำขอทำงานล่วงเวลา", icon: .overtime, path: "/employee-app/ot-requests"),
        .init(title: "เมนูทั้งหมด", detail: "เปิดหน้ารวมงานของเว็บ DRCOMP", icon: .web, path: "/hub")
        ])
    }
}

/// รายการหน้าเว็บ DRCOMP — เปิดในแอป (ล็อกอินให้อัตโนมัติผ่าน AranWebLogin)
private struct AranWebPagesView: View {
    struct Page: Identifiable {
        let title: String, detail: String, icon: AranIcon, path: String
        var id: String { path }
    }

    let title: String
    var hasProfile = false
    let pages: [Page]

    @State private var link: AranWebLink?
    @State private var isOpening = false

    var body: some View {
        AranMenuList {
            if hasProfile {
                NavigationLink { AranProfileView() } label: {
                    AranMenuRow(title: "โปรไฟล์ของฉัน", detail: "ข้อมูลพนักงาน วันลาคงเหลือ และ QR ลงเวลา", icon: .profile)
                }
            }
            ForEach(pages) { item in
                Button { open(item.path) } label: { AranMenuRow(title: item.title, detail: item.detail, icon: item.icon) }
            }
            if isOpening { AranStatusRow(text: "กำลังเปิดเว็บ…", isBusy: true) }
        }
        .navigationTitle(title)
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

// MARK: - โปรไฟล์พนักงาน

struct AranProfile {
    struct Row: Identifiable {
        let label: String, value: String
        var isPersonal = false
        /// 0...1 = มีแถบความคืบหน้า
        var progress: Double?
        var id: String { label }
    }

    struct Grade { let letter: String, label: String, month: String, summary: String, detail: String }

    let name: String, position: String
    let avatar: URL?
    let rows: [Row], leave: [Row], stats: [Row], kpi: [Row]
    let kpiMonth: String
    let grade: Grade?
    let qr: String

    init?(_ json: [String: Any]) {
        guard let name = json["name"] as? String, let qr = json["qr"] as? String else { return nil }
        func items(_ value: Any?, _ transform: ([String: Any]) -> Row?) -> [Row] { (value as? [[String: Any]] ?? []).compactMap(transform) }
        func pair(_ row: [String: Any]) -> Row? {
            guard let label = row["label"] as? String, let value = row["value"] as? String else { return nil }
            return Row(label: label, value: value, isPersonal: row["group"] as? String == "personal")
        }
        self.name = name
        self.qr = qr
        position = json["position"] as? String ?? ""
        avatar = (json["avatar"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        rows = items(json["rows"], pair)
        stats = items(json["stats"], pair)
        leave = items(json["leave"]) { row in
            guard let label = row["name"] as? String, let remaining = row["remaining"] as? Double, let total = row["total"] as? Double, total > 0 else { return nil }
            return Row(label: label, value: "เหลือ \(AranProduct.number(remaining)) จาก \(AranProduct.number(total)) วัน", progress: min(max(remaining / total, 0), 1))
        }
        let kpi = json["kpi"] as? [String: Any]
        kpiMonth = kpi?["month"] as? String ?? ""
        self.kpi = items(kpi?["items"]) { row in
            guard let label = row["label"] as? String, let value = row["value"] as? String, let target = row["target"] as? String, let percent = row["pct"] as? Double else { return nil }
            return Row(label: label, value: "\(value) / \(target)", progress: min(max(percent / 100, 0), 1))
        }
        grade = (json["ai"] as? [String: Any]).flatMap { ai in
            guard let letter = ai["grade"] as? String else { return nil }
            func text(_ key: String) -> String { ai[key] as? String ?? "" }
            return Grade(letter: letter, label: text("label"), month: text("month"), summary: text("summary"), detail: text("detail"))
        }
    }
}

struct AranInsight {
    let summary: String, good: [String], next: [String]

    init?(_ json: [String: Any]) {
        guard let summary = json["summary"] as? String, !summary.isEmpty else { return nil }
        self.summary = summary
        good = json["good"] as? [String] ?? []
        next = json["next"] as? [String] ?? []
    }
}

/// ข้อมูลของตัวเองจากระบบร้าน + QR ให้หน้าลงเวลาของเว็บร้านสแกน (อายุ 5 นาที ขอใหม่เองทุก 4 นาทีขณะเปิดหน้าอยู่)
private struct AranProfileView: View {
    @State private var profile: AranProfile?
    @State private var errorText: String?
    @State private var attempt = 0
    @State private var link: AranWebLink?
    @State private var isOpening = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let profile {
                    AranProfileContent(profile: profile)
                    Button { edit() } label: { Text(isOpening ? "กำลังเปิดเว็บ…" : "แก้ไขข้อมูลบนเว็บ").frame(maxWidth: .infinity) }
                        .buttonStyle(.compound(.secondary))
                        .disabled(isOpening)
                } else if let errorText {
                    Text(errorText).font(.compound.bodyMD).foregroundStyle(.compound.textCriticalPrimary).multilineTextAlignment(.center)
                    Button { attempt += 1 } label: { Text("ลองอีกครั้ง").frame(maxWidth: .infinity) }.buttonStyle(.compound(.secondary))
                } else {
                    AranStatusRow(text: "กำลังโหลดโปรไฟล์…", isBusy: true)
                }
            }
            .padding(16)
        }
        .background(Color.compound.bgCanvasDefault)
        .navigationTitle("โปรไฟล์ของฉัน")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $link) { AranSafariView(url: $0.url).ignoresSafeArea() }
        .task(id: attempt) {
            while !Task.isCancelled {
                await load()
                guard profile != nil, await (try? Task.sleep(for: .seconds(240))) != nil else { return }
            }
        }
    }

    private func load() async {
        errorText = nil
        do {
            let json = try await AranFieldAPI.post("profile", body: Data("{}".utf8), type: "application/json", timeout: 20)
            guard !Task.isCancelled else { return }
            profile = AranProfile(json)
            if profile == nil { errorText = "อ่านข้อมูลโปรไฟล์ไม่ได้" }
        } catch {
            guard !Task.isCancelled else { return }
            // ไม่ค้าง QR ที่หมดอายุไว้ให้สแกน
            profile = nil
            errorText = "โหลดโปรไฟล์ไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    private func edit() {
        isOpening = true
        Task {
            link = await AranWebLogin.link(path: "/settings/profile")
            isOpening = false
        }
    }
}

struct AranProfileContent: View {
    let profile: AranProfile

    @State private var isShowingQR = false
    @State private var isShowingDetail = false
    @State private var insight: AranInsight?
    @State private var isAnalysing = false
    @State private var insightError: String?

    init(profile: AranProfile, insight: AranInsight? = nil) {
        self.profile = profile
        _insight = State(initialValue: insight)
    }

    var body: some View {
        VStack(spacing: 16) {
            header
            qrCard
            performance
            card(title: "วันลาคงเหลือ", rows: profile.leave)
            card(title: "การทำงาน", rows: profile.rows.filter { !$0.isPersonal })
            card(title: "ข้อมูลส่วนตัว", rows: profile.rows.filter(\.isPersonal))
        }
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        VStack(spacing: 20) {
            HStack(spacing: 16) {
                AsyncImage(url: profile.avatar) { $0.resizable().scaledToFill() } placeholder: {
                    ZStack {
                        Color.white
                        Text(profile.name.prefix(1)).font(.system(size: 32, weight: .semibold)).foregroundStyle(AranIcon.profile.color)
                    }
                }
                .frame(width: 80, height: 80)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 3))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name).font(.compound.headingMDBold)
                    Text(profile.position).font(.compound.bodyMD).opacity(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !profile.stats.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(profile.stats) { stat in
                        VStack(spacing: 2) {
                            Text(stat.value).font(.compound.bodyLGSemibold)
                            Text(stat.label).font(.compound.bodySM).opacity(0.85)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, 12)
                .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(AranIcon.profile.color, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var qrCard: some View {
        VStack(spacing: 16) {
            Button { isShowingQR.toggle() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "qrcode").font(.system(size: 24)).foregroundStyle(AranIcon.profile.color).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("QR ลงเวลา").font(.compound.bodyLGSemibold).foregroundStyle(.compound.textPrimary)
                        Text("ให้เครื่องของร้านสแกนที่หน้าลงเวลา").font(.compound.bodySM).foregroundStyle(.compound.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isShowingQR ? "chevron.up" : "chevron.down").foregroundStyle(.compound.iconSecondary).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isShowingQR ? "ซ่อน QR" : "แสดง QR")
            if isShowingQR, let image = Self.qrImage(profile.qr) {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(width: 208, height: 208)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel("QR ลงเวลาของฉัน")
            }
        }
        .aranCard()
    }

    private var performance: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading(profile.kpiMonth.isEmpty ? "ผลงานของฉัน" : "ผลงาน \(profile.kpiMonth)")
            ForEach(profile.kpi) { row($0) }
            if let insight {
                VStack(alignment: .leading, spacing: 12) {
                    Text(insight.summary).font(.compound.bodyMD).foregroundStyle(.compound.textPrimary)
                    bullets("ทำได้ดี", icon: "checkmark.circle.fill", color: .compound.iconSuccessPrimary, insight.good)
                    bullets("ลองทำต่อ", icon: "arrow.right.circle.fill", color: AranIcon.profile.color, insight.next)
                    Text("AI วิเคราะห์จากข้อมูลในระบบ อาจคลาดเคลื่อนได้").font(.compound.bodySM).foregroundStyle(.compound.textSecondary)
                }
                .textSelection(.enabled)
            } else {
                if let insightError { Text(insightError).font(.compound.bodySM).foregroundStyle(.compound.textCriticalPrimary) }
                Button { analyse() } label: {
                    HStack(spacing: 8) {
                        if isAnalysing { ProgressView() }
                        Text(isAnalysing ? "AI กำลังวิเคราะห์…" : "ให้ AI วิเคราะห์เดือนนี้")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.compound(.secondary))
                .disabled(isAnalysing)
            }
            if let grade = profile.grade {
                Divider()
                gradeView(grade)
            }
        }
        .aranCard()
    }

    private func gradeView(_ grade: AranProfile.Grade) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(grade.letter).font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Self.gradeColor(grade.letter), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(grade.label).font(.compound.bodyLGSemibold).foregroundStyle(.compound.textPrimary)
                    Text("ผลประเมิน AI ล่าสุด · \(grade.month)").font(.compound.bodySM).foregroundStyle(.compound.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            if !grade.summary.isEmpty { Text(grade.summary).font(.compound.bodyMD).foregroundStyle(.compound.textPrimary) }
            if !grade.detail.isEmpty {
                if isShowingDetail { Text(grade.detail).font(.compound.bodyMD).foregroundStyle(.compound.textPrimary).textSelection(.enabled) }
                Button(isShowingDetail ? "ย่อ" : "อ่านรายละเอียด") { isShowingDetail.toggle() }.font(.compound.bodyMD).frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private func bullets(_ title: String, icon: String, color: Color, _ items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.compound.bodySMSemibold).foregroundStyle(.compound.textSecondary)
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: icon).foregroundStyle(color).accessibilityHidden(true)
                        Text(item).font(.compound.bodyMD).foregroundStyle(.compound.textPrimary)
                    }
                }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.compound.bodyLGSemibold).foregroundStyle(.compound.textPrimary).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func card(title: String, rows: [AranProfile.Row]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                heading(title)
                ForEach(rows) { row($0) }
            }
            .aranCard()
        }
    }

    private func row(_ row: AranProfile.Row) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 16) {
                Text(row.label).font(.compound.bodyMD).foregroundStyle(.compound.textSecondary)
                Spacer(minLength: 0)
                Text(row.value).font(.compound.bodyMD).monospacedDigit().foregroundStyle(.compound.textPrimary).multilineTextAlignment(.trailing).textSelection(.enabled)
            }
            if let progress = row.progress { ProgressView(value: progress).tint(AranIcon.profile.color).accessibilityHidden(true) }
        }
        .accessibilityElement(children: .combine)
    }

    private func analyse() {
        isAnalysing = true
        insightError = nil
        Task {
            do {
                let json = try await AranFieldAPI.post("profile-ai", body: Data("{}".utf8), type: "application/json", timeout: 75)
                insight = AranInsight(json)
                if insight == nil { insightError = "อ่านผลวิเคราะห์ไม่ได้" }
            } catch {
                insightError = "วิเคราะห์ไม่สำเร็จ: \(error.localizedDescription)"
            }
            isAnalysing = false
        }
    }

    private static func gradeColor(_ letter: String) -> Color {
        switch letter {
        case "A": Color(red: 0.08, green: 0.5, blue: 0.24)
        case "B": AranIcon.profile.color
        case "C": Color(red: 0.71, green: 0.33, blue: 0.04)
        default: Color(red: 0.73, green: 0.11, blue: 0.11)
        }
    }

    static func qrImage(_ text: String) -> UIImage? {
        let filter = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(text.utf8), "inputCorrectionLevel": "M"])
        guard let output = filter?.outputImage?.transformed(by: .init(scaleX: 8, y: 8)),
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

private extension View {
    func aranCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                AranMenuRow(title: "อ่านฉลากสินค้า", detail: "ถ่ายรูปฉลาก แล้วได้ยี่ห้อ รุ่น ซีเรียล และประกัน", icon: .label)
            }
            Button { scan() } label: {
                AranMenuRow(title: "ค้นหาอุปกรณ์ใน Wi-Fi", detail: "ดูว่ามีกล้อง เครื่องบันทึก หรือเครื่องพิมพ์ต่ออยู่ที่ไหนบ้าง", icon: .wifi)
            }
            Button { Task { repairURL = await AranWebLogin.link(path: "/repair") } } label: {
                AranMenuRow(title: "ใบงานซ่อม", detail: "เปิดงานซ่อมบนเว็บ DRCOMP", icon: .repair)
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
        ForEach(AranShortcut.allCases.filter { $0 != .attendance && $0.path == nil }) { AranShortcutSheet(shortcut: $0).previewDisplayName($0.title) }
    }
}
