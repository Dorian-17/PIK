//  ViewModeSwitcher.swift
//  AR_Text
//
//  Created by QIUTIAN on 4/30/26.
//

import SwiftUI

struct ViewModeSwitcher: View {
    @Binding var viewMode: ViewMode
    
    var body: some View {
        HStack(spacing: 0) {
            Button(action: {
                withAnimation {
                    viewMode = .ar
                }
            }) {
                Text("AR")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(viewMode == .ar ? .white : .white.opacity(0.6))
                    .frame(width: 80, height: 36)
                    .background(viewMode == .ar ? .white.opacity(0.2) : .clear)
            }
            
            Button(action: {
                withAnimation {
                    viewMode = .object
                }
            }) {
                Text("Object")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(viewMode == .object ? .white : .white.opacity(0.6))
                    .frame(width: 80, height: 36)
                    .background(viewMode == .object ? .white.opacity(0.2) : .clear)
            }
        }
        .background(.ultraThinMaterial)
        .cornerRadius(18)
    }
}