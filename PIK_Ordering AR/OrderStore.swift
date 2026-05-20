import Foundation
import Observation

enum CuttingMode {
    case basic
    case custom
}

enum OrderingStage: Int, CaseIterable {
    case aiPrep = 1
    case thickness = 2
    case portion = 3
    case reference = 4
    
    var title: String {
        switch self {
        case .aiPrep:
            return "손질 방법 선택하기"
        case .thickness:
            return "손질 두께 조절하기"
        case .portion:
            return "용량 및 수량 조절하기"
        case .reference:
            return "실물 크기 비교하기"
        }
    }
}

@Observable
class OrderStore {
    // 基础商品信息
    var productId: String = "cabbage"
    var modelName: String = "Cabbage"
    
    // 用户操作状态
    var activeStage: OrderingStage = .aiPrep
    var selectedPrepStyle: String = "샐러드용 (채썰기)"
    var selectedRefObject: String = "종이컵 (100g)"
    
    var cuttingMode: CuttingMode = .custom // Default to custom cutting for our step-by-step flow
    var thicknessMm: Float = 1.5    // mm, 1–20. Default 1.5mm (salad shredding range min)
    var weightG: Float = 200.0      // grams (primary weight input, default 200g)
    
    // AR 参照物 (mapped to selectedRefObject in stage 4)
    var activeRef: String {
        activeStage == .reference ? selectedRefObject : "none"
    }
    
    // 衍生数据 (Computed Properties)
    var pieces: Int {
        PhysicsEngine.computeSlices(weightG: weightG, thicknessMm: thicknessMm, style: selectedPrepStyle)
    }
    
    var calories: Int {
        PhysicsEngine.computeCalories(weightG: weightG)
    }
    
    var headsFraction: Float {
        PhysicsEngine.computeHeads(weightG: weightG)
    }
    
    var servings: Int {
        PhysicsEngine.computeServings(weightG: weightG)
    }
}

