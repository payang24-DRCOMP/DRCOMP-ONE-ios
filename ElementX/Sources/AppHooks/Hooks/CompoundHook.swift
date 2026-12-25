//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI
import UIKit

nonisolated protocol CompoundHookProtocol: Sendable {
    @MainActor func override(colors: CompoundColors, uiColors: CompoundUIColors)
}

/// DRCOMP ONE: สีหลักของแบรนด์บนปุ่ม/ลิงก์/ไอคอนเน้น — ชุดเดียวกับ Android (`AranChatBrand.semanticColors`)
struct DefaultCompoundHook: CompoundHookProtocol {
    func override(colors: CompoundColors, uiColors: CompoundUIColors) {
        // โหมดมืดใช้น้ำเงินสว่าง #6B9BFF คู่ตัวหนังสือเข้ม: น้ำเงินเข้มบนพื้นดำอ่านไม่ออก
        // @Sendable จำเป็น: SwiftUI เรียกจากเธรดวาดภาพเบื้องหลัง ถ้าเป็น MainActor แอปเด้งทันที
        let brand = UIColor { @Sendable traits in traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x6B / 255, green: 0x9B / 255, blue: 0xFF / 255, alpha: 1)
            : UIColor(red: 0x14 / 255, green: 0x47 / 255, blue: 0xE6 / 255, alpha: 1)
        }
        let pressed = UIColor { @Sendable traits in traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x56 / 255, green: 0x7C / 255, blue: 0xCC / 255, alpha: 1)
            : UIColor(red: 0x10 / 255, green: 0x39 / 255, blue: 0xB8 / 255, alpha: 1)
        }

        let solid: [(KeyPath<CompoundUIColorTokens, UIColor> & Sendable, KeyPath<CompoundColorTokens, Color> & Sendable, UIColor)] = [
            (\.bgActionPrimaryRest, \.bgActionPrimaryRest, brand),
            (\.bgActionPrimaryHovered, \.bgActionPrimaryHovered, pressed),
            (\.bgActionPrimaryPressed, \.bgActionPrimaryPressed, pressed),
            (\.bgAccentRest, \.bgAccentRest, brand),
            (\.bgAccentHovered, \.bgAccentHovered, pressed),
            (\.bgAccentPressed, \.bgAccentPressed, pressed),
            (\.iconAccentPrimary, \.iconAccentPrimary, brand),
            (\.iconAccentTertiary, \.iconAccentTertiary, brand),
            (\.textActionAccent, \.textActionAccent, brand),
            // หัวหน้ารายการแชท: พื้นเรียบ ไม่มีแสงไล่สี
            (\.gradientSubtleStop1, \.gradientSubtleStop1, .clear),
            (\.gradientSubtleStop2, \.gradientSubtleStop2, .clear),
            (\.gradientSubtleStop3, \.gradientSubtleStop3, .clear),
            (\.gradientSubtleStop4, \.gradientSubtleStop4, .clear),
            (\.gradientSubtleStop5, \.gradientSubtleStop5, .clear)
        ]
        for (uiKeyPath, keyPath, color) in solid {
            uiColors.override(uiKeyPath, with: color)
            colors.override(keyPath, with: Color(uiColor: color))
        }
    }
}
