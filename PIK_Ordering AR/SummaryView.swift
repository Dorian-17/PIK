import SwiftUI

struct SummaryView: View {
    @Environment(OrderStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    
    // Mock blockchain hash
    private let txHash = "0x" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Success Header
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(Color.pikFresh)
                        Text("주문이 준비되었습니다")
                            .font(.title2)
                            .fontWeight(.bold)
                    }
                    .padding(.top, 32)
                    
                    // Order Details Card
                    VStack(alignment: .leading, spacing: 16) {
                        Text("주문 상세")
                            .font(.headline)
                        
                        detailRow(title: "상품", value: "유기농 신선 양배추 (Pako Farms)")
                        detailRow(title: "손질 방식", value: store.selectedPrepStyle)
                        
                        detailRow(title: "두께 설정", value: "\(String(format: "%.1f", store.thicknessMm)) mm")
                        detailRow(title: "총 중량", value: "\(Int(store.weightG)) g")
                        detailRow(title: "크기 환산", value: "\(String(format: "%.2f", store.headsFraction)) 통")
                        detailRow(title: "예상 분량", value: "\(store.servings) 인분")
                        detailRow(title: "예상 칼로리", value: "\(store.calories) kcal")
                        
                        Divider().padding(.vertical, 8)
                        
                        // Price calculation (Mock logic: 3.5 won per gram)
                        let price = Int(store.weightG * 3.5)
                        HStack {
                            Text("총 결제 금액")
                                .font(.headline)
                            Spacer()
                            Text("₩\(price)")
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundStyle(Color.pikAmber)
                        }
                    }
                    .padding(20)
                    .background(Color(uiColor: .systemGray6), in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 20)
                    
                    // Blockchain Badge Mock
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "link")
                            Text("블록체인 투명성 해시 (SS-B)")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        
                        HStack {
                            Text(txHash.prefix(12) + "..." + txHash.suffix(8))
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(.primary)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = txHash
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .foregroundStyle(Color.pikSage)
                            }
                        }
                        .padding(12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .padding(.horizontal, 20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") {
                        dismiss()
                    }
                }
            }
        }
    }
    
    private func detailRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }
}

#Preview {
    SummaryView()
        .environment(OrderStore())
}
