import SceneKit
import UIKit
import simd

/// Procedural airport assets for the existing SceneKit world. These are authored
/// in Swift and do not replace or participate in the Plane node-and-beam solver.
enum PDXAirportScenery {
    static func install(in scene: SCNScene) {
        let root = SCNNode(); root.name = "PDX Airport scenery"
        scene.rootNode.addChildNode(root)

        let grass = material(UIColor(red: 0.19, green: 0.30, blue: 0.18, alpha: 1))
        let asphalt = material(UIColor(white: 0.16, alpha: 1))
        let concrete = material(UIColor(white: 0.48, alpha: 1))
        let white = material(.white)
        let yellow = material(UIColor(red: 1, green: 0.77, blue: 0.12, alpha: 1))
        let glass = material(UIColor(red: 0.20, green: 0.42, blue: 0.52, alpha: 1))

        // The playable strip is centered on the current spawn point (world x axis).
        addBox(root, "PDX runway 10L-28R", V3(0, -0.10, 0), V3(260, 0.16, 24), asphalt)
        addBox(root, "Runway shoulder", V3(0, -0.19, 0), V3(270, 0.08, 29), concrete)
        addBox(root, "North taxiway", V3(4, -0.095, 22), V3(210, 0.12, 9), asphalt)
        addBox(root, "South taxiway", V3(-35, -0.095, -26), V3(145, 0.12, 8), asphalt)
        addBox(root, "Terminal apron", V3(18, -0.08, 37), V3(100, 0.10, 26), concrete)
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
    var fuselageScale: Float { self == .airbusA321 ? 1.12 : 1.0 }
}
