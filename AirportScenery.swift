import SceneKit
import UIKit
import simd

/// Quality controls visual cost only; it never changes aircraft physics.
enum PDXGraphicsQuality {
    case high, low
    var terrainSegments: Int { self == .high ? 121 : 61 }
    var treeStride: Int { self == .high ? 1 : 2 }
    var shadowMapSize: Int { self == .high ? 2048 : 1024 }
    var shadowRadius: CGFloat { self == .high ? 5 : 2 }
    var ambientIntensity: CGFloat { self == .high ? 320 : 240 }
    var sunIntensity: CGFloat { self == .high ? 1050 : 800 }
    var fogEnd: CGFloat { self == .high ? 5200 : 3200 }
}

enum PDXAirportScenery {
    static func install(in scene: SCNScene, quality: PDXGraphicsQuality = .high) {
        let root = SCNNode()
        root.name = "PDX Airport scenery"
        scene.rootNode.addChildNode(root)

        let horizon = UIColor(red: 0.66, green: 0.79, blue: 0.88, alpha: 1)
        scene.background.contents = makeSky()
        scene.fogColor = horizon
        scene.fogStartDistance = quality == .high ? 900 : 600
        scene.fogEndDistance = quality.fogEnd
        scene.lightingEnvironment.contents = makeSky()
        scene.lightingEnvironment.intensity = quality == .high ? 0.55 : 0.25

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = UIColor(red: 0.72, green: 0.82, blue: 1, alpha: 1)
        ambient.intensity = quality.ambientIntensity
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        root.addChildNode(ambientNode)

        let sun = SCNLight()
        sun.type = .directional
        sun.color = UIColor(red: 1, green: 0.91, blue: 0.77, alpha: 1)
        sun.intensity = quality.sunIntensity
        sun.castsShadow = true
        sun.shadowMode = .deferred
        sun.shadowRadius = quality.shadowRadius
        sun.shadowMapSize = CGSize(width: quality.shadowMapSize, height: quality.shadowMapSize)
        sun.shadowColor = UIColor(white: 0.12, alpha: 0.32)
        sun.zNear = 1
        sun.zFar = 700
        sun.maximumShadowDistance = 250
        let sunHolder = SCNNode()
        sunHolder.light = sun
        sunHolder.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 5, 0)
        root.addChildNode(sunHolder)
        addTerrain(root)

        let asphalt = pbr(UIColor(white: 0.105, alpha: 1), roughness: 0.92)
        let concrete = pbr(UIColor(white: 0.43, alpha: 1), roughness: 0.84)
        let white = pbr(UIColor(white: 0.88, alpha: 1), roughness: 0.72)
        let glass = pbr(UIColor(red: 0.12, green: 0.30, blue: 0.39, alpha: 1), roughness: 0.18, metalness: 0.38)
        let darkGlass = pbr(UIColor(red: 0.018, green: 0.045, blue: 0.065, alpha: 1), roughness: 0.12, metalness: 0.2)

        // Runway 10R/28L: 11,000 ft x 150 ft at 4.5 m per unit. The other runways,
        // taxiways and aprons come from the aerial photo.
        addBox(root, "Runway shoulder", V3(0, -0.035, 0), V3(752, 0.07, 14), concrete)
        addBox(root, "PDX runway", V3(0, 0.025, 0), V3(745, 0.16, 10.2), asphalt)
        for side: Float in [-1, 1] {
            addBox(root, "Runway edge stripe", V3(0, 0.112, side * 4.7), V3(741, 0.025, 0.2), white)
            for end: Float in [-1, 1] {
                for lane in 0..<4 {
                    addBox(root, "Threshold stripe", V3(end * 364, 0.115, side * (0.8 + Float(lane) * 1.0)), V3(7, 0.025, 0.5), white)
                }
                addBox(root, "Aiming point", V3(end * 305, 0.116, side * 2.2), V3(10, 0.025, 1.3), white)
            }
            for i in 0...56 {
                addLamp(root, name: "White runway edge light", position: V3(-370 + Float(i) * 13.2, 0.14, side * 5.8), color: UIColor(white: 0.92, alpha: 1), radius: 0.12)
            }
        }
        for i in 0..<60 {
            addBox(root, "Runway centerline dash", V3(-348 + Float(i) * 11.8, 0.116, 0), V3(6.5, 0.025, 0.22), white)
        }
        for i in 0..<9 {
            addLamp(root, name: "Green threshold light", position: V3(-374, 0.14, -4.8 + Float(i) * 1.2), color: .green, radius: 0.14)
            addLamp(root, name: "Red runway end light", position: V3(374, 0.14, -4.8 + Float(i) * 1.2), color: .red, radius: 0.14)
        }

