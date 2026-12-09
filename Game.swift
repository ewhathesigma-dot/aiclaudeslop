import SwiftUI
import SceneKit
import QuartzCore
import simd

typealias V3 = SIMD3<Float>

struct Beam {
    let a: Int, b: Int
    let k: Float, c: Float, give: Float, snap: Float, orig: Float
    var rest: Float
    var ok = true
}
struct Wing { let n: [Int]; let area: Float; let inc: Float; let ctl: V3; var sign: Float = 1 }
struct Box { let lo: V3; let hi: V3 }

let dt: Float = 1.0 / 2000.0

// MARK: - Node and beam aircraft

struct Plane {
    var pos: [V3] = [], vel: [V3] = [], force: [V3] = [], mass: [Float] = [], home: [V3] = []
    var beams: [Beam] = []
    var wings: [Wing] = []
    var f: [[Int]] = []          // fuselage rings: BL, BR, TL, TR
    var gear: [Int] = []
    var skin: [(tri: [Int], red: Bool)] = []
    var broken = 0

    mutating func node(_ x: Float, _ y: Float, _ z: Float, _ m: Float) -> Int {
        pos.append(V3(x, y, z)); vel.append(.zero); force.append(.zero); mass.append(m)
        return pos.count - 1
    }

    mutating func beam(_ a: Int, _ b: Int, _ k: Float = 4e5, _ c: Float = 900,
                       _ give: Float = 0.015, _ snap: Float = 0.15) {
        if a == b || beams.contains(where: { ($0.a == a && $0.b == b) || ($0.a == b && $0.b == a) }) { return }
        let d = simd_distance(pos[a], pos[b])
        beams.append(Beam(a: a, b: b, k: k, c: c, give: give, snap: snap, orig: d, rest: d))
    }

