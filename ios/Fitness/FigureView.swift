import SceneKit
import SwiftUI

/// The exercise's figure in 3-D, looping: limbs as capsules (right side dark, left side grey), props in green.
/// It opens on the animation's camera (or a three-quarter view); drag to orbit, pinch to zoom.
struct FigureView: View {
    let animation: Animation
    @State private var figure = FigureScene()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var paused = false

    var body: some View {
        SceneView(scene: figure.scene, pointOfView: figure.camera,
                  options: paused ? [.allowsCameraControl, .autoenablesDefaultLighting] :
                    [.allowsCameraControl, .autoenablesDefaultLighting, .rendersContinuously],
                  preferredFramesPerSecond: 30, delegate: figure)
            .onAppear {
                paused = reduceMotion
                figure.setPaused(paused)
                figure.load(animation, dark: scheme == .dark)
            }
            .onChange(of: reduceMotion) { _, value in paused = value }
            .onChange(of: paused) { _, value in figure.setPaused(value) }
            .accessibilityHidden(true)
            .overlay(alignment: .bottomTrailing) {
                Button {
                    paused.toggle()
                } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill")
                        .frame(width: 44, height: 44).background(.regularMaterial, in: Circle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(paused ? "Play movement" : "Pause movement")
                    .padding(8)
            }
    }
}

/// Builds the nodes once, then moves them every frame from Figure.points (see backend/fitness/content.py).
final class FigureScene: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()
    let camera = SCNNode()
    private var animation: Animation?
    private let lock = NSLock()
    private var paused = false
    private var elapsed = 0.0
    private var lastTime: Double?

    func setPaused(_ value: Bool) {
        lock.withLock {
            paused = value
            lastTime = nil
        }
    }
    private var limbs: [(node: SCNNode, a: String, b: String)] = []
    private let head = SCNNode()
    private let props = SCNNode()
    private var propsKey = ""
    private var band: (node: SCNNode, from: V3)?
    private var carried: [(node: SCNNode, prop: Prop)] = []

    // Name, from, to, radius in body heights: the clash check's capsules (content.CAPSULES).
    private static let capsules: [(String, String, Double)] = [("hip", "shoulder", 0.06), ("hip_l", "hip_r", 0.03),
        ("shoulder_l", "shoulder_r", 0.025)] + ["l", "r"].flatMap { s in
        [("hip_\(s)", "knee_\(s)", 0.035), ("knee_\(s)", "ankle_\(s)", 0.028), ("heel_\(s)", "toe_\(s)", 0.02),
         ("shoulder_\(s)", "elbow_\(s)", 0.025), ("elbow_\(s)", "hand_\(s)", 0.022)]
    }
    private var ink = UIColor(red: 0.08, green: 0.13, blue: 0.11, alpha: 1)
    private var far = UIColor(red: 0.55, green: 0.58, blue: 0.56, alpha: 1)
    private var accent = UIColor(red: 0, green: 0.39, blue: 0.24, alpha: 1)

    private static func material(_ c: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = c
        m.lightingModel = .physicallyBased
        m.roughness.contents = 0.8
        return m
    }

    func load(_ anim: Animation, dark: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard animation == nil, camera.camera == nil else { return }
        if dark {
            ink = UIColor(red: 0.89, green: 0.99, blue: 0.90, alpha: 1)
            far = UIColor(red: 0.51, green: 0.67, blue: 0.62, alpha: 1)
            accent = UIColor(red: 0.14, green: 0.75, blue: 0.58, alpha: 1)
        }
        scene.background.contents = dark ? UIColor(red: 0.07, green: 0.13, blue: 0.12, alpha: 1) :
            UIColor(red: 0.93, green: 0.95, blue: 0.93, alpha: 1)
        let floor = SCNNode(geometry: SCNPlane(width: 2.4, height: 2.4))
        floor.geometry?.firstMaterial = Self.material(dark ? UIColor(white: 0.23, alpha: 1) : UIColor(white: 0.90, alpha: 1))
        floor.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(floor)
        let p = Figure.points(Figure.pose(anim, at: 0).0)
        for (a, b, r) in Self.capsules {
            let length = simd_distance(p[a]!, p[b]!)  // bones keep their length, so the capsule is built once
            let node = SCNNode(geometry: SCNCapsule(capRadius: CGFloat(r), height: CGFloat(length + 2 * r)))
            node.geometry?.firstMaterial = Self.material(a.hasSuffix("_l") && b.hasSuffix("_l") ? far : ink)
            scene.rootNode.addChildNode(node)
            limbs.append((node, a, b))
        }
        head.geometry = SCNSphere(radius: CGFloat(Figure.headR))
        head.geometry?.firstMaterial = Self.material(ink)
        scene.rootNode.addChildNode(head)
        scene.rootNode.addChildNode(props)

        // The default camera: round from the side view by az, up by el, framing every frame of the loop.
        let end = anim.keyframes.last!.t
        let all = stride(from: 0.0, to: max(end, 0.01), by: max(end, 0.01) / 24).flatMap { Figure.points(Figure.pose(anim, at: $0).0).values }
        let lo = all.reduce(V3(repeating: .infinity)) { simd_min($0, $1) }, hi = all.reduce(V3(repeating: -.infinity)) { simd_max($0, $1) }
        let centre = (lo + hi) / 2, size = max(simd_length(hi - lo), 1.0)
        let az = (anim.camera?.az ?? 30) * .pi / 180, el = (anim.camera?.el ?? 15) * .pi / 180
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 30
        camera.camera?.zNear = 0.05
        camera.simdPosition = SIMD3<Float>(centre + V3(sin(az) * cos(el), sin(el), cos(az) * cos(el)) * size * 2.1)
        camera.simdLook(at: SIMD3<Float>(centre), up: [0, 1, 0], localFront: [0, 0, -1])
        scene.rootNode.addChildNode(camera)
        animation = anim  // last, so the render loop never sees a half-built scene
        place(at: 0)
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        // SceneKit can render while the main thread is installing nodes.
        // Skip that frame rather than waiting while holding a scene lock.
        guard lock.try() else { return }
        guard !paused, animation != nil else { lock.unlock(); return }
        elapsed += min(0.1, max(0, time - (lastTime ?? time)))
        lastTime = time
        let now = elapsed
        lock.unlock()
        place(at: now)
    }