        // Terminal massing, placed approximately where the PDX terminal stands.
        let terminal = SCNNode()
        terminal.simdPosition = V3(94, 0, -155)
        root.addChildNode(terminal)
        // Multi-part terminal massing with glass facade, piers, roof and jet bridges.
        addBox(terminal, "Terminal concourse glass", V3(42, 3.2, 55), V3(62, 6.4, 8), glass)
        addBox(terminal, "Terminal roof", V3(42, 6.55, 55), V3(65, 0.48, 9.5), concrete)
        addBox(terminal, "Terminal lower facade", V3(42, 0.85, 55), V3(63, 1.7, 8.5), darkGlass)
        for x in stride(from: 12.0 as Float, through: 72.0, by: 6.0) {
            addBox(terminal, "Terminal mullion", V3(x, 3.2, 50.88), V3(0.16, 6.1, 0.16), concrete)
        }
        for x in [12.0 as Float, 28, 48, 68] {
            addBox(terminal, "Concourse pier", V3(x, 2.5, 47), V3(2.0, 5.0, 18), concrete)
        }
        for x in [8.0 as Float, 27, 47, 67] {
            addBox(terminal, "Jet bridge", V3(x, 3.0, 43), V3(7, 1.8, 3.2), glass)
            addBox(terminal, "Jet bridge support", V3(x, 1.45, 43), V3(0.35, 2.9, 0.35), concrete)
        }

    }

    private static func makeSky() -> UIImage {
        let size = CGSize(width: 8, height: 512)
        UIGraphicsBeginImageContextWithOptions(size, true, 1)
        defer { UIGraphicsEndImageContext() }
        let colors = [
            UIColor(red: 0.78, green: 0.86, blue: 0.91, alpha: 1).cgColor,
            UIColor(red: 0.43, green: 0.68, blue: 0.88, alpha: 1).cgColor,
            UIColor(red: 0.12, green: 0.36, blue: 0.68, alpha: 1).cgColor
        ] as CFArray
        let locations: [CGFloat] = [0, 0.38, 1]
        if let context = UIGraphicsGetCurrentContext(),
           let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 512), end: CGPoint(x: 0, y: 0), options: [])
        }
        return UIGraphicsGetImageFromCurrentImageContext() ?? UIImage()
    }

    /// Real elevation around PDX (USGS 3DEP), 321 x 321 samples over 24 km.
    private static let heights: [Float] = {
        guard let url = Bundle.main.url(forResource: "pdx_height", withExtension: "bin"),
              let data = try? Data(contentsOf: url), data.count == 4 + 321 * 321 * 4 else {
            print("TERRAIN missing")
            return [Float](repeating: 0.10, count: 321 * 321)
        }
        print("TERRAIN loaded")
        return data.withUnsafeBytes { raw in
            (0..<(321 * 321)).map { raw.loadUnaligned(fromByteOffset: 4 + $0 * 4, as: Float.self) }
        }
    }()
    private static let cells = 320
    private static let cellSize: Float = 24000.0 / 4.5 / 320.0

    private static func height(_ i: Int, _ j: Int) -> Float { heights[j * (cells + 1) + i] }

    static func terrainHeight(_ x: Float, _ z: Float) -> Float {
        let half = Float(cells) / 2
        let gx = min(max(x / cellSize + half, 0), Float(cells) - 0.001)
        let gz = min(max(z / cellSize + half, 0), Float(cells) - 0.001)
        let i = Int(gx), j = Int(gz)
        let u = gx - Float(i), v = gz - Float(j)
        let a = height(i, j), b = height(i + 1, j), c = height(i, j + 1), d = height(i + 1, j + 1)
        if u + v < 1 { return a + (b - a) * u + (c - a) * v }
        return d + (c - d) * (1 - u) + (b - d) * (1 - v)
    }

    /// The middle 80 x 80 cells carry the sharp photo; the rest carry the wide one.
    private static func addTerrain(_ root: SCNNode) {
        let inner = 120..<200
        for (name, sharp) in [("pdx_inner", true), ("pdx_outer", false)] {
            let first = sharp ? 120 : 0
            let span = sharp ? 80 : cells
            var vertices: [SCNVector3] = []
            var uvs: [CGPoint] = []
            var indices: [Int32] = []
            for row in 0...span {
                for col in 0...span {
                    let i = first + col, j = first + row
                    let x = (Float(i) - Float(cells) / 2) * cellSize
                    let z = (Float(j) - Float(cells) / 2) * cellSize
                    vertices.append(SCNVector3(x, height(i, j) - 0.12, z))
                    uvs.append(CGPoint(x: CGFloat(col) / CGFloat(span), y: CGFloat(row) / CGFloat(span)))
                }
            }
            for row in 0..<span {
                for col in 0..<span {
                    if !sharp && inner.contains(col) && inner.contains(row) { continue }
                    let a = Int32(row * (span + 1) + col), c = a + Int32(span + 1)
                    indices.append(contentsOf: [a, c, a + 1, a + 1, c, c + 1])
                }
            }
            let mesh = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
            let material = SCNMaterial()
            material.lightingModel = .constant
            if let path = Bundle.main.path(forResource: name, ofType: "jpg"), let image = UIImage(contentsOfFile: path) {
                material.diffuse.contents = image
                print("TERRAIN texture \(name) \(Int(image.size.width))px")
            } else {
                material.diffuse.contents = UIColor(red: 0.17, green: 0.27, blue: 0.16, alpha: 1)
            }
            material.diffuse.mipFilter = .linear
            material.diffuse.maxAnisotropy = 8
            material.isDoubleSided = true
            mesh.firstMaterial = material
            let node = SCNNode(geometry: mesh)
            node.name = name
            node.castsShadow = false
            root.addChildNode(node)
        }
    }

    private static func pbr(_ color: UIColor, roughness: CGFloat, metalness: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = roughness
        m.metalness.contents = metalness
        m.isDoubleSided = true
        return m
    }

    private static func addLamp(_ root: SCNNode, name: String, position: V3, color: UIColor, radius: CGFloat) {
        let base = SCNCylinder(radius: radius * 0.9, height: 0.09)
        base.firstMaterial = pbr(UIColor(white: 0.12, alpha: 1), roughness: 0.8, metalness: 0.55)
        let baseNode = SCNNode(geometry: base)
        baseNode.simdPosition = V3(position.x, 0.045, position.z)
        root.addChildNode(baseNode)
        let lensMaterial = SCNMaterial()
        lensMaterial.lightingModel = .constant
        lensMaterial.diffuse.contents = color
        lensMaterial.emission.contents = color
        let lens = SCNSphere(radius: radius)
        lens.firstMaterial = lensMaterial
        let lensNode = SCNNode(geometry: lens)
        lensNode.name = name
        lensNode.simdPosition = position
        root.addChildNode(lensNode)
    }

    private static func addBox(_ root: SCNNode, _ name: String, _ p: V3, _ size: V3, _ material: SCNMaterial) {
        let box = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: 0)
        box.firstMaterial = material
        let node = SCNNode(geometry: box)
        node.name = name
        node.simdPosition = p
        root.addChildNode(node)
    }
}

enum AircraftVariant: String, CaseIterable, Identifiable {
    case boeing737800 = "Boeing 737-800"
    case airbusA321 = "Airbus A321"
    var id: String { rawValue }
    var fuselageLengthScale: Float { self == .airbusA321 ? 44.51 / 39.50 : 1.0 }
    var fuselageWidthScale: Float { self == .airbusA321 ? 3.95 / 3.76 : 1.0 }
    var fuselageHeightScale: Float { self == .airbusA321 ? 4.14 / 4.01 : 1.0 }
}
