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
    var fogEnd: CGFloat { self == .high ? 620 : 430 }
}

enum PDXAirportScenery {
    static func install(in scene: SCNScene, quality: PDXGraphicsQuality = .high) {
        let root = SCNNode()
        root.name = "PDX Airport scenery"
        scene.rootNode.addChildNode(root)

        let horizon = UIColor(red: 0.66, green: 0.79, blue: 0.88, alpha: 1)
        scene.background.contents = makeSky()
        scene.fogColor = horizon
        scene.fogStartDistance = quality == .high ? 190 : 135
        scene.fogEndDistance = quality.fogEnd
        scene.lightingEnvironment.contents = makeSky()
        scene.lightingEnvironment.intensity = quality == .high ? 0.55 : 0.25

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = UIColor(red: 0.72, green: 0.82, blue: 1, alpha: 1)
        ambient.intensity = quality.ambientIntensity
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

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
        sunNode(sun, in: scene)
        addSunDisc(root)
        addTerrain(root, quality: quality)

        let grass = pbr(UIColor(red: 0.16, green: 0.27, blue: 0.17, alpha: 1), roughness: 0.96)
        let asphalt = pbr(UIColor(white: 0.105, alpha: 1), roughness: 0.92)
        let concrete = pbr(UIColor(white: 0.43, alpha: 1), roughness: 0.84)
        let white = pbr(UIColor(white: 0.88, alpha: 1), roughness: 0.72)
        let yellow = pbr(UIColor(red: 0.95, green: 0.68, blue: 0.08, alpha: 1), roughness: 0.7)
        let glass = pbr(UIColor(red: 0.12, green: 0.30, blue: 0.39, alpha: 1), roughness: 0.18, metalness: 0.38)
        let darkGlass = pbr(UIColor(red: 0.018, green: 0.045, blue: 0.065, alpha: 1), roughness: 0.12, metalness: 0.2)

        // Paved surfaces share the collision height used by terrainHeight().
        addBox(root, "Runway shoulder", V3(0, -0.035, 0), V3(270, 0.07, 29), concrete)
        addBox(root, "PDX runway", V3(0, 0.025, 0), V3(260, 0.16, 24), asphalt)
        addBox(root, "North taxiway", V3(4, 0.025, 22), V3(210, 0.12, 9), asphalt)
        addBox(root, "South taxiway", V3(-35, 0.025, -26), V3(145, 0.12, 8), asphalt)
        addBox(root, "Terminal apron", V3(18, 0.04, 37), V3(100, 0.10, 26), concrete)

        // Crisp markings sit just above the asphalt to prevent depth fighting.
        for side: Float in [-1, 1] {
            addBox(root, "Runway edge stripe", V3(0, 0.112, side * 11.25), V3(258, 0.025, 0.22), white)
            for i in 0..<8 {
                let x = -116 + Float(i) * 2.2
                addBox(root, "Threshold stripe", V3(x, 0.115, side * (3.2 + Float(i % 4) * 1.65)), V3(1.0, 0.025, 0.82), white)
            }
            for i in 0..<5 {
                for lane in 0..<3 {
                    addBox(root, "Touchdown zone marking", V3(-84 + Float(i) * 4.4, 0.116, side * (2.0 + Float(lane) * 1.55)), V3(2.6, 0.026, 0.43), white)
                }
            }
            for i in 0..<44 {
                let x = -126 + Float(i) * 5.85
                addLamp(root, name: "White runway edge light", position: V3(x, 0.14, side * 14.6), color: UIColor(white: 0.92, alpha: 1), radius: 0.095)
            }
        }
        for i in 0..<26 {
            addBox(root, "Runway centerline dash", V3(-94 + Float(i) * 7.4, 0.116, 0), V3(3.2, 0.025, 0.22), white)
        }
        for i in 0..<8 {
            addBox(root, "Taxiway centerline", V3(-78 + Float(i) * 22, 0.105, 22), V3(7, 0.025, 0.16), yellow)
        }
        for side: Float in [-1, 1] {
            for i in 0..<24 {
                addLamp(root, name: "Blue taxiway edge light", position: V3(-100 + Float(i) * 8.5, 0.13, 22 + side * 5.3), color: UIColor(red: 0.12, green: 0.32, blue: 1, alpha: 1), radius: 0.075)
            }
        }
        for i in 0..<8 {
            addLamp(root, name: "Green threshold light", position: V3(-126, 0.14, -7 + Float(i) * 2), color: .green, radius: 0.09)
            addLamp(root, name: "Red runway end light", position: V3(126, 0.14, -7 + Float(i) * 2), color: .red, radius: 0.09)
        }

        // Multi-part terminal massing with glass facade, piers, roof and jet bridges.
        addBox(root, "Terminal concourse glass", V3(42, 3.2, 55), V3(62, 6.4, 8), glass)
        addBox(root, "Terminal roof", V3(42, 6.55, 55), V3(65, 0.48, 9.5), concrete)
        addBox(root, "Terminal lower facade", V3(42, 0.85, 55), V3(63, 1.7, 8.5), darkGlass)
        for x in stride(from: 12.0 as Float, through: 72.0, by: 6.0) {
            addBox(root, "Terminal mullion", V3(x, 3.2, 50.88), V3(0.16, 6.1, 0.16), concrete)
        }
        for x in [12.0 as Float, 28, 48, 68] {
            addBox(root, "Concourse pier", V3(x, 2.5, 47), V3(2.0, 5.0, 18), concrete)
        }
        for x in [8.0 as Float, 27, 47, 67] {
            addBox(root, "Jet bridge", V3(x, 3.0, 43), V3(7, 1.8, 3.2), glass)
            addBox(root, "Jet bridge support", V3(x, 1.45, 43), V3(0.35, 2.9, 0.35), concrete)
        }

        addTrees(root, grass: grass, quality: quality)
    }

