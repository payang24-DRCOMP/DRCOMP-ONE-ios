//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// DRCOMP ONE: พื้นเรียบบนหน้าเปิดแอปและหน้าเข้าสู่ระบบ ให้โลโก้เป็นจุดเด่นเดียว (เดิมเป็นภาพไล่สี)
struct AuthenticationStartScreenBackgroundImage: View {
    var body: some View {
        Color.compound.bgCanvasDefault
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
