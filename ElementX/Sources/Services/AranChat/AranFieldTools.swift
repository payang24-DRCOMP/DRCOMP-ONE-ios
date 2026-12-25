//
// DRCOMP ONE — เครื่องมือช่างหน้างาน (แถวปุ่มใต้เมนูบอท ในห้องที่มี DRCOMP AI) · ชุดเดียวกับ Android AranFieldTools.kt
//   🏷️ อ่านฉลาก : ถ่ายรูปฉลาก → server อ่านยี่ห้อ/รุ่น/ซีเรียล + เช็กประกัน + ปุ่มเปิดใบงานซ่อม (ผลขึ้นในแชทกับ DRCOMP AI)
//   🕘 ลงเวลา   : เข้า/ออกงาน ผ่านระบบลงเวลาเดิมของร้าน (/employee-app → time_attendance — เงื่อนไขรัศมีสาขา/นอกสถานที่/สาย อยู่ที่ร้าน)
//                 นอกสถานที่ = ชื่อหน้างาน (เสนอจากปฏิทินทีม) + รูปหน้างาน (ข้ามได้)
//   📡 สแกนแลน : iOS ส่ง multicast (SADP/ONVIF) ไม่ได้ถ้าไม่มีสิทธิ์พิเศษจาก Apple (com.apple.developer.networking.multicast)
//               → สแกนพอร์ต 80/443/554/8000/37777/9100 ทั้งวง /24 แทน (ไม่ได้รุ่น/ซีเรียล แต่รู้ว่า IP ไหนเป็นกล้อง/NVR/เครื่องพิมพ์)
//   server: drcomp-chat/bot/field.mjs  POST /api/notify/field/{label,attendance,lanscan} (X-AranChat-OpenID)
//   ⚠️ เขียนบน Linux ยังไม่เคย build — ต้องเพิ่ม NSLocalNetworkUsageDescription ใน target.yml (ดู aranchat/DRCOMP.md)
//
// SPDX-License-Identifier: AGPL-3.0-only
//

import CoreLocation
import Network
import os
import SwiftUI
import UIKit

enum AranFieldAPI {
    static func post(_ kind: String, body: Data, type: String) async throws -> [String: Any] {
        guard let client = AranSession.client else { throw URLError(.userAuthenticationRequired) }
        let server = try client.userId().split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
        guard let url = URL(string: "https://app.\(server)/api/notify/field/\(kind)") else { throw URLError(.badURL) }
        let token = try await client.requestOpenidToken()
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue(type, forHTTPHeaderField: "Content-Type")
        req.setValue(token.accessToken, forHTTPHeaderField: "X-AranChat-OpenID")
        req.httpBody = body
        let (data, res) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (res as? HTTPURLResponse)?.statusCode == 200 else {
            throw NSError(domain: "drcomp", code: 1, userInfo: [NSLocalizedDescriptionKey: json["error"] as? String ?? "ส่งไม่สำเร็จ"])
        }
        return json
    }

    /// ย่อรูปด้านยาว ≤ 1600 px เป็น JPEG
    static func jpeg(_ image: UIImage, max: CGFloat = 1600) -> Data? {
        let scale = min(1, max / Swift.max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let out = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return out.jpegData(compressionQuality: 0.85)
    }
}

/// ตำแหน่งปัจจุบันครั้งเดียว
@MainActor
final class AranOneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var cont: CheckedContinuation<CLLocation?, Never>?
    private var requestID = 0

    func get() async -> CLLocation? {
        finish(nil)
        requestID += 1
        let id = requestID
        return await withCheckedContinuation { c in
            cont = c
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestLocation() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                // ตัวจับเวลาของคำขอเก่าห้ามยกเลิกคำขอใหม่
                if self?.requestID == id { self?.finish(nil) }
            }
        }
    }

    private func finish(_ loc: CLLocation?) { cont?.resume(returning: loc); cont = nil }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in
            guard cont != nil else { return }
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
            case .denied, .restricted: finish(nil)
            default: break
            }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in finish(locations.last) }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in finish(nil) }
    }
}

/// กล้องถ่ายรูป (UIImagePickerController)
struct AranCameraPicker: UIViewControllerRepresentable {
    let onDone: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) { }
    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (UIImage?) -> Void
        init(onDone: @escaping (UIImage?) -> Void) { self.onDone = onDone }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onDone(nil) }
    }
}

