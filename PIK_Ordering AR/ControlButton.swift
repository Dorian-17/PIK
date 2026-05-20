//  ControlButton.swift
//  AR_Text
//
//  Created by QIUTIAN on 4/30/26.
//

import SwiftUI

struct ControlButton: View {
    let label: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 120, height: 50)
                .background(.ultraThinMaterial)
                .cornerRadius(25)
        }
    }
}