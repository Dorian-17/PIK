//  CoachingOverlay.swift
//  AR_Text
//
//  Created by QIUTIAN on 4/30/26.
//

import SwiftUI

struct CoachingOverlay: View {
    let arState: ARState
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: arState.icon)
                .font(.system(size: 24))
                .foregroundStyle(.white)
            
            Text(arState.message)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial)
        .cornerRadius(20)
        .shadow(radius: 10)
    }
}