    mutating func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ red: Bool) {
        skin.append((tri: [a, b, c], red: red))
        skin.append((tri: [a, c, d], red: red))
    }

    mutating func panel(_ n: [Int], _ area: Float, _ inc: Float, _ ctl: V3, _ up: V3) {
        var w = Wing(n: n, area: area, inc: inc, ctl: ctl)
        let (_, normal) = axes(w)
        w.sign = simd_dot(normal, up) > 0 ? 1 : -1
        wings.append(w)
    }

    func axes(_ w: Wing) -> (V3, V3) {
        let fi = pos[w.n[0]], fo = pos[w.n[1]], ro = pos[w.n[2]], ri = pos[w.n[3]]
        let fwd = (fi + fo - ri - ro) * 0.5
        let span = (fo + ro - fi - ri) * 0.5
        return (fwd, simd_cross(span, fwd))
    }

    init() {
        let xs: [Float] = [2.8, 2.0, 1.0, 0.0, -1.0, -2.4, -3.8, -5.0]
        let hw: [Float] = [0.35, 0.5, 0.55, 0.55, 0.5, 0.38, 0.25, 0.12]
        let lo: [Float] = [-0.3, -0.45, -0.5, -0.5, -0.45, -0.25, -0.05, 0.15]
        let hi: [Float] = [0.3, 0.45, 0.7, 0.7, 0.6, 0.5, 0.45, 0.4]
        let ms: [Float] = [32, 38, 16, 12, 8, 5, 4, 3]
        for i in 0..<8 {
            let a = node(xs[i], lo[i], -hw[i], ms[i])
            let b = node(xs[i], lo[i], hw[i], ms[i])
            let c = node(xs[i], hi[i], -hw[i], ms[i])
            let d = node(xs[i], hi[i], hw[i], ms[i])
            f.append([a, b, c, d])
        }
        for i in 0..<8 {
            for a in f[i] {
                for b in f[i] { beam(a, b) }
                if i < 7 { for b in f[i + 1] { beam(a, b) } }
            }
            if i < 6 { for j in 0..<4 { beam(f[i][j], f[i + 2][j]) } }
        }
        for i in 0..<7 {
            let p = f[i], q = f[i + 1]
            quad(p[0], q[0], q[2], p[2], i == 0)
            quad(p[1], q[1], q[3], p[3], i == 0)
            quad(p[2], q[2], q[3], p[3], i == 0)
            quad(p[0], q[0], q[1], p[1], i == 0)
        }
        quad(f[0][0], f[0][1], f[0][3], f[0][2], true)

        for side in 0..<2 {
            let s: Float = side == 0 ? -1 : 1
            var prev = [f[2][2 + side], f[3][2 + side], f[2][side]]
            for (st, z) in [Float(1.9), 3.6, 5.3].enumerated() {
                let a = node(0.9, 0.8, s * z, 9)
                let b = node(-0.5, 0.75, s * z, 7)
                let c = node(0.3, 0.5, s * z, 6)
                let cur = [a, b, c]
                for p in prev + cur { for q in cur { beam(p, q, 5e5, 900, 0.02) } }
                let aileron: Float = st > 0 ? -s * 0.16 : 0
                panel([prev[0], a, b, prev[1]], 2.4, 0.045, V3(0, aileron, 0), V3(0, 1, 0))
                quad(prev[0], a, b, prev[1], st == 2)
                quad(prev[0], a, c, prev[2], st == 2)
                quad(prev[2], c, b, prev[1], st == 2)
                if st == 0 { for p in cur { for q in [f[2][side], f[3][side], f[1][side], f[4][side]] { beam(p, q, 3e5, 700, 0.02) } } }
                if st == 1 { for p in cur { beam(p, f[2][side], 2e5, 500, 0.02); beam(p, f[3][side], 2e5, 500, 0.02) } }
                prev = cur
            }
            let tf = node(-4.2, 0.45, s * 1.9, 4)
            let tr = node(-5.1, 0.45, s * 1.9, 3)
            for p in [tf, tr] {
                for q in [f[6][2 + side], f[7][2 + side], f[6][side], f[7][side], f[5][2 + side], f[6][3 - side]] {
                    beam(p, q, 2e5, 350, 0.02)
                }
            }
            beam(tf, tr, 2e5, 350, 0.02)
            panel([f[6][2 + side], tf, tr, f[7][2 + side]], 1.4, -0.02, V3(-0.14, 0, 0), V3(0, 1, 0))
            quad(f[6][2 + side], tf, tr, f[7][2 + side], true)
        }
        let f1 = node(-4.7, 1.9, 0, 4)
        let f2 = node(-5.3, 1.9, 0, 3)
        for p in [f1, f2] {
            for i in 5...7 { beam(p, f[i][2], 2e5, 350, 0.02); beam(p, f[i][3], 2e5, 350, 0.02) }
        }
        beam(f1, f2, 2e5, 350, 0.02)
        panel([f[6][2], f1, f2, f[7][2]], 1.6, 0, V3(0, 0, 0.25), V3(0, 0, 1))
        quad(f[6][2], f1, f2, f[7][2], true)

        let wheels: [(Float, Float, [Int])] = [
            (2.2, 0, [f[0][0], f[0][1], f[1][0], f[1][1], f[2][0], f[2][1], f[1][2], f[1][3]]),
            (-0.25, -1.35, [f[2][0], f[3][0], f[4][0], f[2][1], f[3][1], f[2][2], f[3][2], f[1][0]]),
            (-0.25, 1.35, [f[2][1], f[3][1], f[4][1], f[2][0], f[3][0], f[2][3], f[3][3], f[1][1]])
        ]
        for w in wheels {
            let g = node(w.0, -1.15, w.1, 14)
            gear.append(g)
            for q in w.2 { beam(g, q, 6e4, 900, 0.07, 0.35) }
        }
        home = pos
    }

    var center: V3 {
        var c = V3.zero, m: Float = 0
        for i in pos.indices { c += pos[i] * mass[i]; m += mass[i] }
        return c / m
    }
    var velocity: V3 {
        var v = V3.zero, m: Float = 0
        for i in vel.indices { v += vel[i] * mass[i]; m += mass[i] }
        return v / m
    }
    var forward: V3 {
        var d = V3.zero
        for j in 0..<4 { d += pos[f[0][j]] - pos[f[3][j]] }
        return simd_normalize(d)
    }
    var bend: Float {
        var t: Float = 0
        for b in beams { t += abs(b.rest - b.orig) }
        return t
    }

    mutating func step(stick: V3, throttle: Float, brake: Bool, world: World, near: [Box]) {
        for i in pos.indices { force[i] = V3(0, -9.81 * mass[i], 0) }

        for k in beams.indices where beams[k].ok {
            var b = beams[k]
            let d = pos[b.b] - pos[b.a]
            let len = max(simd_length(d), 0.001)
            let u = d / len
            let pull = u * (b.k * (len - b.rest) + b.c * simd_dot(vel[b.b] - vel[b.a], u))
            force[b.a] += pull
            force[b.b] -= pull
            let strain = (len - b.rest) / b.rest
            if abs(strain) > b.give {
                let limit = b.rest * (1 + (strain > 0 ? b.give : -b.give))
                b.rest += (len - limit) * 0.3
            }
            if abs(len - b.orig) / b.orig > b.snap || abs(strain) > 0.2 { b.ok = false; broken += 1 }
            beams[k] = b
        }

        for w in wings {
            var (fwd, n) = axes(w)
            var v = V3.zero
            for i in w.n { v += vel[i] * 0.25 }
            let speed = simd_length(v)
            if speed < 1 || simd_length(fwd) < 0.01 || simd_length(n) < 0.01 { continue }
            fwd = simd_normalize(fwd)
            n = simd_normalize(n) * w.sign
            let a = atan2(-simd_dot(v, n), simd_dot(v, fwd)) + w.inc + simd_dot(w.ctl, stick)
            var cl: Float
            if abs(a) < 0.3 { cl = 4.5 * a }
            else if abs(a) < 1.2 { cl = (a > 0 ? 1.35 : -1.35) * max(0.25, 1 - (abs(a) - 0.3) * 2.5) }
            else { cl = sin(2 * a) * 0.8 }
            var cd: Float = 0.015 + 0.06 * cl * cl
            if abs(a) > 0.3 { cd += 1.2 * sin(a) * sin(a) }
            let vu = v / speed
            var lift = n - vu * simd_dot(n, vu)
            if simd_length(lift) > 0.001 { lift = simd_normalize(lift) }
            let total = (lift * cl - vu * cd) * (0.6 * w.area * speed * speed)
            let share: [Float] = [0.375, 0.375, 0.125, 0.125]
            for j in 0..<4 { force[w.n[j]] += total * share[j] }
        }

        let fw = forward
        let thrust = broken < 12 ? throttle * 4500 : 0
        for i in f[0] { force[i] += fw * (thrust / 4) }

        let drag: Float = 0.36 / Float(pos.count)
        for i in pos.indices {
            force[i] -= vel[i] * (simd_length(vel[i]) * drag)
            vel[i] += force[i] * (dt / mass[i])
            let s = simd_length(vel[i])
            if s > 150 { vel[i] *= 150 / s }
            pos[i] += vel[i] * dt
        }

        // collisions
        var heading = V3(fw.x, 0, fw.z)
        heading = simd_length(heading) > 0.01 ? simd_normalize(heading) : V3(1, 0, 0)
        for i in pos.indices {
            let ground = world.ground(pos[i].x, pos[i].z)
            if pos[i].y < ground.h {
                pos[i].y = ground.h
                contact(i, ground.n, heading, stick.z, brake)
            }
            for box in near {
                let p = pos[i]
                if p.x <= box.lo.x || p.x >= box.hi.x || p.y <= box.lo.y || p.y >= box.hi.y || p.z <= box.lo.z || p.z >= box.hi.z { continue }
                var best: Float = .greatestFiniteMagnitude
                var axis = 0
                var target: Float = 0
                var sign: Float = 1
                for j in 0..<3 {
                    if p[j] - box.lo[j] < best { best = p[j] - box.lo[j]; axis = j; target = box.lo[j]; sign = -1 }
                    if box.hi[j] - p[j] < best { best = box.hi[j] - p[j]; axis = j; target = box.hi[j]; sign = 1 }
                }
                pos[i][axis] = target
                var n = V3.zero
                n[axis] = sign
                contact(i, n, heading, stick.z, brake)
            }
        }
    }

    mutating func contact(_ i: Int, _ n: V3, _ heading: V3, _ rudder: Float, _ brake: Bool) {
        let vn = simd_dot(vel[i], n)
        if vn >= 0 { return }
        vel[i] -= n * vn
        let hit = -vn
        if let g = gear.firstIndex(of: i), n.y > 0.8 {
            var h = heading
            if g == 0 {
                let right = V3(-heading.z, 0, heading.x)
                h = heading * cos(rudder * 0.4) - right * sin(rudder * 0.4)
            }
            var along = simd_dot(vel[i], h)
            var side = vel[i] - h * along
            let s = simd_length(side)
            if s > 0 { side *= max(0, 1 - hit / s) }
            let roll = min(abs(along), (brake ? 0.5 : 0.02) * hit)
            along -= along > 0 ? roll : -roll
            vel[i] = h * along + side
        } else {
            let s = simd_length(vel[i])
            if s > 0 { vel[i] *= max(0, 1 - 0.7 * hit / s) }
        }
    }
}

