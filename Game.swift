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

// Node-and-beam aircraft, using the existing deformable structure and solver.
struct Plane {
    var tires: Set<Int> = []
    var noseTires: Set<Int> = []
    var pos: [V3] = [], vel: [V3] = [], force: [V3] = [], mass: [Float] = [], home: [V3] = []
    var beams: [Beam] = [], wings: [Wing] = [], f: [[Int]] = [], gear: [Int] = []
    var skin: [(tri: [Int], red: Bool)] = []
    var broken = 0
    // Permanent deformation and beam failure are disabled until a genuine
    // high-energy impact or extreme structural overload occurs.
    var crashed = false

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
    mutating func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ red: Bool = false) {
        skin.append((tri: [a,b,c], red: red)); skin.append((tri: [a,c,d], red: red))
    }
    mutating func panel(_ n: [Int], _ area: Float, _ inc: Float, _ ctl: V3, _ up: V3) {
        var w = Wing(n: n, area: area, inc: inc, ctl: ctl)
        let (_, normal) = axes(w); w.sign = simd_dot(normal, up) > 0 ? 1 : -1; wings.append(w)
    }
    func axes(_ w: Wing) -> (V3,V3) {
        let fi=pos[w.n[0]], fo=pos[w.n[1]], ro=pos[w.n[2]], ri=pos[w.n[3]]
        return ((fi+fo-ri-ro)*0.5, simd_cross((fo+ro-fi-ri)*0.5, (fi+fo-ri-ro)*0.5))
    }

    init(variant: AircraftVariant = .boeing737800) {
        // 1:4.5 scale of the 39.5 m x 35.8 m 737-800: nose/tail length 8.78,
        // wingtip-to-wingtip 7.96. x is forward; z is spanwise.
        let xs: [Float] = [4.39,4.05,3.35,2.25,0.9,-0.65,-2.05,-3.15,-3.85,-4.39]
        let widths: [Float] = [0.035,0.19,0.30,0.34,0.34,0.32,0.29,0.24,0.17,0.07]
        let bottoms: [Float] = [-0.01,-0.25,-0.42,-0.49,-0.49,-0.46,-0.39,-0.31,-0.22,-0.12]
        let tops: [Float] = [0.01,0.25,0.42,0.49,0.49,0.46,0.39,0.31,0.22,0.12]
        for i in xs.indices {
            let m: Float = i < 3 ? 5 : (i < 7 ? 8 : 4)
            let bl=node(xs[i],bottoms[i],-widths[i],m), br=node(xs[i],bottoms[i],widths[i],m)
            let tl=node(xs[i],tops[i],-widths[i],m), tr=node(xs[i],tops[i],widths[i],m)
            f.append([bl,br,tl,tr])
        }
        let fuselageNodeEnd = pos.count
        for i in f.indices {
            let p=f[i]
            for j in 0..<4 { beam(p[j],p[(j+1)%4]); if i+1 < f.count { beam(p[j],f[i+1][j]) } }
            if i+1 < f.count { for j in 0..<4 { beam(p[j],f[i+1][(j+1)%4]); beam(p[(j+1)%4],f[i+1][j]) } }
            if i+2 < f.count { for j in 0..<4 { beam(p[j],f[i+2][j]) } }
        }
        for i in 0..<(f.count-1) {
            let p=f[i], q=f[i+1]
            quad(p[0],q[0],q[2],p[2]); quad(p[1],q[1],q[3],p[3])
            quad(p[2],q[2],q[3],p[3]); quad(p[0],q[0],q[1],p[1])
        }
        // Close the rounded nose and tail with small end caps.
        quad(f[0][0],f[0][1],f[0][3],f[0][2]); quad(f[f.count-1][0],f[f.count-1][2],f[f.count-1][3],f[f.count-1][1])

        // Keep each wing's root nodes available for its engine pylon connections.
        var wingRootLE: [Int] = [], wingRootTE: [Int] = [], wingRootMid: [Int] = []
        var wingPylonLE: [Int] = [], wingPylonTE: [Int] = [], wingPylonMid: [Int] = []
        // Swept/tapered wings, with structural spars and skin on both sides.
        for side in [-1,1] {
            // Start the root inside the fuselage side so the wing skin overlaps
            // the body instead of ending at an exposed outboard seam.
            let stations: [Float] = [0.20,1.55,2.65,3.62,3.98]
            var le: [Int]=[], te: [Int]=[], mid: [Int]=[]
            for (i,z) in stations.enumerated() {
                let leading: Float = 0.70 - (z-0.20)*0.34
                let trailing: Float = -0.52 - (z-0.20)*0.12
                let zz=Float(side)*z
                le.append(node(leading,0.02,zz, i == 0 ? 8 : 4))
                te.append(node(trailing,0.02,zz, i == 0 ? 7 : 3))
                mid.append(node((leading+trailing)*0.5,-0.08,zz,i == 0 ? 5 : 2))
                beam(le[i],te[i],5e5,900,0.02); beam(le[i],mid[i]); beam(mid[i],te[i])
            }
            wingRootLE.append(le[0]); wingRootTE.append(te[0]); wingRootMid.append(mid[0])
            wingPylonLE.append(le[1]); wingPylonTE.append(te[1]); wingPylonMid.append(mid[1])
            for i in 0..<(stations.count-1) {
                for (a,b) in [(le[i],le[i+1]),(te[i],te[i+1]),(mid[i],mid[i+1]),(le[i],te[i+1]),(te[i],le[i+1])] { beam(a,b,5e5,900,0.02) }
                let n=[le[i],le[i+1],te[i+1],te[i]]
                let span=stations[i+1]-stations[i]
                let c0=simd_distance(pos[le[i]],pos[te[i]]), c1=simd_distance(pos[le[i+1]],pos[te[i+1]])
                panel(n,span*(c0+c1)*0.5,0.045,V3(0,-Float(side)*0.12,0),V3(0,1,0))
                quad(le[i],le[i+1],mid[i+1],mid[i]); quad(mid[i],mid[i+1],te[i+1],te[i])
                // Wing-root ribs tie both spars into the fuselage; outer ribs close the tip.
                if i == 0 {
                    let sideNodes = side < 0 ? [f[4][0],f[4][2],f[5][0],f[5][2],f[6][0],f[6][2]] : [f[4][1],f[4][3],f[5][1],f[5][3],f[6][1],f[6][3]]
                    for q in sideNodes { beam(le[i],q,3e5,700,0.02); beam(te[i],q,3e5,700,0.02) }
                }
            }
            // Brace every wing station to the top and bottom of the fuselage,
            // otherwise the thin spars droop until the tips touch the runway.
            let sf = side < 0 ? 0 : 1
            for i in 1..<stations.count {
                for a in [le[i],te[i],mid[i]] {
                    for q in [f[4][2+sf],f[5][2+sf],f[4][sf],f[5][sf]] { beam(a,q,6e4,350,0.02) }
                }
            }
        }

        // Two turbofan nacelles under the wings; ring nodes provide visible skin and
        // circumferential/longitudinal beams so each engine can deform and detach.
        for (engineIndex, side) in [-1,1].enumerated() {
            let z=Float(side)*1.48
            let stations: [(Float,Float)] = [(0.92,0.22),(0.67,0.34),(-0.02,0.34),(-0.39,0.25),(-0.53,0.19)]
            var rings: [[Int]]=[]
            for (x,r) in stations {
                var ring:[Int]=[]
                for j in 0..<8 {
                    let a=Float(j)*Float.pi/4
                    ring.append(node(x,-0.69+cos(a)*r,z+sin(a)*r,1.7))
                }
                rings.append(ring)
            }
            for i in rings.indices {
                for j in 0..<8 { beam(rings[i][j],rings[i][(j+1)%8],2.7e5,600,0.025) }
                if i+1<rings.count { for j in 0..<8 { beam(rings[i][j],rings[i+1][j],2.7e5,600,0.025); beam(rings[i][j],rings[i+1][(j+1)%8],2.7e5,600,0.025); beam(rings[i][(j+1)%8],rings[i+1][j],2.7e5,600,0.025); quad(rings[i][j],rings[i+1][j],rings[i+1][(j+1)%8],rings[i][(j+1)%8]) } }
            }
            // A visible, tapered pylon drops vertically from the wing underside
            // to the top of the nacelle. Its faces are part of the aircraft skin.
            let pylonUpperFront = node(0.48,-0.055,z,1.2)
            let pylonUpperRear = node(-0.43,-0.055,z,1.2)
            let pylonLowerFront = node(0.48,-0.405,z,1.0)
            let pylonLowerRear = node(-0.43,-0.405,z,1.0)
            beam(pylonUpperFront,pylonUpperRear,1.8e5,450,0.025)
            beam(pylonLowerFront,pylonLowerRear,1.8e5,450,0.025)
            beam(pylonUpperFront,pylonLowerFront,1.8e5,450,0.025)
            beam(pylonUpperRear,pylonLowerRear,1.8e5,450,0.025)
            beam(pylonUpperFront,wingPylonLE[engineIndex],2.0e5,500,0.025)
            beam(pylonUpperRear,wingPylonTE[engineIndex],2.0e5,500,0.025)
            beam(wingPylonMid[engineIndex],pylonUpperFront,2.0e5,500,0.025)
            beam(wingPylonMid[engineIndex],pylonUpperRear,2.0e5,500,0.025)
            beam(pylonLowerFront,rings[1][0],1.8e5,450,0.025)
            beam(pylonLowerRear,rings[2][0],1.8e5,450,0.025)
            // Triangulated mounts so the nacelles do not sag onto the ground.
            for r in 1...3 {
                for j in [0,2,6] {
                    for q in [wingPylonLE[engineIndex],wingPylonTE[engineIndex],wingPylonMid[engineIndex],wingRootLE[engineIndex],wingRootTE[engineIndex]] {
                        beam(rings[r][j],q,5e4,250,0.025)
                    }
                }
            }
            quad(wingPylonLE[engineIndex],pylonUpperFront,pylonLowerFront,rings[1][0])
            quad(wingPylonTE[engineIndex],pylonUpperRear,pylonLowerRear,rings[2][0])
            quad(pylonUpperFront,pylonUpperRear,pylonLowerRear,pylonLowerFront)
        }

        // Horizontal stabilizer, with a tapered planform on each side.
        let tailNodeStart = pos.count
        for side in [-1,1] {
            let s=Float(side), rootZ=s*0.18, tipZ=s*1.52
            let rl=node(-3.05,0.08,rootZ,4), rt=node(-4.15,0.08,rootZ,3)
            let tl=node(-3.72,0.08,tipZ,2), tt=node(-4.48,0.08,tipZ,2)
            for (a,b) in [(rl,rt),(tl,tt),(rl,tl),(rt,tt),(rl,tt),(rt,tl)] { beam(a,b,2e5,350,0.02) }
            beam(rl,f[7][2+((side+1)/2)],2e5,350,0.02); beam(rt,f[8][2+((side+1)/2)],2e5,350,0.02)
            let sf = side < 0 ? 0 : 1
            for a in [rl,rt,tl,tt] {
                for q in [f[7][2+sf],f[8][2+sf],f[7][sf],f[8][sf],f[7][3-sf],f[9][2+sf]] { beam(a,q,5e4,250,0.02) }
            }
            panel([rl,tl,tt,rt],1.3,-0.082,V3(-0.28,0,0),V3(0,1,0)); quad(rl,tl,tt,rt)
        }
        // Vertical fin and rudder, attached along the aft fuselage spine.
        let v0=node(-3.15,0.24,0,4), v1=node(-4.15,0.24,0,3)
        let v2=node(-3.70,1.02,0,2), v3=node(-4.28,0.92,0,2)
        for (a,b) in [(v0,v1),(v0,v2),(v2,v3),(v3,v1),(v0,v3),(v1,v2)] { beam(a,b,2e5,350,0.02) }
        for i in 6...9 { beam(v0,f[i][3],2e5,350,0.02); beam(v1,f[i][3],2e5,350,0.02) }
        quad(v0,v2,v3,v1,true)
        for a in [v2,v3] { for q in [f[6][2],f[8][2]] { beam(a,q,6e4,300,0.02) } }
        panel([v0,v2,v3,v1],0.95,0,V3(0,0,0.25),V3(0,0,1))   // fin and rudder

        let tailNodeEnd = pos.count
        // Nose gear and two main gear attachment assemblies beneath the belly/wing roots.
        let gearNodeStart = pos.count
        let gearSpecs: [(Float,Float,[Int])] = [
            (3.35,0,[f[2][0],f[2][1],f[3][0],f[3][1]]),
            (-0.62,-0.88,[f[4][0],f[5][0],f[4][2],wingRootLE[0]]),
            (-0.62,0.88,[f[4][1],f[5][1],f[4][3],wingRootLE[1]])
        ]
        for (x,z,anchors) in gearSpecs {
            let g=node(x,-1.22,z,6); gear.append(g)   // hub at the wheel centre
            for a in anchors { beam(g,a,2.6e5,900,0.07,0.35) }
            if z != 0 {
                let sf = z < 0 ? 0 : 1
                for a in [wingRootTE[sf],wingPylonMid[sf]] { beam(g,a,2.6e5,900,0.07,0.35) }
            }
            for a in anchors.prefix(2) { beam(a,anchors[anchors.count-1],8e4,500,0.05,0.30) }

            // Eight-point deformable tire ring. These are real solver nodes, not
            // decorative geometry, so runway contact is carried by the wheels.
            let wheelCenterY:Float = -1.22
            let radius:Float = 0.22
            var tire:[Int] = []
            for j in 0..<8 {
                let angle=Float(j)*Float.pi/4
                let n=node(x+cos(angle)*radius,wheelCenterY+sin(angle)*radius,z,0.65)
                tire.append(n)
                beam(g,n,1.1e5,700,0.04,0.42)
            }
            tires.formUnion(tire)
            if z == 0 { noseTires.formUnion(tire) }
            // Axle nodes either side stop the flat wheel folding sideways.
            let axle = [node(x,wheelCenterY,z-0.2,2), node(x,wheelCenterY,z+0.2,2)]
            beam(axle[0],axle[1],1.5e5,500,0.04,0.35)
            for h in axle {
                beam(h,g,1.5e5,500,0.04,0.35)
                for n in tire { beam(h,n,6e4,300,0.05,0.42) }
                for q in anchors { beam(h,q,9e4,500,0.07,0.35) }
            }
            for j in 0..<8 {
                beam(tire[j],tire[(j+1)%8],1.5e5,500,0.035,0.38)
                beam(tire[j],tire[(j+2)%8],9e4,350,0.05,0.42)
            }
            for j in 0..<8 {
                let a=tire[j], b=tire[(j+1)%8]
                skin.append((tri:[g,a,b],red:false))
            }
        }
        let gearNodeEnd = pos.count

        // A321 proportions: lengthen the fuselage, tail and gear stations only.
        // Keep wing planform and engine span/chord unchanged. All points remain
        // in the existing node-and-beam solver.
        if variant == .airbusA321 {
            for i in 0..<fuselageNodeEnd {
                pos[i].x *= variant.fuselageLengthScale
                pos[i].z *= variant.fuselageWidthScale
                pos[i].y *= variant.fuselageHeightScale
            }
            for i in tailNodeStart..<tailNodeEnd { pos[i].x *= variant.fuselageLengthScale }
            for i in gearNodeStart..<gearNodeEnd { pos[i].x *= variant.fuselageLengthScale }
        }
        // The A321 stretch moved nodes after the beams were measured. Re-measure
        // every beam so the aircraft starts relaxed: bent 0 cm, broken 0.
        beams = beams.map { Beam(a: $0.a, b: $0.b, k: $0.k, c: $0.c, give: $0.give, snap: $0.snap,
                                 orig: simd_distance(pos[$0.a], pos[$0.b]), rest: simd_distance(pos[$0.a], pos[$0.b])) }
        home = pos
    }

    var center: V3 { var c=V3.zero,m:Float=0; for i in pos.indices { c += pos[i]*mass[i]; m += mass[i] }; return c/m }
    var velocity: V3 { var v=V3.zero,m:Float=0; for i in vel.indices { v += vel[i]*mass[i]; m += mass[i] }; return v/m }
    var forward: V3 { var d=V3.zero; for j in 0..<4 { d += pos[f[0][j]]-pos[f[3][j]] }; return simd_normalize(d) }
    var bend: Float { beams.reduce(0) { $0 + abs($1.rest-$1.orig) } }

    mutating func step(stick: V3, throttle: Float, brake: Bool, world: World, near: [Box]) {
        for i in pos.indices { force[i]=V3(0,-9.81*mass[i],0) }
        for k in beams.indices where beams[k].ok {
            var b=beams[k]; let d=pos[b.b]-pos[b.a], len=max(simd_length(d),0.001), u=d/len
            let pull=u*(b.k*(len-b.rest)+b.c*simd_dot(vel[b.b]-vel[b.a],u)); force[b.a] += pull; force[b.b] -= pull
            let strain=(len-b.rest)/max(b.rest, 0.001)
            // Extreme overload can itself initiate a crash state. Normal
            // aerodynamic loading and gentle manoeuvres never alter rest lengths.
            if abs(strain) > 0.38 || abs(len-b.orig)/max(b.orig, 0.001) > 0.42 {
                crashed = true
            }
            if crashed {
                if abs(strain)>b.give {
                    let limit=b.rest*(1+(strain>0 ? b.give : -b.give))
                    b.rest += (len-limit)*0.3
                }
                if abs(len-b.orig)/max(b.orig, 0.001)>b.snap || abs(strain)>0.2 {
                    b.ok=false
                    broken += 1
                }
            }
            beams[k]=b
        }
        for w in wings {
            var (fwd,n)=axes(w); var v=V3.zero; for i in w.n { v += vel[i]*0.25 }
            let speed=simd_length(v); if speed<1 || simd_length(fwd)<0.01 || simd_length(n)<0.01 { continue }
            fwd=simd_normalize(fwd); n=simd_normalize(n)*w.sign
            let a=atan2(-simd_dot(v,n),simd_dot(v,fwd))+w.inc+simd_dot(w.ctl,stick)
            var cl:Float
            if abs(a)<0.3 { cl=4.5*a } else if abs(a)<1.2 { cl=(a>0 ? 1.35 : -1.35)*max(0.25,1-(abs(a)-0.3)*2.5) } else { cl=sin(2*a)*0.8 }
            var cd:Float=0.015+0.06*cl*cl; if abs(a)>0.3 { cd += 1.2*sin(a)*sin(a) }
            let vu=v/speed; var lift=n-vu*simd_dot(n,vu); if simd_length(lift)>0.001 { lift=simd_normalize(lift) }
            let total=(lift*cl-vu*cd)*(0.6*w.area*speed*speed)
            for j in 0..<4 { force[w.n[j]] += total*[0.375,0.375,0.125,0.125][j] }
        }
        let fw=forward, thrust=broken<12 ? throttle*4500 : 0
        for i in f[0] { force[i] += fw*(thrust/4) }
        let drag:Float=0.36/Float(pos.count)
        for i in pos.indices { force[i] -= vel[i]*(simd_length(vel[i])*drag); vel[i] += force[i]*(dt/mass[i]); let s=simd_length(vel[i]); if s>150 { vel[i] *= 150/s }; pos[i] += vel[i]*dt }
        var heading=V3(fw.x,0,fw.z); heading = simd_length(heading)>0.01 ? simd_normalize(heading) : V3(1,0,0)
        for i in pos.indices { let ground=world.ground(pos[i].x,pos[i].z); if pos[i].y<ground.h { pos[i].y=ground.h; contact(i,ground.n,heading,stick.z,brake) } }
    }
    mutating func contact(_ i:Int,_ n:V3,_ heading:V3,_ rudder:Float,_ brake:Bool) {
        let vn=simd_dot(vel[i],n); if vn>=0 { return }
        let hit = -vn
        // A firm landing is not a crash. Only a high-energy contact enables
        // permanent deformation and structural breakage.
        if hit > 7.5 { crashed = true }
        vel[i] -= n*vn
        if tires.contains(i) {
            // Tires roll along their heading and grip sideways; the nose wheel steers.
            var h=heading
            if noseTires.contains(i) { let right=V3(-heading.z,0,heading.x); h=heading*cos(rudder*0.18)-right*sin(rudder*0.18) }
            var along=simd_dot(vel[i],h); var side=vel[i]-h*along
            let s=simd_length(side); if s>0 { side *= max(0,1-hit/s) }
            let roll=min(abs(along),(brake ? 0.5 : 0.02)*hit); along -= along>0 ? roll : -roll
            vel[i]=h*along+side
        } else {
            let speed=simd_length(vel[i]); if speed>0 { vel[i] *= max(0,1-0.7*hit/speed) }
        }
    }
}

