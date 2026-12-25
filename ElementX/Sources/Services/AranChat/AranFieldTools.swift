//
// DRCOMP ONE — เครื่องมือช่างหน้างาน (หน้าจออยู่ที่ AranShortcuts.swift) · ชุดเดียวกับ Android AranFieldTools.kt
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
    static func post(_ kind: String, body: Data, type: String, timeout: TimeInterval = 90) async throws -> [String: Any] {
        guard let client = AranSession.client else { throw URLError(.userAuthenticationRequired) }
        let server = try client.userId().split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
        guard let url = URL(string: "https://app.\(server)/api/notify/field/\(kind)") else { throw URLError(.badURL) }
        let token = try await client.requestOpenidToken()
        var req = URLRequest(url: url, timeoutInterval: timeout)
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