// MARK: - Open world

final class World {
    let size: Float = 8000
    let cells = 160
    var heights: [Float] = []
    var boxes: [Box] = []
    let node = SCNNode()

    var step: Float { size / Float(cells) }

    static func height(_ x: Float, _ z: Float) -> Float {
        func outside(_ cx: Float, _ cz: Float, _ hx: Float, _ hz: Float) -> Float {
            hypot(max(abs(x - cx) - hx, 0), max(abs(z - cz) - hz, 0))
        }
        let flat = min(outside(0, 0, 800, 200), outside(900, -900, 550, 450))
        let blend = min(flat / 700, 1)
        let rolling: Float = 45 * sin(x * 0.0031) * cos(z * 0.0027)
        let ripple: Float = 25 * sin((x + z) * 0.0063)
        let hills: Float = rolling + ripple + 40
        let far = max(hypot(x, z) - 2200, 0) / 1800
        let peaks = far * far * (180 + 140 * sin(x * 0.0045) * sin(z * 0.0051))
        return blend * blend * (hills + peaks)
    }

    func ground(_ x: Float, _ z: Float) -> (h: Float, n: V3) {
        let gx = min(max((x + size / 2) / step, 0), Float(cells) - 0.001)
        let gz = min(max((z + size / 2) / step, 0), Float(cells) - 0.001)
        let i = Int(gx), j = Int(gz)
        let u = gx - Float(i), v = gz - Float(j)
        let w = cells + 1
        let a = heights[j * w + i], b = heights[j * w + i + 1]
        let c = heights[(j + 1) * w + i], d = heights[(j + 1) * w + i + 1]
        if u + v < 1 {
            return (a + (b - a) * u + (c - a) * v, simd_normalize(V3(a - b, step, a - c)))
        }
        return (d + (c - d) * (1 - u) + (b - d) * (1 - v), simd_normalize(V3(c - d, step, b - d)))
    }

