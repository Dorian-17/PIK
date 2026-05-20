//
//  ModelScanner.swift
//  AR_Text
//
//  Created by QIUTIAN on 4/30/26.
//

import Foundation

/// 用于扫描和管理 Assets 中的 USDZ 模型文件
struct ModelScanner {
    
    /// 从 Bundle 中扫描所有可用的 USDZ 模型文件
    static func scanAvailableModels() -> [String] {
        var models: [String] = []
        
        print("🔍 开始扫描 Bundle 中的 3D 模型文件...")
        
        // 方法 1: 扫描主 Bundle 中的 .usdz 文件
        if let urls = Bundle.main.urls(forResourcesWithExtension: "usdz", subdirectory: nil) {
            print("✅ 找到 \(urls.count) 个 .usdz 文件")
            for url in urls {
                let modelName = url.deletingPathExtension().lastPathComponent
                print("  - 发现模型: \(modelName)")
                models.append(modelName)
            }
        } else {
            print("⚠️ 未找到 .usdz 文件")
        }
        
        // 方法 2: 扫描 .reality 文件（RealityKit 编译的资源）
        if let realityURLs = Bundle.main.urls(forResourcesWithExtension: "reality", subdirectory: nil) {
            print("✅ 找到 \(realityURLs.count) 个 .reality 文件")
            for url in realityURLs {
                let modelName = url.deletingPathExtension().lastPathComponent
                print("  - 发现模型: \(modelName)")
                models.append(modelName)
            }
        } else {
            print("⚠️ 未找到 .reality 文件")
        }
        
        // 方法 3: 扫描 .rcproject 资源（Reality Composer 项目）
        if let rcURLs = Bundle.main.urls(forResourcesWithExtension: "rcproject", subdirectory: nil) {
            print("✅ 找到 \(rcURLs.count) 个 .rcproject 文件")
            for url in rcURLs {
                let modelName = url.deletingPathExtension().lastPathComponent
                print("  - 发现项目: \(modelName)")
                models.append(modelName)
            }
        }
        
        // 方法 4: 尝试查找 Assets.car 中的资源
        if let bundlePath = Bundle.main.resourcePath {
            print("📦 Bundle 资源路径: \(bundlePath)")
            
            // 列出所有文件进行调试
            if let contents = try? FileManager.default.contentsOfDirectory(atPath: bundlePath) {
                let modelFiles = contents.filter { 
                    $0.hasSuffix(".usdz") || 
                    $0.hasSuffix(".reality") || 
                    $0.hasSuffix(".rcproject") 
                }
                print("📁 Bundle 中的模型相关文件: \(modelFiles)")
            }
        }
        
        // 去重并按字母顺序排序
        let uniqueModels = Array(Set(models)).sorted()
        print("✨ 总共找到 \(uniqueModels.count) 个独立模型")
        
        return uniqueModels
    }
    
    /// 格式化模型名称用于显示
    static func formatModelName(_ name: String) -> String {
        // 将下划线替换为空格，并首字母大写
        name.replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
    
    /// 检查指定模型是否存在
    static func modelExists(_ name: String) -> Bool {
        // 检查 .usdz 文件
        if Bundle.main.url(forResource: name, withExtension: "usdz") != nil {
            return true
        }
        
        // 检查 .reality 文件
        if Bundle.main.url(forResource: name, withExtension: "reality") != nil {
            return true
        }
        
        return false
    }
}
