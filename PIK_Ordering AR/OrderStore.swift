import Foundation
import Observation

enum CuttingMode {
    case basic
    case custom
}

@Observable
class OrderStore {
    // 基础商品信息
    var productId: String = "cucumber"
    var modelName: String = "cucumber_model"
    
    // 用户操作状态
    var cuttingMode: CuttingMode = .basic
    var thicknessMm: Float = 5.0    // mm, 1–20
    var weightG: Float = 100.0      // 克（主输入）
    
    // AR 参照物
    var activeRef: String = "none"
    
    // 衍生数据 (Computed Properties)
    var pieces: Int {
        PhysicsEngine.computeSlices(weightG: weightG, thicknessMm: thicknessMm)
    }
    
    var calories: Int {
        PhysicsEngine.computeCalories(weightG: weightG)
    }
}