    init() {
        let w = cells + 1
        for j in 0..<w {
            for i in 0..<w {
                heights.append(World.height(Float(i) * step - size / 2, Float(j) * step - size / 2))
            }
        }
        buildTerrain()
        slab(0, 0.05, 0, 1100, 0.05, 40, .darkGray, solid: false)
        for k in -10...10 { slab(Float(k) * 50, 0.12, 0, 22, 0.02, 1.2, .white, solid: false) }
        for k in 0..<4 { slab(-300 + Float(k) * 60, 6, 90, 36, 12, 30, .systemOrange) }
        slab(350, 20, 100, 10, 40, 10, .systemRed)
        for i in 0..<9 {
            for j in 0..<8 {
                let h = Float.random(in: 15...90)
                let color = [UIColor.lightGray, .systemTeal, .systemBrown, .systemIndigo].randomElement()!
                slab(480 + Float(i) * 100, h / 2, -1280 + Float(j) * 100, .random(in: 30...55), h, .random(in: 30...55), color)
            }
        }
        trees()
    }

    func slab(_ x: Float, _ y: Float, _ z: Float, _ sx: Float, _ sy: Float, _ sz: Float, _ color: UIColor, solid: Bool = true) {
        let g = SCNBox(width: CGFloat(sx), height: CGFloat(sy), length: CGFloat(sz), chamferRadius: 0)
        g.firstMaterial?.diffuse.contents = color
        let n = SCNNode(geometry: g)
        n.simdPosition = V3(x, y, z)
        node.addChildNode(n)
        if solid {
            let half = V3(sx, sy, sz) / 2
            boxes.append(Box(lo: V3(x, y, z) - half, hi: V3(x, y, z) + half))
        }
    }