    private func place(at time: Double) {
        guard let anim = animation else { return }
        let (pose, shown) = Figure.pose(anim, at: time)
        let p = Figure.points(pose)
        for (node, a, b) in limbs {
            let d = p[b]! - p[a]!
            node.simdPosition = SIMD3<Float>((p[a]! + p[b]!) / 2)
            if simd_length(d) > 1e-9 { node.simdOrientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(SIMD3<Float>(d))) }
        }
        head.simdPosition = SIMD3<Float>(p["head"]!)
        let key = shown.map { "\($0.kind)\($0.at ?? "")\($0.x ?? 0)\($0.y ?? 0)\($0.z ?? 0)" }.joined()
        if key != propsKey { build(shown, p); propsKey = key }
        for (node, prop) in carried { if let at = Figure.held(prop, p) { node.simdPosition = SIMD3<Float>(at) } }
        if let (node, from) = band { stretch(node, from, (p["hand_l"]! + p["hand_r"]!) / 2) }
    }

    /// Static props as boxes (depth `d`, centred on `z`); held ones follow the hands, a hand, or the upper back.
    private func build(_ list: [Prop], _ p: [String: V3]) {
        props.childNodes.forEach { $0.removeFromParentNode() }
        band = nil
        carried = []
        let green = Self.material(accent)
        for prop in list {
            let x = prop.x ?? 0, y = prop.y ?? 0, z = prop.z ?? 0
            if prop.at == nil {
                let node: SCNNode
                switch prop.kind {
                case "pullup_bar":
                    node = SCNNode(geometry: SCNCylinder(radius: 0.012, height: 1.0))
                    node.eulerAngles.x = .pi / 2
                    node.simdPosition = SIMD3<Float>(Float(x), Float(y), Float(z))
                case "medball":
                    node = SCNNode(geometry: SCNSphere(radius: 0.06))
                    node.simdPosition = SIMD3<Float>(Float(x), Float(y + 0.06), Float(z))
                default:
                    let w = prop.w ?? 0.4, h = prop.h ?? 0.3
                    let d = prop.d ?? ["mat": 0.35, "bench": 0.17, "box": 0.35, "step": 0.25, "wall": 1.2, "rack": 0.7][prop.kind] ?? 0.3
                    node = SCNNode(geometry: SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: 0.005))
                    node.simdPosition = SIMD3<Float>(Float(x + w / 2), Float(y + h / 2), Float(z))
                }
                node.geometry?.firstMaterial = green
                props.addChildNode(node)
                continue
            }
            let holder = SCNNode()
            switch prop.kind {
            case "barbell":
                let bar = SCNNode(geometry: SCNCylinder(radius: 0.015, height: 1.26))
                bar.eulerAngles.x = .pi / 2
                holder.addChildNode(bar)
                for side in [-0.45, 0.45] {
                    let plate = SCNNode(geometry: SCNCylinder(radius: 0.13, height: 0.03))
                    plate.eulerAngles.x = .pi / 2
                    plate.position.z = Float(side)
                    holder.addChildNode(plate)
                }
            case "band":
                if prop.x != nil {  // anchored: a cord from the anchor to the hands
                    let cord = SCNNode(geometry: SCNCylinder(radius: 0.006, height: 1))
                    cord.geometry?.firstMaterial = green
                    props.addChildNode(cord)
                    band = (cord, V3(x, y, z))
                    continue
                }
                holder.geometry = SCNSphere(radius: 0.02)
            default:
                holder.geometry = SCNSphere(radius: CGFloat(["plate": 0.12, "medball": 0.06, "kettlebell": 0.05, "dumbbell": 0.04][prop.kind] ?? 0.04))
            }
            holder.geometry?.firstMaterial = green
            holder.childNodes.forEach { $0.geometry?.firstMaterial = green }
            props.addChildNode(holder)
            carried.append((holder, prop))
        }
    }

    private func stretch(_ node: SCNNode, _ a: V3, _ b: V3) {
        let d = b - a
        (node.geometry as? SCNCylinder)?.height = CGFloat(simd_length(d))
        node.simdPosition = SIMD3<Float>((a + b) / 2)
        if simd_length(d) > 1e-9 { node.simdOrientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(SIMD3<Float>(d))) }
    }
}
