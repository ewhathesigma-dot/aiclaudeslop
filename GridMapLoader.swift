import Foundation
import SceneKit
import simd

struct PhysicalMapObject {
    let name: String
    let node: SCNNode
    let isDynamic: Bool
}

final class GridMapLoader {
    private(set) var objects: [PhysicalMapObject] = []
    
    /// Searches the app bundle or Documents directory for `levels/GridMap_legacy/art/shapes`
    func findShapesDirectory() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        
        if let bundleURL = Bundle.main.resourceURL {
            candidates.append(bundleURL.appendingPathComponent("GridMap/levels/GridMap_legacy/art/shapes"))
            candidates.append(bundleURL.appendingPathComponent("levels/GridMap_legacy/art/shapes"))
            candidates.append(bundleURL.appendingPathComponent("GridMap"))
        }
        
        if let docsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            candidates.append(docsURL.appendingPathComponent("gridmap_legacy/levels/GridMap_legacy/art/shapes"))
            candidates.append(docsURL.appendingPathComponent("levels/GridMap_legacy/art/shapes"))
            candidates.append(docsURL.appendingPathComponent("GridMap"))
        }
        
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }
    
    /// Recursively collects `.dae` files from the GridMap shapes folder
    func discoverDAEFfiles(in rootURL: URL, limit: Int = 40) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        
        var results: [URL] = []
        for case let fileURL as URL in enumerator {
            if fileURL.pathExtension.lowercased() == "dae" {
                // Skip tiny foliage/imposter clutter by default for fast mobile physics
                let lower = fileURL.lastPathComponent.lowercased()
                if lower.contains("grass") || lower.contains("bush") || lower.contains("vine") || lower.contains("imposter") {
                    continue
                }
                results.append(fileURL)
                if results.count >= limit { break }
            }
        }
        return results
    }
    
    /// Populates a SceneKit scene with physical GridMap objects (ramps, cubes, barriers, rocks, etc.)
    @discardableResult
    func loadPhysicalGridMap(into scene: SCNScene, maxObjects: Int = 24) -> Int {
        clear(from: scene)
        
        guard let shapesDir = findShapesDirectory() else {
            spawnFallbackGridMapProps(into: scene)
            return objects.count
        }
        
        let daeFiles = discoverDAEFfiles(in: shapesDir, limit: maxObjects)
        guard !daeFiles.isEmpty else {
            spawnFallbackGridMapProps(into: scene)
            return objects.count
        }
        
        var loadedCount = 0
        for (index, url) in daeFiles.enumerated() {
            guard let sourceScene = try? SCNScene(url: url, options: [.checkConsistency: false]) else {
                continue
            }
            
            let container = SCNNode()
            container.name = url.deletingPathExtension().lastPathComponent
            
            for child in sourceScene.rootNode.childNodes {
                let clone = child.clone()
                sanitizeMaterials(on: clone, index: index)
                container.addChildNode(clone)
            }
            
            // Lay out props in a clean test grid around the origin
            let col = Float(index % 6) - 2.5
            let row = Float(index / 6)
            container.position = SCNVector3(col * 7.5, 0.0, -row * 9.0 - 4.0)
            
            // BeamNG shapes are Z-up; convert to SceneKit Y-up if needed
            container.eulerAngles.x = -.pi / 2
            
            let isDynamicProp = shouldBeDynamicProp(name: container.name ?? "")
            attachPhysicsBody(to: container, dynamic: isDynamicProp)
            
            scene.rootNode.addChildNode(container)
            objects.append(PhysicalMapObject(name: container.name ?? "Prop", node: container, isDynamic: isDynamicProp))
            loadedCount += 1
        }
        
        if loadedCount == 0 {
            spawnFallbackGridMapProps(into: scene)
        }
        return objects.count
    }
    
    func clear(from scene: SCNScene) {
        for obj in objects {
            obj.node.removeFromParentNode()
        }
        objects.removeAll()
        scene.rootNode.childNodes
            .filter { $0.name?.hasPrefix("GridMapFallback_") == true }
            .forEach { $0.removeFromParentNode() }
    }
    
    private func shouldBeDynamicProp(name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("cube") || lower.contains("rock") || lower.contains("container") || lower.contains("barrel")
    }
    
    private func attachPhysicsBody(to node: SCNNode, dynamic: Bool) {
        let (minVec, maxVec) = node.boundingBox
        let size = SCNVector3(
            max(maxVec.x - minVec.x, 0.2),
            max(maxVec.y - minVec.y, 0.2),
            max(maxVec.z - minVec.z, 0.2)
        )
        let shape = SCNPhysicsShape(geometry: SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: 0.02), options: nil)
        
        if dynamic {
            let body = SCNPhysicsBody(type: .dynamic, shape: shape)
            body.mass = max(size.x * size.y * size.z * 25.0, 5.0)
            body.friction = 0.75
            body.restitution = 0.15
            node.physicsBody = body
        } else {
            let body = SCNPhysicsBody(type: .static, shape: shape)
            body.friction = 0.85
            body.restitution = 0.1
            node.physicsBody = body
        }
    }
    
    private func sanitizeMaterials(on node: SCNNode, index: Int) {
        node.enumerateChildNodes { child, _ in
            if let geo = child.geometry {
                for mat in geo.materials {
                    // Clear unresolved .dds paths so SceneKit doesn't fail texture binding
                    if let path = mat.diffuse.contents as? String, path.lowercased().hasSuffix(".dds") {
                        mat.diffuse.contents = nil
                    }
                    if mat.diffuse.contents == nil {
                        let palette: [UIColor] = [
                            UIColor(red: 0.24, green: 0.27, blue: 0.33, alpha: 1.0),
                            UIColor(red: 0.78, green: 0.42, blue: 0.14, alpha: 1.0),
                            UIColor(red: 0.35, green: 0.52, blue: 0.36, alpha: 1.0),
                            UIColor(red: 0.48, green: 0.48, blue: 0.52, alpha: 1.0)
                        ]
                        mat.diffuse.contents = palette[index % palette.count]
                    }
                }
            }
        }
    }
    
    /// Fallback GridMap-style test obstacles (ramps, blocks, cubes) if `.dae` files aren't placed yet
    private func spawnFallbackGridMapProps(into scene: SCNScene) {
        // 1. Static ramp
        let rampNode = SCNNode(geometry: SCNBox(width: 4.0, height: 0.4, length: 6.0, chamferRadius: 0.02))
        rampNode.name = "GridMapFallback_Ramp"
        rampNode.geometry?.firstMaterial?.diffuse.contents = UIColor(white: 0.28, alpha: 1.0)
        rampNode.position = SCNVector3(0, 0.8, -5.0)
        rampNode.eulerAngles = SCNVector3(0.26, 0, 0)
        rampNode.physicsBody = SCNPhysicsBody(type: .static, shape: nil)
        scene.rootNode.addChildNode(rampNode)
        objects.append(PhysicalMapObject(name: rampNode.name!, node: rampNode, isDynamic: false))
        
        // 2. Dynamic physical cubes that your softbody can smash into
        for i in 0..<4 {
            let box = SCNBox(width: 1.2, height: 1.2, length: 1.2, chamferRadius: 0.04)
            box.firstMaterial?.diffuse.contents = UIColor.systemOrange
            let cube = SCNNode(geometry: box)
            cube.name = "GridMapFallback_Cube_\(i)"
            cube.position = SCNVector3(Float(i - 1) * 1.6 - 0.8, 0.65, 2.2)
            let body = SCNPhysicsBody(type: .dynamic, shape: nil)
            body.mass = 30.0
            body.friction = 0.8
            cube.physicsBody = body
            scene.rootNode.addChildNode(cube)
            objects.append(PhysicalMapObject(name: cube.name!, node: cube, isDynamic: true))
        }
    }
}
