import SceneKit
import UIKit
import simd

/// Procedural airport assets for the existing SceneKit world. These are authored
/// in Swift and do not replace or participate in the Plane node-and-beam solver.
enum PDXAirportScenery {
    static func install(in scene: SCNScene) {
        let root = SCNNode(); root.name = "PDX Airport scenery"
        scene.rootNode.addChildNode(root)
        // Procedural daytime atmosphere and lightweight airport lighting.
        scene.background.contents = UIColor(red: 0.34, green: 0.63, blue: 0.91, alpha: 1)
        scene.fogColor = UIColor(red: 0.62, green: 0.76, blue: 0.87, alpha: 1)
        scene.fogStartDistance = 150
        scene.fogEndDistance = 520
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 260
        let ambientNode = SCNNode(); ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)
        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 850
        sun.castsShadow = true
        sun.shadowMode = .deferred
        sun.shadowRadius = 8
        let sunNode = SCNNode(); sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 5, 0)
        scene.rootNode.addChildNode(sunNode)
        addTerrain(root)

        let grass = material(UIColor(red: 0.19, green: 0.30, blue: 0.18, alpha: 1))
        let asphalt = material(UIColor(white: 0.16, alpha: 1))
        let concrete = material(UIColor(white: 0.48, alpha: 1))
        let white = material(.white)
        let yellow = material(UIColor(red: 1, green: 0.77, blue: 0.12, alpha: 1))
        let glass = material(UIColor(red: 0.20, green: 0.42, blue: 0.52, alpha: 1))

        // The playable strip is centered on the current spawn point (world x axis).
        addBox(root, "PDX runway 10L-28R", V3(0, 0.02, 0), V3(260, 0.16, 24), asphalt)
        addBox(root, "Runway shoulder", V3(0, -0.07, 0), V3(270, 0.08, 29), concrete)
        addBox(root, "North taxiway", V3(4, 0.025, 22), V3(210, 0.12, 9), asphalt)
        addBox(root, "South taxiway", V3(-35, 0.025, -26), V3(145, 0.12, 8), asphalt)
        addBox(root, "Terminal apron", V3(18, 0.04, 37), V3(100, 0.10, 26), concrete)
        addBox(root, "Terminal concourse", V3(42, 3.2, 55), V3(62, 6.4, 8), glass)
        addBox(root, "Terminal roof", V3(42, 6.5, 55), V3(64, 0.5, 9), concrete)
        addBox(root, "Terminal pier", V3(5, 2.4, 47), V3(8, 4.8, 22), concrete)

        // Threshold bars, dashed centerline, touchdown-zone markings and edge lights.
        for zSide: Float in [-1, 1] {
            for i in 0..<8 {
                let x = -112 + Float(i) * 2.2
                addBox(root, "Threshold bar", V3(x, 0.0, zSide * (4 + Float(i % 4) * 1.35)), V3(1.0, 0.035, 0.72), white)
            }
            for i in 0..<26 {
                addBox(root, "Runway centerline", V3(-94 + Float(i) * 7.4, 0.005, 0), V3(3.2, 0.04, 0.22), white)
            }
            for i in 0..<5 {
                for lane in 0..<3 {
                    addBox(root, "Touchdown marking", V3(-84 + Float(i) * 4.0, 0.008, zSide * (2.1 + Float(lane) * 1.4)), V3(2.4, 0.035, 0.42), white)
                }
            }
            for i in 0..<44 {
                let x = -126 + Float(i) * 5.85
                let lamp = SCNSphere(radius: 0.13)
                lamp.firstMaterial = material(UIColor(red: 0.86, green: 0.93, blue: 1, alpha: 1))
                let node = SCNNode(geometry: lamp); node.name = "Runway edge light"
                node.simdPosition = V3(x, 0.10, zSide * 14.6); root.addChildNode(node)
            }
        }
        for i in 0..<8 {
            addBox(root, "Taxiway centerline", V3(-78 + Float(i) * 22, 0.01, 22), V3(7, 0.035, 0.16), yellow)
        }
        // Simplified evergreen windbreaks give the airport a Pacific Northwest feel.
        for i in 0..<17 {
            let x = -118 + Float(i) * 14.5
            for z: Float in [-55, 70] {
                let trunk = SCNCylinder(radius: 0.35, height: 3.0)
                trunk.firstMaterial = material(UIColor(red: 0.30, green: 0.20, blue: 0.12, alpha: 1))
                let t = SCNNode(geometry: trunk); t.simdPosition = V3(x, 1.5, z); root.addChildNode(t)
                let crown = SCNCone(topRadius: 0, bottomRadius: 2.0, height: 7.0)
                crown.firstMaterial = grass
                let c = SCNNode(geometry: crown); c.simdPosition = V3(x, 5.3, z); root.addChildNode(c)
            }
        }
    }


    /// Shared collision/render height: flat paved airport surfaces surrounded by gently rolling terrain.
    static func terrainHeight(_ x: Float, _ z: Float) -> Float {
        let runway = abs(z) < 15.0 && abs(x) < 138.0
        let northTaxi = abs(z - 22.0) < 5.5 && abs(x) < 112.0
        let southTaxi = abs(z + 26.0) < 5.0 && x > -110.0 && x < 40.0
        let apron = x > -34.0 && x < 70.0 && z > 23.0 && z < 51.0
        // Match collision height to the visible top face of paved surfaces.
        if runway || northTaxi || southTaxi || apron { return 0.10 }
        return 0.65 * sin(x * 0.018) * cos(z * 0.026) + 0.28 * sin((x + z) * 0.043)
    }

    private static func addTerrain(_ root: SCNNode) {
        let count = 81
        let minX: Float = -250, maxX: Float = 250
        let minZ: Float = -125, maxZ: Float = 125
        var vertices: [SCNVector3] = []
        var indices: [Int32] = []
        for row in 0..<count {
            let z = minZ + (maxZ - minZ) * Float(row) / Float(count - 1)
            for col in 0..<count {
                let x = minX + (maxX - minX) * Float(col) / Float(count - 1)
                vertices.append(SCNVector3(x, terrainHeight(x, z) - 0.10, z))
            }
        }
        for row in 0..<(count - 1) {
            for col in 0..<(count - 1) {
                let i = Int32(row * count + col), j = i + Int32(count)
                indices.append(contentsOf: [i, j, i + 1, i + 1, j, j + 1])
            }
        }
        let source = SCNGeometrySource(vertices: vertices)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let mesh = SCNGeometry(sources: [source], elements: [element])
        mesh.firstMaterial = material(UIColor(red: 0.19, green: 0.30, blue: 0.18, alpha: 1))
        mesh.firstMaterial?.isDoubleSided = true
        let terrain = SCNNode(geometry: mesh)
        terrain.name = "Rolling airport terrain"
        root.addChildNode(terrain)
    }

    private static func material(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial(); m.diffuse.contents = color; m.isDoubleSided = true; return m
    }
    private static func addBox(_ root: SCNNode, _ name: String, _ p: V3, _ size: V3, _ m: SCNMaterial) {
        let box = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: 0)
        box.firstMaterial = m
        let node = SCNNode(geometry: box); node.name = name; node.simdPosition = p; root.addChildNode(node)
    }
}

/// Type and scale metadata for the deformable aircraft builds. Boeing 737-800
/// remains the original Plane() default; the A321 uses a modestly longer fuselage.
enum AircraftVariant: String, CaseIterable, Identifiable {
    case boeing737800 = "Boeing 737-800"
    case airbusA321 = "Airbus A321"
    var id: String { rawValue }
    // Approximate dimensional ratios relative to the 737-800.
    var fuselageLengthScale: Float { self == .airbusA321 ? 44.51 / 39.50 : 1.0 }
    var fuselageWidthScale: Float { self == .airbusA321 ? 3.95 / 3.76 : 1.0 }
    var fuselageHeightScale: Float { self == .airbusA321 ? 4.14 / 4.01 : 1.0 }
}