    func trees() {
        let trunk = SCNCylinder(radius: 0.7, height: 5)
        trunk.firstMaterial?.diffuse.contents = UIColor.brown
        let crown = SCNCone(topRadius: 0, bottomRadius: 4, height: 10)
        crown.firstMaterial?.diffuse.contents = UIColor(red: 0.1, green: 0.4, blue: 0.15, alpha: 1)
        var planted = 0
        while planted < 700 {
            let x = Float.random(in: -2800...2800), z = Float.random(in: -2800...2800)
            if abs(x) < 900 && abs(z) < 160 { continue }
            if x > 400 && x < 1350 && z > -1350 && z < -500 { continue }
            let y = ground(x, z).h
            let a = SCNNode(geometry: trunk), b = SCNNode(geometry: crown)
            a.simdPosition = V3(x, y + 2.5, z)
            b.simdPosition = V3(x, y + 10, z)
            node.addChildNode(a)
            node.addChildNode(b)
            boxes.append(Box(lo: V3(x - 1.5, y, z - 1.5), hi: V3(x + 1.5, y + 13, z + 1.5)))
            planted += 1
        }
    }

    func buildTerrain() {
        var verts: [SCNVector3] = [], normals: [SCNVector3] = []
        var colors: [Float] = []
        let w = cells + 1
        func point(_ i: Int, _ j: Int) -> V3 {
            V3(Float(i) * step - size / 2, heights[j * w + i], Float(j) * step - size / 2)
        }
        for j in 0..<cells {
            for i in 0..<cells {
                let tris = [[point(i, j), point(i, j + 1), point(i + 1, j)],
                            [point(i + 1, j), point(i, j + 1), point(i + 1, j + 1)]]
                for t in tris {
                    let n = simd_normalize(simd_cross(t[1] - t[0], t[2] - t[0]))
                    let h = (t[0].y + t[1].y + t[2].y) / 3
                    var c = V3(0.32, 0.58, 0.22)
                    if h > 70 { c = V3(0.45, 0.38, 0.28) }
                    if h > 200 { c = V3(0.92, 0.93, 0.95) }
                    if (i + j) % 2 == 0 { c *= 0.93 }
                    for p in t {
                        verts.append(SCNVector3(p))
                        normals.append(SCNVector3(n))
                        colors.append(c.x); colors.append(c.y); colors.append(c.z)
                    }
                }
            }
        }
        let data = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let color = SCNGeometrySource(data: data, semantic: .color, vectorCount: verts.count,
                                      usesFloatComponents: true, componentsPerVector: 3,
                                      bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let index = (0..<Int32(verts.count)).map { $0 }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: normals), color],
                            elements: [SCNGeometryElement(indices: index, primitiveType: .triangles)])
        node.addChildNode(SCNNode(geometry: g))
    }
}

// MARK: - Game loop

final class Game: NSObject, ObservableObject {
    @Published var hud = ""
    @Published var throttle: Float = 0
    var stickX: Float = 0, stickY: Float = 0, rudder: Float = 0
    var brake = false
    var debug = false
    var cameraMode = 0
    var slow = false

    let scene = SCNScene()
    let camera = SCNNode()
    let world = World()
    private var plane = Plane()
    private let planeNode = SCNNode()
    private var dots: [SCNNode] = []
    private var wheels: [SCNNode] = []
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var bank: Float = 0
    private var frames = 0
    private var look = V3(1, 0, 0)

