//  FreshnessOverlay.swift
//  AR_Text
//
//  Clean Minimalism redesign for Trust Data Metadata

import SwiftUI

struct TrustDataGrid: View {
    var body: some View {
        HStack(spacing: 12) {
            DataColumn(label: "아삭도", value: "98%")
            DataColumn(label: "맛 밀도", value: "98%")
            DataColumn(label: "신선도 유지력", value: "97%")
            DataColumn(label: "안심 세척도", value: "100%(Pass)")
        }
    }
}

private struct DataColumn: View {
    let label: String
    let value: String
    
    var body: some View {
        VStack(spacing: 8) {
            // Label pill — light gray background #F4F5F8 with slightly rounded corners
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(red: 0.05, green: 0.05, blue: 0.05))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(Color(red: 0.957, green: 0.961, blue: 0.973), in: RoundedRectangle(cornerRadius: 6))
            
            // Value row — centered and spaced nicely
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(red: 0.388, green: 0.396, blue: 0.443)) // #636571
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity)
                .frame(height: 18)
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
