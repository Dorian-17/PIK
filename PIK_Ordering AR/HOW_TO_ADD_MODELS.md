# 如何添加 USDZ 模型文件

## 问题：为什么找不到 USDZ 文件？

可能的原因和解决方法：

### 1. ⚠️ 文件没有正确添加到 Xcode 项目

**解决方法：**

1. 在 Xcode 中，右键点击项目导航器中的文件夹
2. 选择 "Add Files to [项目名]..."
3. 选择你的 USDZ 文件
4. **重要**：确保勾选了以下选项：
   - ✅ "Copy items if needed"
   - ✅ "Add to targets" - 确保你的 app target 被选中
5. 点击 "Add"

### 2. ⚠️ 文件添加到了错误的位置

**正确的方式：**

有三种方法可以添加 3D 模型：

#### 方法 A：直接添加到项目根目录
```
AR_Text/
├── AR_TextApp.swift
├── ContentView.swift
├── my_model.usdz        ← 直接放在这里
└── ...
```

#### 方法 B：添加到 Assets.xcassets
1. 打开 `Assets.xcassets`
2. 右键点击空白区域
3. 选择 "New AR Resource Group" 或 "Import..."
4. 选择你的 USDZ 文件

#### 方法 C：使用 Reality Composer
1. 打开 Reality Composer (在 Mac 上)
2. 创建场景并导入模型
3. 保存为 `.rcproject` 文件
4. 将 `.rcproject` 文件添加到 Xcode 项目

### 3. ⚠️ 文件扩展名不正确

**支持的文件类型：**
- `.usdz` - USD 格式的 3D 模型
- `.reality` - RealityKit 编译的资源
- `.rcproject` - Reality Composer 项目

确保文件扩展名正确，且全部小写。

### 4. ⚠️ 需要清理和重新构建

有时 Xcode 的缓存会导致问题：

1. 在 Xcode 菜单中选择 `Product → Clean Build Folder` (⇧⌘K)
2. 删除派生数据：
   - Xcode → Settings → Locations
   - 点击 "Derived Data" 路径旁边的箭头
   - 删除你的项目文件夹
3. 重新构建项目 (⌘B)

### 5. ⚠️ 模拟器不支持 ARKit

**注意**：ARKit 只能在真实的 iOS 设备上运行！

确保你：
- 使用支持 ARKit 的 iPhone 或 iPad（iPhone 6s 及以后）
- 已连接真机设备
- 选择了真机作为运行目标（不是模拟器）

## 验证文件是否正确添加

### 检查 Build Phases：

1. 在 Xcode 中选择项目文件（最顶层的蓝色图标）
2. 选择你的 app target
3. 点击 "Build Phases" 标签
4. 展开 "Copy Bundle Resources"
5. 确保你的 USDZ 文件在列表中

如果不在列表中：
- 点击 "+" 按钮
- 找到并添加你的 USDZ 文件

### 运行应用查看调试输出

运行应用后，查看 Xcode 控制台输出：

```
🔍 开始扫描 Bundle 中的 3D 模型文件...
✅ 找到 4 个 .usdz 文件
  - 发现模型: toy_biplane_idle
  - 发现模型: toy_car
  - 发现模型: toy_drummer_idle
  - 发现模型: toy_robot_vintage
✨ 总共找到 4 个独立模型
```

如果看到 "⚠️ 未找到 .usdz 文件"，说明文件没有正确添加。

## 示例：从哪里获取 USDZ 文件

### Apple 官方示例模型

Apple 提供了一些示例 Reality 文件：
1. 打开 Reality Composer（随 Xcode 安装）
2. 创建新场景
3. 点击 "+" 添加对象
4. 选择内置的 3D 模型
5. 导出为 `.usdz`

### 在线资源

- **Apple AR Quick Look Gallery**: https://developer.apple.com/augmented-reality/quick-look/
- **Sketchfab**: https://sketchfab.com （支持导出 USDZ）
- **TurboSquid**: https://www.turbosquid.com （部分模型支持 USDZ）

### 转换其他 3D 格式

如果你有 `.obj`, `.fbx`, `.gltf` 等格式的模型：

1. 使用 Reality Converter (免费的 Mac 应用)
2. 下载地址: https://developer.apple.com/augmented-reality/tools/
3. 拖入你的 3D 模型文件
4. 导出为 `.usdz`

## 测试模型是否可加载

在代码中添加测试：

```swift
// 在 ContentView 的 onAppear 中
.onAppear {
    let scannedModels = ModelScanner.scanAvailableModels()
    
    // 测试特定模型是否存在
    let testModel = "toy_car"
    if ModelScanner.modelExists(testModel) {
        print("✅ 模型 '\(testModel)' 存在且可访问")
    } else {
        print("❌ 模型 '\(testModel)' 不存在")
    }
}
```

## 故障排查清单

- [ ] USDZ 文件已添加到 Xcode 项目
- [ ] "Copy items if needed" 已勾选
- [ ] App target 已勾选
- [ ] 文件出现在 "Copy Bundle Resources" 中
- [ ] 文件扩展名是 `.usdz`（小写）
- [ ] 已清理构建文件夹
- [ ] 正在真机上测试（不是模拟器）
- [ ] 已查看控制台输出的调试信息

---

如果按照以上步骤仍然无法找到文件，请检查：
1. Xcode 控制台的完整输出
2. 确认文件确实在 app bundle 中（查看 "📦 Bundle 资源路径" 输出）