    override init() {
        super.init()
        scene.background.contents = UIColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1)
        scene.fogColor = UIColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1)
        scene.fogStartDistance = 1500
        scene.fogEndDistance = 5000
        scene.rootNode.addChildNode(world.node)
        scene.rootNode.addChildNode(planeNode)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 800
        sun.eulerAngles = SCNVector3(-1.0, 0.5, 0)
        scene.rootNode.addChildNode(sun)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 450
        scene.rootNode.addChildNode(fill)

        camera.camera = SCNCamera()
        camera.camera?.zFar = 8000
        camera.camera?.fieldOfView = 65
        scene.rootNode.addChildNode(camera)

        let dot = SCNSphere(radius: 0.07)
        dot.segmentCount = 6
        dot.firstMaterial?.diffuse.contents = UIColor.yellow
        for _ in plane.pos {
            let n = SCNNode(geometry: dot)
            scene.rootNode.addChildNode(n)
            dots.append(n)
        }
        let tire = SCNSphere(radius: 0.25)
        tire.firstMaterial?.diffuse.contents = UIColor.black
        for _ in plane.gear {
            let n = SCNNode(geometry: tire)
            scene.rootNode.addChildNode(n)
            wheels.append(n)
        }
        spawn(air: false)
        link = CADisplayLink(target: self, selector: #selector(frame))
        link?.add(to: .main, forMode: .common)
    }

    func spawn(air: Bool) {
        plane = Plane()
        let offset = air ? V3(-700, 220, 0) : V3(-480, 1.3, 0)
        for i in plane.pos.indices {
            plane.pos[i] += offset
            if air { plane.vel[i] = V3(45, 0, 0) }
        }
        throttle = air ? 0.7 : 0
        look = V3(1, 0, 0)
        camera.simdPosition = plane.center + V3(-16, 5, 0)
    }

    @objc private func frame(_ l: CADisplayLink) {
        if last == 0 { last = l.timestamp }
        bank += Float(min(l.timestamp - last, 0.034)) * (slow ? 0.15 : 1)
        last = l.timestamp

        var lo = plane.pos[0], hi = plane.pos[0]
        for p in plane.pos { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        lo -= V3(repeating: 6); hi += V3(repeating: 6)
        let near = world.boxes.filter {
            $0.lo.x < hi.x && $0.hi.x > lo.x && $0.lo.y < hi.y && $0.hi.y > lo.y && $0.lo.z < hi.z && $0.hi.z > lo.z
        }

        while bank >= dt {
            var roll = stickX
            if abs(roll) < 0.05 {
                let r = plane.f[3][1], q = plane.f[3][0]
                let across = plane.pos[r] - plane.pos[q]
                let width = max(simd_length(across), 0.1)
                let rate = (plane.vel[r].y - plane.vel[q].y) / width
                roll = max(-1, min(1, 1.5 * asin(max(-1, min(1, across.y / width))) + 0.5 * rate))
            }
            plane.step(stick: V3(stickY, roll, rudder), throttle: throttle, brake: brake, world: world, near: near)
            bank -= dt
        }
        if !plane.center.x.isFinite { spawn(air: false) }
        draw()
    }

    private func draw() {
        for (i, n) in dots.enumerated() { n.simdPosition = plane.pos[i]; n.isHidden = !debug }
        for (i, n) in wheels.enumerated() { n.simdPosition = plane.pos[plane.gear[i]] }
        planeNode.geometry = debug ? beamGeometry() : skinGeometry()

        let c = plane.center
        let v = plane.velocity
        var dir = plane.forward
        dir.y *= 0.3
        if simd_length(v) < 8 && plane.broken > 0 { dir = look }
        if simd_length(dir) > 0.1 { look = simd_normalize(simd_mix(look, simd_normalize(dir), V3(repeating: 0.08))) }
        var want: V3
        if cameraMode == 0 { want = c - look * 16 + V3(0, 4.5, 0) }
        else if cameraMode == 1 { want = c + V3(3, 3, 15) }
        else { want = c - look * 45 + V3(0, 18, 0) }
        want.y = max(want.y, world.ground(want.x, want.z).h + 1.5)
        camera.simdPosition = want
        camera.simdLook(at: c)

        frames += 1
        if frames % 6 == 0 {
            let alt = Int(c.y - world.ground(c.x, c.z).h)
            hud = "\(Int(simd_length(v) * 3.6)) km/h   alt \(max(alt, 0)) m   broken \(plane.broken)   bent \(Int(plane.bend * 100)) cm"
        }
    }

    private func material(_ color: UIColor, lit: Bool = true) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = color
        m.isDoubleSided = true
        if !lit { m.lightingModel = .constant }
        return m
    }

    private func skinGeometry() -> SCNGeometry {
        var verts: [SCNVector3] = [], normals: [SCNVector3] = []
        var white: [Int32] = [], red: [Int32] = []
        for s in plane.skin {
            let t = s.tri
            var torn = false
            for (a, b) in [(t[0], t[1]), (t[1], t[2]), (t[2], t[0])] {
                if simd_distance(plane.pos[a], plane.pos[b]) > simd_distance(plane.home[a], plane.home[b]) * 1.35 + 0.1 { torn = true }
            }
            if torn { continue }
            let p = t.map { plane.pos[$0] }
            let cross = simd_cross(p[1] - p[0], p[2] - p[0])
            let n = simd_length(cross) > 0.0001 ? simd_normalize(cross) : V3(0, 1, 0)
            for q in p {
                if s.red { red.append(Int32(verts.count)) } else { white.append(Int32(verts.count)) }
                verts.append(SCNVector3(q))
                normals.append(SCNVector3(n))
            }
        }
        return mesh([SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: normals)],
                    .triangles, [(white, material(.white)), (red, material(.systemRed))])
    }

    private func mesh(_ sources: [SCNGeometrySource], _ type: SCNGeometryPrimitiveType,
                      _ parts: [([Int32], SCNMaterial)]) -> SCNGeometry {
        let used = parts.filter { !$0.0.isEmpty }
        let elements = used.map { SCNGeometryElement(indices: $0.0, primitiveType: type) }
        let g = SCNGeometry(sources: sources, elements: elements)
        g.materials = used.map { $0.1 }
        return g
    }

    private func beamGeometry() -> SCNGeometry {
        let verts = plane.pos.map { SCNVector3($0) }
        var fine: [Int32] = [], bent: [Int32] = []
        for b in plane.beams where b.ok {
            if abs(b.rest - b.orig) / b.orig > 0.02 {
                bent.append(Int32(b.a)); bent.append(Int32(b.b))
            } else {
                fine.append(Int32(b.a)); fine.append(Int32(b.b))
            }
        }
        return mesh([SCNGeometrySource(vertices: verts)], .line,
                    [(fine, material(.green, lit: false)), (bent, material(.red, lit: false))])
    }
}