final class World {
    let boxes:[Box]=[]
    func ground(_ x:Float,_ z:Float)->(h:Float,n:V3) {
        let t = PDXAirportScenery.terrainHeight, e: Float = 2
        return (t(x,z), simd_normalize(V3(t(x-e,z)-t(x+e,z), 2*e, t(x,z-e)-t(x,z+e))))
    }
}

final class Game: NSObject, ObservableObject {
    @Published var hud=""
    @Published var throttle:Float=0
    var stickX:Float=0,stickY:Float=0,rudder:Float=0,brake=false,debug=false,cameraMode=0,slow=false
    let scene=SCNScene(); let camera=SCNNode(); let world=World()
    @Published var aircraft: AircraftVariant = .boeing737800
    @Published var highGraphics = true { didSet { applyGraphicsQuality() } }
    private var plane=Plane(); private let planeNode=SCNNode(); private var dots:[SCNNode]=[]; private var link:CADisplayLink?
    private var last:CFTimeInterval=0,bank:Float=0
    private var frames=0
    private var look=V3(1,0,0)
    override init() {
        super.init()
        setvbuf(stdout, nil, _IONBF, 0)
        PDXAirportScenery.install(in: scene, quality: .high)
        scene.rootNode.addChildNode(planeNode)
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 62
        camera.camera?.zNear = 0.5
        camera.camera?.zFar = 9000
        scene.rootNode.addChildNode(camera)
        let dot=SCNSphere(radius:0.07); dot.firstMaterial?.diffuse.contents=UIColor.yellow
        for _ in plane.pos { let n=SCNNode(geometry:dot); scene.rootNode.addChildNode(n); dots.append(n) }
        link=CADisplayLink(target:self,selector:#selector(frame(_:)))
        link?.add(to:.main,forMode:.common)
        spawn(air:false)
    }
    private func applyGraphicsQuality() {
        scene.rootNode.childNode(withName: "PDX Airport scenery", recursively: false)?.removeFromParentNode()
        PDXAirportScenery.install(in: scene, quality: highGraphics ? .high : .low)
    }
    func spawn(air:Bool) {
        plane=Plane(variant: aircraft)
        // Derive ground clearance from the complete structural envelope instead
        // of a fixed offset that can sink or suspend different aircraft variants.
        let x:Float = air ? -420 : -350
        let z:Float = 0
        let surface = world.ground(x,z).h
        let lowest = plane.pos.map(\.y).min() ?? 0
        let clearance:Float = 0.08
        let y:Float = air ? 45 : (surface + clearance - lowest)
        let offset=V3(x,y,z)
        for i in plane.pos.indices {
            plane.pos[i] += offset
            plane.home[i] += offset
            if air { plane.vel[i]=V3(45,0,0) }
        }
        throttle=air ? 0.7:0
        stickX=0; stickY=0; rudder=0; brake=false
        bank=0; last=0
        look=V3(1,0,0)
        planeNode.geometry=nil
        while dots.count > plane.pos.count { dots.removeLast().removeFromParentNode() }
        while dots.count < plane.pos.count {
            let dot=SCNSphere(radius:0.07); dot.firstMaterial?.diffuse.contents=UIColor.yellow
            let n=SCNNode(geometry:dot); scene.rootNode.addChildNode(n); dots.append(n)
        }
    }
    @objc private func frame(_ l:CADisplayLink) {
        if last==0 { last=l.timestamp }; bank += Float(min(l.timestamp-last,0.034))*(slow ? 0.15:1); last=l.timestamp
        while bank>=dt {
            var roll=stickX
            if abs(roll)<0.05 {
                let p=plane.f[4]
                let across=(plane.pos[p[1]]+plane.pos[p[3]]-plane.pos[p[0]]-plane.pos[p[2]])*0.5
                let width=max(simd_length(across),0.1)
                let rate=(plane.vel[p[1]].y+plane.vel[p[3]].y-plane.vel[p[0]].y-plane.vel[p[2]].y)*0.5/width
                roll=max(-1,min(1,1.5*asin(max(-1,min(1,across.y/width)))+0.5*rate))
            }
            plane.step(stick:V3(stickY,roll,rudder),throttle:throttle,brake:brake,world:world,near:[]); bank -= dt
        }
        draw()
        frames += 1
        if frames==1 || frames==120 { print("FRAMES \(frames) broken=\(plane.broken) bent=\(Int(plane.bend*100))") }
    }
    private func draw() {
        for (i,n) in dots.enumerated() { n.simdPosition=plane.pos[i]; n.isHidden = !debug }
        planeNode.geometry=debug ? beamGeometry() : skinGeometry()
        let c=plane.center
        var dir=plane.forward; dir.y *= 0.3
        if !plane.crashed && simd_length(dir)>0.1 { look=simd_normalize(simd_mix(look,simd_normalize(dir),V3(repeating:0.08))) }
        var eye=c-look*16+V3(0,5,0); eye.y=max(eye.y,world.ground(eye.x,eye.z).h+1.5)
        camera.simdPosition=eye; camera.simdLook(at:c)
        hud="\(Int(simd_length(plane.velocity)*3.6)) km/h   throttle \(Int(throttle*100))%   broken \(plane.broken)   bent \(Int(plane.bend*100)) cm"
    }
    private func material(_ color:UIColor)->SCNMaterial { let m=SCNMaterial(); m.diffuse.contents=color; m.isDoubleSided=true; return m }
    private func skinGeometry()->SCNGeometry {
        var v:[SCNVector3]=[], ix:[Int32]=[]
        for s in plane.skin { let p=s.tri.map{plane.pos[$0]}; let cross=simd_cross(p[1]-p[0],p[2]-p[0]); if simd_length(cross)<0.0001 { continue }; for q in p { v.append(SCNVector3(q)); ix.append(Int32(v.count-1)) } }
        let g=SCNGeometry(sources:[SCNGeometrySource(vertices:v)],elements:[SCNGeometryElement(indices:ix,primitiveType:.triangles)]); let surface = SCNMaterial()
        surface.lightingModel = .physicallyBased
        surface.diffuse.contents = UIColor(red: 0.78, green: 0.80, blue: 0.82, alpha: 1)
        surface.roughness.contents = 0.48
        surface.metalness.contents = 0.12
        surface.isDoubleSided = true
        g.firstMaterial = surface
        return g
    }
    private func beamGeometry()->SCNGeometry {
        let v=plane.pos.map{SCNVector3($0)}; var ix:[Int32]=[]
        for b in plane.beams where b.ok { ix.append(Int32(b.a)); ix.append(Int32(b.b)) }
        let g=SCNGeometry(sources:[SCNGeometrySource(vertices:v)],elements:[SCNGeometryElement(indices:ix,primitiveType:.line)]); g.firstMaterial=material(.green); return g
    }
}

struct SceneContainer:UIViewRepresentable {
    let game:Game
    func makeUIView(context:Context)->SCNView { let v=SCNView(); v.scene=game.scene; v.pointOfView=game.camera; v.rendersContinuously=true; v.antialiasingMode = .multisampling2X; return v }
    func updateUIView(_ uiView:SCNView,context:Context){ uiView.antialiasingMode = game.highGraphics ? .multisampling4X : .none; uiView.preferredFramesPerSecond = game.highGraphics ? 60 : 30; uiView.showsStatistics = false }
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
            .background(Color.black.opacity(0.4)).foregroundColor(.white).clipShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in change(true) }
                .onEnded { _ in change(false) })
    }
}

