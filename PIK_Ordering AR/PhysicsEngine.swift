import Foundation

struct PhysicsEngine {
    static let weightPerHead: Float = 1000.0 // 1 whole cabbage = 1000g
    static let calPerGram: Float = 0.25      // 25 kcal per 100g
    
    /// 计算切片数量
    static func computeSlices(weightG: Float, thicknessMm: Float, style: String) -> Int {
        if style.contains("4등분") {
            return 4
        } else if style.contains("네모썰기") {
            return max(4, Int(weightG / 25.0))
        } else if style.contains("다지기") {
            return max(8, Int(weightG / 15.0))
        } else { // 샐러드용 (채썰기)
            // Shredded cabbage has a lot of slices
            return max(5, Int(weightG / max(1.0, thicknessMm) * 0.3))
        }
    }
    
    /// 计算卡路里
    static func computeCalories(weightG: Float) -> Int {
        return Int(round(weightG * calPerGram))
    }
    
    /// 计算卷心菜颗数 (통)
    static func computeHeads(weightG: Float) -> Float {
        return weightG / weightPerHead
    }
    
    /// 计算人份 (인분)
    static func computeServings(weightG: Float) -> Int {
        return max(1, Int(round(weightG / 80.0))) // 80g per serving
    }
    
    /// 根据切法生成 3D 偏移坐标数组 (X, Y, Z) - 米为单位
    static func compute3DOffsets(count: Int, thicknessMm: Float, style: String) -> [SIMD3<Float>] {
        let spacingM = thicknessMm / 1000.0
        
        if style.contains("4등분") {
            // Quartered: shift outwards along diagonal axes (X, Z) in the horizontal plane
            let offset: Float = 0.035 + (spacingM * 10.0) // explode outwards
            return [
                SIMD3<Float>(-offset, 0, -offset), // Quadrant 1
                SIMD3<Float>(offset, 0, -offset),  // Quadrant 2
                SIMD3<Float>(-offset, 0, offset),  // Quadrant 3
                SIMD3<Float>(offset, 0, offset)    // Quadrant 4
            ]
        } else if style.contains("네모썰기") {
            // Square cuts: arranged in a 3D grid layout exploding outwards
            return (0..<count).map { i in
                let angle = (Float(i) / Float(count)) * 2.0 * .pi
                let radius = 0.04 + Float(i % 3) * 0.015 + (spacingM * 5.0)
                let x = radius * cos(angle)
                let z = radius * sin(angle)
                let y = Float(i % 2) * 0.02 - 0.01
                return SIMD3<Float>(x, y, z)
            }
        } else if style.contains("다지기") {
            // Minced: a dense scattered cloud exploding outwards
            return (0..<count).map { i in
                let angle = (Float(i) / Float(count)) * 2.0 * .pi
                let radius = 0.05 + Float(i % 4) * 0.01 + (spacingM * 2.0)
                let x = radius * cos(angle)
                let z = radius * sin(angle)
                let y = Float(i % 3) * 0.01 - 0.015
                return SIMD3<Float>(x, y, z)
            }
        } else {
            // Shredded (샐러드용): stack of layers along Z-axis (with slight random scatter for realism)
            return (0..<count).map { i in
                let zOffset = Float(i) * spacingM - (Float(count - 1) * spacingM / 2.0)
                // Add tiny jitter in X and Y to look like natural salad layers
                let jitterX = sin(Float(i) * 2.0) * 0.003
                let jitterY = cos(Float(i) * 2.0) * 0.003
                return SIMD3<Float>(jitterX, jitterY, zOffset)
            }
        }
    }
}

