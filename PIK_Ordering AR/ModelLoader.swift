import Foundation
import RealityKit
import Combine

@MainActor
class ModelLoader {
    static let shared = ModelLoader()
    
    private var cache: [String: ModelEntity] = [:]
    
    private init() {}
    
    /// 加载 3D 模型，附带内存缓存和扩展名自动回退
    func loadModel(named name: String) async throws -> ModelEntity {
        // 1. 如果缓存中存在，直接克隆并返回
        if let cached = cache[name] {
            return cached.clone(recursive: true)
        }
        
        do {
            let entity = try await loadAsyncChecked(named: name)
            cache[name] = entity
            return entity.clone(recursive: true)
        } catch {
            // 2. 如果加载失败，并且没有扩展名，尝试添加 .usdz
            if !name.lowercased().hasSuffix(".usdz") && !name.lowercased().hasSuffix(".reality") {
                let fallbackName = name + ".usdz"
                let fallbackEntity = try await loadAsyncChecked(named: fallbackName)
                // 以原始名称存入缓存，方便下次快速读取
                cache[name] = fallbackEntity
                return fallbackEntity.clone(recursive: true)
            }
            throw error
        }
    }
    
    /// 将 Combine Publisher 封装为 async/await
    private func loadAsyncChecked(named name: String) async throws -> ModelEntity {
        try await withCheckedThrowingContinuation { continuation in
            var cancellable: AnyCancellable?
            var didResume = false
            
            cancellable = ModelEntity.loadModelAsync(named: name)
                .sink(receiveCompletion: { completion in
                    if case .failure(let error) = completion {
                        if !didResume {
                            didResume = true
                            continuation.resume(throwing: error)
                        }
                    }
                    // 必须保留 cancellable 强引用，直到流程结束
                    _ = cancellable
                }, receiveValue: { entity in
                    if !didResume {
                        didResume = true
                        continuation.resume(returning: entity)
                    }
                })
        }
    }
}
