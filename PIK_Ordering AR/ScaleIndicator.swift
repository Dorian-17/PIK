//  ScaleIndicator.swift
//  AR_Text
//

import SwiftUI

/// A floating badge showing the current zoom scale.
/// - In Object mode (white bg): appears as a dark pill near the top of the 3D viewport.
/// - In AR mode (dark bg): uses glassmorphism material.
struct ScaleIndicator: View {
    let scale: Float
    var isObjectMode: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
            Text(String(format: "%.0f%%", scale * 100))
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.4), value: scale)
        }
        .foregroundStyle(isObjectMode ? .white : .white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            isObjectMode
                ? AnyShapeStyle(Color.black.opacity(0.55))
                : AnyShapeStyle(.ultraThinMaterial)
        )
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
    }
}

#Preview {
    VStack(spacing: 20) {
        ZStack { Color.white.ignoresSafeArea(); ScaleIndicator(scale: 1.35, isObjectMode: true) }
        ZStack { Color.black.ignoresSafeArea(); ScaleIndicator(scale: 0.8) }
    }
}