/// สแกนพอร์ตวง /24 ของ Wi-Fi ที่ต่ออยู่
enum AranLanScan {
    static func localIPv4() -> String? {
        var addr: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let i = ptr.pointee
            guard i.ifa_addr.pointee.sa_family == UInt8(AF_INET), String(cString: i.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(i.ifa_addr, socklen_t(i.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            addr = String(cString: host)
        }
        return addr
    }

    nonisolated static func probe(_ ip: String, _ port: UInt16) async -> Bool {
        await withCheckedContinuation { c in
            let conn = NWConnection(host: NWEndpoint.Host(ip), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
            let isDone = OSAllocatedUnfairLock(initialState: false)
            // เรียกได้จากหลายเธรดพร้อมกัน แต่ต้อง resume ครั้งเดียว
            let finish: @Sendable (Bool) -> Void = { ok in
                let isFirst = isDone.withLock { done in
                    defer { done = true }
                    return !done
                }
                guard isFirst else { return }
                conn.cancel()
                c.resume(returning: ok)
            }
            conn.stateUpdateHandler = { state in
                if case .ready = state { finish(true) }
                if case .failed = state { finish(false) }
            }
            conn.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { finish(false) }
        }
    }

    static func run(progress: @escaping (String) -> Void) async throws -> [String: Any] {
        guard let me = localIPv4() else { throw NSError(domain: "drcomp", code: 2, userInfo: [NSLocalizedDescriptionKey: "ยังไม่ได้ต่อ Wi-Fi"]) }
        let base = me.split(separator: ".").dropLast().joined(separator: ".")
        let ports: [UInt16] = [80, 443, 554, 8000, 8080, 37777, 9100]
        progress("📡 สแกน \(base).0/24 …")
        var found: [String: [UInt16]] = [:]
        await withTaskGroup(of: (String, UInt16, Bool).self) { group in
            var pending = 0
            for host in 1...254 where "\(base).\(host)" != me {
                for port in ports {
                    if pending >= 48 { if let r = await group.next(), r.2 { found[r.0, default: []].append(r.1) }; pending -= 1 }
                    let ip = "\(base).\(host)"
                    group.addTask { (ip, port, await probe(ip, port)) }
                    pending += 1
                }
            }
            for await r in group where r.2 { found[r.0, default: []].append(r.1) }
        }
        let devices: [[String: Any]] = found.keys.sorted { (Int($0.split(separator: ".").last ?? "") ?? 0) < (Int($1.split(separator: ".").last ?? "") ?? 0) }.map { ip in
            let p = found[ip]!.sorted()
            let vendor = p.contains(8000) ? "Hikvision?" : p.contains(37777) ? "Dahua?" : p.contains(9100) ? "เครื่องพิมพ์?" : p.contains(554) ? "กล้อง (RTSP)?" : ""
            return ["ip": ip, "vendor": vendor, "ports": p.map(Int.init), "via": "port"]
        }
        return ["network": ["ip": me, "subnet": "\(base).0/24"], "devices": devices]
    }
}

/// แถวปุ่มเครื่องมือช่าง
struct AranFieldToolsRow: View {
    @State private var status: String?
    @State private var busy = false
    @State private var cameraFor: String?
    @State private var pendingLocation: CLLocation?
    @State private var locator = AranOneShotLocation()
    @State private var attendance: [String: Any]?
    @State private var showAttendance = false
    @State private var showOutside = false
    @State private var outsideName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    tool("🏷️ อ่านฉลาก") { cameraFor = "label" }
                    tool("🕘 ลงเวลาเข้า-ออก") { openAttendance() }
                    tool("📡 สแกนแลน") { scan() }
                }
                .padding(.horizontal, 12)
            }
            if let status {
                Text(status).font(.compound.bodyXS).foregroundStyle(.compound.textSecondary).padding(.horizontal, 16)
                    .onTapGesture { if !busy { self.status = nil } }
            }
        }
        .confirmationDialog(attendanceTitle, isPresented: $showAttendance, titleVisibility: .visible) {
            if checkedIn == nil {
                Button("เข้างานที่สาขา") { locate { sendAttendance(action: "in", mode: "branch", photo: nil) } }
                Button("นอกสถานที่…") { showOutside = true }
            } else if checkedOut == nil {
                Button("ลงเวลาออกงาน") { locate { sendAttendance(action: "out", mode: "branch", photo: nil) } }
            }
            Button("ปิด", role: .cancel) { }
        } message: {
            Text(attendanceMessage)
        }
        .alert("ลงเวลานอกสถานที่", isPresented: $showOutside) {
            TextField("ชื่อสถานที่/หน้างาน", text: $outsideName)
            Button("ถัดไป: ถ่ายรูป") { locate { cameraFor = "outside" } }
            Button("ยกเลิก", role: .cancel) { }
        } message: {
            Text(jobs.isEmpty ? "บันทึกพร้อมพิกัด GPS และรูปหน้างาน" : "งานของคุณวันนี้: " + jobs.joined(separator: " · "))
        }
        .sheet(item: Binding(get: { cameraFor.map { AranSheetID(id: $0) } }, set: { cameraFor = $0?.id })) { sheet in
            AranCameraPicker { image in
                cameraFor = nil
                photoTaken(image, purpose: sheet.id)
            }
            .ignoresSafeArea()
        }
    }

    private func tool(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: { status = nil; action() }) {
            Text(label).font(.compound.bodySMSemibold).foregroundStyle(busy ? .compound.textDisabled : .compound.textPrimary)
                .lineLimit(1).padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.compound.bgSubtleSecondary, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private func run(_ start: String, _ work: @escaping () async throws -> String) {
        busy = true
        status = start
        Task {
            do { let msg = try await work(); status = msg.isEmpty ? nil : msg } catch { status = "⚠️ \(error.localizedDescription)" }
            busy = false
        }
    }

    private func photoTaken(_ image: UIImage?, purpose: String) {
        let data = image.flatMap { AranFieldAPI.jpeg($0) }
        if purpose == "label" {
            guard let data else { status = "ยกเลิกแล้ว"; return }
            run("🏷️ กำลังอ่านฉลาก…") {
                _ = try await AranFieldAPI.post("label", body: data, type: "image/jpeg")
                return "🏷️ อ่านฉลากแล้ว — ผลอยู่ในแชทกับ DRCOMP AI"
            }
        } else if purpose == "outside" {
            sendAttendance(action: "in", mode: "outside", photo: data)
        }
    }

    // MARK: ลงเวลา

    private var checkedIn: String? { (attendance?["checked_in"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    private var checkedOut: String? { (attendance?["checked_out"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    private var jobs: [String] { attendance?["jobs"] as? [String] ?? [] }
    private var attendanceTitle: String { "🕘 ลงเวลา — \(attendance?["name"] as? String ?? "") (\(attendance?["employee_code"] as? String ?? ""))" }
    private var attendanceMessage: String {
        if let i = checkedIn, let o = checkedOut { return "เข้างาน \(i) น. · ออกงาน \(o) น. — วันนี้ลงเวลาครบแล้ว" }
        if let i = checkedIn { return "เข้างาน \(i) น.\(attendance?["late"] as? Bool == true ? " (สาย)" : "") · \(attendance?["place"] as? String ?? "")\nยังไม่ได้ลงเวลาออกงาน" }
        return "วันนี้ยังไม่ได้ลงเวลาเข้างาน\nอยู่ที่สาขา = ต้องอยู่ในรัศมีสาขา · ออกงานข้างนอก = เลือก \"นอกสถานที่\""
    }

    private func openAttendance() {
        run("🕘 กำลังดูเวลาวันนี้…") {
            let r = try await AranFieldAPI.post("attendance", body: JSONSerialization.data(withJSONObject: ["action": "status"]), type: "application/json")
            attendance = r
            outsideName = r["suggestion"] as? String ?? ""
            showAttendance = true
            return ""
        }
    }

    /// หาตำแหน่งแล้วทำต่อ
    private func locate(then next: @escaping () -> Void) {
        busy = true
        status = "📍 กำลังหาตำแหน่ง GPS…"
        Task {
            pendingLocation = await locator.get()
            busy = false
            status = nil
            next()
        }
    }

    private func sendAttendance(action: String, mode: String, photo: Data?) {
        run(action == "out" ? "🕔 กำลังลงเวลาออกงาน…" : "🕘 กำลังลงเวลาเข้างาน…") {
            var body: [String: Any] = ["action": action, "mode": mode,
                                       "device": ["platform": "iOS \(UIDevice.current.systemVersion) \(UIDevice.current.model)",
                                                  "fingerprint": "ios-" + (UIDevice.current.identifierForVendor?.uuidString ?? "x"),
                                                  "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""]]
            if mode == "outside" { body["outside_name"] = outsideName.trimmingCharacters(in: .whitespaces) }
            if let loc = pendingLocation {
                body["lat"] = loc.coordinate.latitude
                body["lng"] = loc.coordinate.longitude
                body["accuracy"] = loc.horizontalAccuracy
            }
            if let photo { body["photo"] = photo.base64EncodedString() }
            let r = try await AranFieldAPI.post("attendance", body: JSONSerialization.data(withJSONObject: body), type: "application/json")
            if r["ok"] as? Bool == true {
                let time = r["time"] as? String ?? ""
                return action == "out" ? "🕔 ลงเวลาออกงาน \(time) น. แล้ว" : "🕘 ลงเวลาเข้างาน \(time) น.\(r["late"] as? Bool == true ? " (สาย)" : "") · \(r["where"] as? String ?? "")"
            }
            if r["needs_outside"] as? Bool == true {
                attendance = r
                showOutside = true
            }
            return "⚠️ \(r["error"] as? String ?? "ลงเวลาไม่สำเร็จ")"
        }
    }

    private func scan() {
        run("📡 เริ่มสแกน (~20 วิ)…") {
            let r = try await AranLanScan.run { msg in Task { @MainActor in status = msg } }
            let res = try await AranFieldAPI.post("lanscan", body: JSONSerialization.data(withJSONObject: r), type: "application/json")
            return "📡 สแกนเสร็จ (กล้อง/NVR \(res["cameras"] as? Int ?? 0)) — ผลและคำวิเคราะห์อยู่ในแชทกับ DRCOMP AI"
        }
    }
}

private struct AranSheetID: Identifiable { let id: String }
