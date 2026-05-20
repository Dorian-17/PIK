//  FreshnessOverlay.swift
//  AR_Text
//
//  Clean Minimalism redesign for Trust Data Metadata

import SwiftUI

struct TrustDataGrid: View {
    var body: some View {
        HStack(spacing: 6) {
            DataColumn(label: "아삭도", value: "99%")
            DataColumn(label: "맛 밀도", value: "96%")
            DataColumn(label: "신선도 유지력", value: "98%")
            DataColumn(label: "안심 세척도", value: "100%(Pass)")
        }
    }
}

private struct DataColumn: View {
    let label: String
    let value: String
    
    var body: some View {
        VStack(spacing: 8) {
            // Label row — fixed height so all labels align horizontally
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.black) // #000000
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(Color(red: 0.96, green: 0.96, blue: 0.96), in: RoundedRectangle(cornerRadius: 6))
            
            // Value row — fixed height so all values align horizontally
            Text(value)
                .font(.system(size: 14, weight: .bold))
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