// MARK: - Controls

struct SceneContainer: UIViewRepresentable {
    let game: Game
    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = game.scene
        v.pointOfView = game.camera
        v.rendersContinuously = true
        v.antialiasingMode = .multisampling2X
        return v
    }
    func updateUIView(_ uiView: SCNView, context: Context) {}
}

struct Stick: View {
    let move: (Float, Float) -> Void
    @State private var knob = CGSize.zero
    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.3)).frame(width: 130, height: 130)
            Circle().fill(Color.white.opacity(0.8)).frame(width: 50, height: 50).offset(knob)
        }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { g in
                let x = max(-50, min(50, g.translation.width))
                let y = max(-50, min(50, g.translation.height))
                knob = CGSize(width: x, height: y)
                move(Float(x / 50), Float(y / 50))
            }
            .onEnded { _ in knob = .zero; move(0, 0) })
    }
}

struct Hold: View {
    let label: String
    let change: (Bool) -> Void
    var body: some View {
        Text(label).font(.headline).frame(width: 60, height: 60)
            .background(Color.black.opacity(0.35)).foregroundColor(.white).clipShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in change(true) }
                .onEnded { _ in change(false) })
    }
}

struct GameView: View {
    @StateObject var game = Game()

    var body: some View {
        ZStack {
            SceneContainer(game: game).ignoresSafeArea()
            VStack {
                HStack {
                    Button("Runway") { game.spawn(air: false) }
                    Button("Air") { game.spawn(air: true) }
                    Button("Camera") { game.cameraMode = (game.cameraMode + 1) % 3 }
                    Button("Nodes") { game.debug.toggle() }
                    Button("Slow-mo") { game.slow.toggle() }
                }
                .buttonStyle(.borderedProminent)
                Text(game.hud).font(.footnote.monospacedDigit().bold()).foregroundColor(.black)
                Spacer()
                HStack(alignment: .bottom, spacing: 14) {
                    VStack {
                        Text("THR \(Int(game.throttle * 100))").font(.caption.bold()).foregroundColor(.black)
                        GeometryReader { geo in
                            ZStack(alignment: .bottom) {
                                Color.black.opacity(0.3)
                                Color.orange.frame(height: geo.size.height * CGFloat(game.throttle))
                            }
                            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                                game.throttle = Float(max(0, min(1, 1 - g.location.y / geo.size.height)))
                            })
                        }
                        .frame(width: 44, height: 150)
                    }
                    Hold(label: "◀") { game.rudder = $0 ? 1 : 0 }
                    Hold(label: "▶") { game.rudder = $0 ? -1 : 0 }
                    Hold(label: "BRK") { game.brake = $0 }
                    Spacer()
                    Stick { x, y in game.stickX = x; game.stickY = y }
                }
            }
            .padding()
        }
    }
}

@main
struct CrashApp: App {
    var body: some Scene {
        WindowGroup { GameView().statusBar(hidden: true) }
    }
}
