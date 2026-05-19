//  FreshnessOverlay.swift
//  AR_Text
//
//  Clean Minimalism redesign for Trust Data Metadata

import SwiftUI

struct TrustDataGrid: View {
    let blockchainId = "cucumber-424893758239"
    
    var body: some View {
        VStack(spacing: 12) {
            Text(blockchainId)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Color(white: 0.6)) // Muted text
            
            HStack(spacing: 6) {
                DataColumn(label: "아삭도", value: "98%")
                DataColumn(label: "맛 밀도", value: "98%")
                DataColumn(label: "신선도 유지력", value: "97%")
                DataColumn(label: "안심 세척도", value: "100%(Pass)")
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct DataColumn: View {
    let label: String
    let value: String
    
    var body: some View {
        VStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(red: 0.3, green: 0.3, blue: 0.3)) // text-gray-600
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color(red: 0.96, green: 0.96, blue: 0.96), in: RoundedRectangle(cornerRadius: 6)) // bg-gray-50
            
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(red: 0.1, green: 0.1, blue: 0.1)) // text-gray-900
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    ZStack {
        Color.white.ignoresSafeArea()
        TrustDataGrid()
            .padding(20)
    }
}