struct GameView:View {
    @StateObject var game=Game()
    var body:some View {
        ZStack { SceneContainer(game:game).ignoresSafeArea(); VStack { HStack { Button("737"){game.aircraft = .boeing737800; game.spawn(air:false)}; Button("A321"){game.aircraft = .airbusA321; game.spawn(air:false)}; Button("Air"){game.spawn(air:true)}; Button("Graphics: \(game.highGraphics ? "High" : "Low")"){game.highGraphics.toggle()}; Button("Nodes"){game.debug.toggle()}; Button("Slow-mo"){game.slow.toggle()} }.buttonStyle(.borderedProminent); Text(game.hud).font(.footnote.monospacedDigit().bold()); Text("Imagery and elevation: USDA, USGS The National Map").font(.caption2).foregroundColor(.white).shadow(radius:2); Spacer(); HStack(alignment:.bottom) { Hold(label:"◀"){game.rudder = $0 ? 1 : 0}; Hold(label:"▶"){game.rudder = $0 ? -1 : 0}; Hold(label:"BRK"){game.brake = $0}; Button("Throttle +"){game.throttle=min(1,game.throttle+0.1)}.buttonStyle(.borderedProminent); Button("Throttle -"){game.throttle=max(0,game.throttle-0.1)}.buttonStyle(.borderedProminent); Spacer(); Stick{ x,y in game.stickX=x; game.stickY=y } } }.padding() }
    }
}
@main struct CrashApp:App { var body:some Scene { WindowGroup { GameView().statusBar(hidden:true) } } }