    private static func sunNode(_ light: SCNLight, in scene: SCNScene) {
        let node = SCNNode()
        node.light = light
        node.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 5, 0)
        scene.rootNode.addChildNode(node)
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

    private static func addSunDisc(_ root: SCNNode) {
        let material = SCNMaterial()
        material.diffuse.contents = UIColor.clear
        material.emission.contents = UIColor(red: 1, green: 0.78, blue: 0.43, alpha: 1)
        material.lightingModel = .constant
        let sphere = SCNSphere(radius: 8)
        sphere.firstMaterial = material
        let node = SCNNode(geometry: sphere)
        node.name = "Sun disc"
        node.simdPosition = V3(180, 125, -260)
        root.addChildNode(node)
    }

    static func terrainHeight(_ x: Float, _ z: Float) -> Float {
        let runway = abs(z) < 15.0 && abs(x) < 138.0
        let northTaxi = abs(z - 22.0) < 5.5 && abs(x) < 112.0
        let southTaxi = abs(z + 26.0) < 5.0 && x > -110.0 && x < 40.0
        let apron = x > -34.0 && x < 70.0 && z > 23.0 && z < 51.0
        if runway || northTaxi || southTaxi || apron { return 0.10 }
        return 0.65 * sin(x * 0.018) * cos(z * 0.026) + 0.28 * sin((x + z) * 0.043)
    }

    private static func addTerrain(_ root: SCNNode, quality: PDXGraphicsQuality) {
        let count = quality.terrainSegments
        let minX: Float = -250, maxX: Float = 250, minZ: Float = -125, maxZ: Float = 125
        var vertices: [SCNVector3] = []
        var indices: [Int32] = []
        vertices.reserveCapacity(count * count)
        indices.reserveCapacity((count - 1) * (count - 1) * 6)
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
        let mesh = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        mesh.firstMaterial = pbr(UIColor(red: 0.17, green: 0.27, blue: 0.16, alpha: 1), roughness: 0.98)
        mesh.firstMaterial?.isDoubleSided = true
        let terrain = SCNNode(geometry: mesh)
        terrain.name = "Rolling airport terrain"
        root.addChildNode(terrain)
    }

    private static func addTrees(_ root: SCNNode, grass: SCNMaterial, quality: PDXGraphicsQuality) {
        let bark = pbr(UIColor(red: 0.22, green: 0.13, blue: 0.075, alpha: 1), roughness: 0.95)
        let foliage = [
            grass,
            pbr(UIColor(red: 0.10, green: 0.23, blue: 0.15, alpha: 1), roughness: 0.96),
            pbr(UIColor(red: 0.20, green: 0.32, blue: 0.19, alpha: 1), roughness: 0.96)
        ]
        let trunkGeometry = SCNCylinder(radius: 0.22, height: 1)
        trunkGeometry.firstMaterial = bark
        let crownGeometry = SCNCone(topRadius: 0, bottomRadius: 1, height: 1)
        crownGeometry.firstMaterial = foliage[0]
        var index = 0
        for x in stride(from: -124.0 as Float, through: 124.0, by: quality.treeStride == 1 ? 8 : 16) {
            for z: Float in [-62, 76] {
                let height = 5.5 + Float((index * 7) % 6)
                let scale = 1.0 + Float((index * 3) % 4) * 0.12
                let tree = SCNNode()
                tree.name = "PNW conifer"
                let trunk = SCNNode(geometry: trunkGeometry)
                trunk.simdScale = V3(1, height * 0.42, 1)
                trunk.simdPosition = V3(0, height * 0.21, 0)
                tree.addChildNode(trunk)
                for tier in 0..<3 {
                    let cone = SCNNode(geometry: crownGeometry.copy() as? SCNGeometry)
                    cone.geometry?.firstMaterial = foliage[(index + tier) % foliage.count]
                    let tierHeight = height * (0.55 - Float(tier) * 0.12)
                    cone.simdScale = V3((1.45 - Float(tier) * 0.22) * scale, tierHeight, (1.45 - Float(tier) * 0.22) * scale)
                    cone.simdPosition = V3(0, height * (0.48 + Float(tier) * 0.16), 0)
                    tree.addChildNode(cone)
                }
                tree.simdPosition = V3(x, terrainHeight(x, z), z)
                tree.eulerAngles.y = Float(index % 9) * 0.13
                tree.eulerAngles.z = Float(index % 5 - 2) * 0.018
                root.addChildNode(tree)
                index += 1
            }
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
