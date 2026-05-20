import Foundation

struct PhysicsEngine {
    // 标准黄瓜：100g ≈ 150mm 长度，直径约 35mm
    static let lengthPerGram: Float = 1.5
    static let calPerGram: Float = 0.15
    static let defaultDiameterMm: Float = 35.0
    
    /// 计算切片数量
    static func computeSlices(weightG: Float, thicknessMm: Float) -> Int {
        let totalLengthMm = weightG * lengthPerGram
        return max(1, Int(totalLengthMm / thicknessMm))
    }
    
    /// 计算卡路里
    static func computeCalories(weightG: Float) -> Int {
        return Int(round(weightG * calPerGram))
    }
    
    /// 在 RealityKit 中生成切片数组的相对坐标 (Z轴)
    /// - 返回单位为米的偏移量数组
    static func computeZOffsets(count: Int, thicknessMm: Float) -> [Float] {
        let spacingM = thicknessMm / 1000.0 // mm 转 meter
        return (0..<count).map { i in
            Float(i) * spacingM - (Float(count - 1) * spacingM / 2.0)
        }
    }
}
