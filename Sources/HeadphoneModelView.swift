import SwiftUI
import SceneKit
import simd

/// Original, procedural Cloud III inspired geometry; no external model or network load.
struct HeadphoneModelView: NSViewRepresentable {
    let entranceID: Int
    let reduceMotion: Bool

    func makeNSView(context: Context) -> HeadphoneSceneView {
        let view = HeadphoneSceneView(frame: .zero)
        view.setAccessibilityElement(true)
        view.setAccessibilityLabel("Cloud III 三维耳机。拖动旋转，双击重播进场。")
        view.toolTip = "拖动旋转耳机 · 双击重播进场"
        return view
    }
    func updateNSView(_ view: HeadphoneSceneView, context: Context) {
        view.reduceMotion = reduceMotion
        if view.entranceID != entranceID || (reduceMotion && view.isPlaying) {
            view.entranceID = entranceID
            view.enter()
        }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: HeadphoneSceneView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 480)
    }
    static func dismantleNSView(_ view: HeadphoneSceneView, coordinator: ()) {
        view.cancelPresentation()
        view.isPlaying = false
        view.scene = nil
    }
}

private final class ProductPortrait: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }
}

final class HeadphoneSceneView: SCNView {
    private let portrait = ProductPortrait()
    private var returnTask: Task<Void, Never>?
    private var presentationID = 0
    private var dragging = false
    private static let artwork = Bundle.main.url(forResource: "CloudIII-Headphones-v1", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    let product = SCNNode()
    var entranceID = -1
    var reduceMotion = false
    private var dragOrigin: NSPoint?
    private var dragAngles = SCNVector3Zero
    private static let resting = SCNVector3(-0.12, -0.91, -0.075)

    override init(frame: NSRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 30
        rendersContinuously = false
        autoenablesDefaultLighting = false
        allowsCameraControl = false
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = Self.studioEnvironment
        scene.lightingEnvironment.intensity = 0.95
        self.scene = scene
        scene.rootNode.addChildNode(product)
        portrait.image = Self.artwork
        portrait.imageScaling = .scaleProportionallyUpOrDown
        portrait.alphaValue = 0
        portrait.setAccessibilityElement(false)
        addSubview(portrait)
        buildHeadphones()
        product.eulerAngles = Self.resting
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 30
        camera.camera?.wantsHDR = true
        camera.camera?.wantsExposureAdaptation = false
        camera.camera?.exposureOffset = -0.15
        camera.camera?.screenSpaceAmbientOcclusionIntensity = 0.55
        camera.camera?.screenSpaceAmbientOcclusionRadius = 0.18
        camera.camera?.screenSpaceAmbientOcclusionBias = 0.012
        camera.camera?.zNear = 0.1
        camera.camera?.zFar = 30
        camera.position = SCNVector3(0, 0.15, 8)
        scene.rootNode.addChildNode(camera)
        pointOfView = camera
        updateFraming()
        light(.ambient, at: SCNVector3Zero, intensity: 180, color: .white)
        softbox(at: SCNVector3(3.5, 3.5, 4.5), intensity: 1000, width: 3, height: 4)
        light(.omni, at: SCNVector3(-4, 1, 3), intensity: 200, color: NSColor(red: 0.85, green: 0.91, blue: 1, alpha: 1))
        softbox(at: SCNVector3(-2, 2.5, -3), intensity: 450, width: 1.8, height: 3)
        softbox(at: SCNVector3(5, 1, -0.5), intensity: 1100, width: 1.5, height: 4)
    }
    override func layout() {
        super.layout()
        portrait.frame = bounds.insetBy(dx: 18, dy: 10)
    }

    override var isOpaque: Bool { false }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateFraming()
    }
    private func updateFraming() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let aspect = max(0.4, min(1, bounds.width / bounds.height))
        pointOfView?.camera?.fieldOfView = 2 * atan(tan(CGFloat.pi / 12) / aspect) * 180 / .pi
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func cancelPresentation() {
        presentationID += 1
        returnTask?.cancel()
        product.removeAllActions()
        isPlaying = false
    }

    private func showPortrait(_ visible: Bool, duration: TimeInterval) {
        guard portrait.image != nil else { return }
        let seconds = reduceMotion ? 0 : duration
        NSAnimationContext.runAnimationGroup { context in
            context.duration = seconds
            portrait.animator().alphaValue = visible ? 1 : 0
        }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = seconds
        product.opacity = visible ? 0 : 1
        SCNTransaction.commit()
        needsDisplay = true
    }

    func enter() {
        cancelPresentation()
        dragOrigin = nil
        dragging = false
        let currentID = presentationID
        showPortrait(false, duration: 0)
        guard !reduceMotion else {
            product.eulerAngles = Self.resting
            product.position = SCNVector3Zero
            showPortrait(true, duration: 0)
            product.scale = SCNVector3(1, 1, 1)
            isPlaying = false
            needsDisplay = true
            return
        }
        isPlaying = true
        product.eulerAngles = SCNVector3(0.16, -1.9, -0.16)
        product.position = SCNVector3(0, -0.12, 0)
        product.scale = SCNVector3(0.92, 0.92, 0.92)
        product.opacity = 0
        let turn = SCNAction.rotateTo(x: CGFloat(Self.resting.x), y: CGFloat(Self.resting.y),
                                     z: CGFloat(Self.resting.z), duration: 2.4, usesShortestUnitArc: true)
        let move = SCNAction.move(to: SCNVector3Zero, duration: 2.4)
        let scale = SCNAction.scale(to: 1, duration: 2.4)
        let fade = SCNAction.fadeIn(duration: 0.55)
        for action in [turn, move, scale, fade] { action.timingMode = .easeInEaseOut }
        product.runAction(.group([turn, move, scale, fade]), forKey: "entrance") { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.presentationID == currentID else { return }
                self.isPlaying = false
                self.showPortrait(true, duration: 0.22)
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { enter(); return }
        dragOrigin = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin = dragOrigin else { return }
        let point = convert(event.locationInWindow, from: nil)
        if !dragging {
            guard hypot(point.x - origin.x, point.y - origin.y) > 2 else { return }
            dragging = true
            dragAngles = portrait.alphaValue > 0.5 ? Self.resting : product.presentation.eulerAngles
            cancelPresentation()
            product.position = SCNVector3Zero
            product.scale = SCNVector3(1, 1, 1)
            showPortrait(false, duration: 0.12)
        }
        let pitch = min(CGFloat(0.65), max(CGFloat(-0.65), dragAngles.x - (point.y - origin.y) * 0.006))
        let yaw = dragAngles.y + (point.x - origin.x) * 0.008
        product.eulerAngles = SCNVector3(pitch, yaw, dragAngles.z)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        dragOrigin = nil
        guard dragging else { return }
        dragging = false
        returnTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            self.showPortrait(true, duration: 0.22)
        }
    }

    private func material(_ color: NSColor, roughness: CGFloat, metal: CGFloat = 0) -> SCNMaterial {
        let value = SCNMaterial()
        value.lightingModel = .physicallyBased
        value.diffuse.contents = color
        value.roughness.contents = roughness
        value.metalness.contents = metal
        return value
    }
    private func light(_ type: SCNLight.LightType, at position: SCNVector3, intensity: CGFloat, color: NSColor) {
        let node = SCNNode()
        node.light = SCNLight(); node.light?.type = type
        node.light?.intensity = intensity; node.light?.color = color
        node.position = position
        scene?.rootNode.addChildNode(node)
    }
    private func softbox(at position: SCNVector3, intensity: CGFloat, width: Float, height: Float) {
        let value = SCNNode()
        value.light = SCNLight(); value.light?.type = .area
        value.light?.areaType = .rectangle
        value.light?.drawsArea = false
        value.light?.areaExtents = SIMD3(width, height, 0)
        value.light?.intensity = intensity
        value.position = position
        value.look(at: SCNVector3(0, 0, 0))
        scene?.rootNode.addChildNode(value)
    }
    @discardableResult private func node(_ geometry: SCNGeometry, material: SCNMaterial,
                                         at position: SCNVector3 = SCNVector3Zero, parent: SCNNode? = nil) -> SCNNode {
        if let sphere = geometry as? SCNSphere { sphere.segmentCount = 64 }
        if let torus = geometry as? SCNTorus { torus.ringSegmentCount = 96; torus.pipeSegmentCount = 32 }
        geometry.firstMaterial = material
        let value = SCNNode(geometry: geometry); value.position = position
        (parent ?? product).addChildNode(value)
        return value
    }
    // Smooth swept surfaces keep cushions and padding volumetric at every angle.
    private func surface(uCount: Int, vCount: Int, wrapU: Bool = true, wrapV: Bool = true,
                         visibleU: (Int) -> Bool = { _ in true }, point: (Float, Float) -> SIMD3<Float>) -> SCNGeometry {
        let rows = wrapU ? uCount : uCount + 1
        let columns = wrapV ? vCount : vCount + 1
        var positions = [SIMD3<Float>](); positions.reserveCapacity(rows * columns)
        var coordinates = [CGPoint](); coordinates.reserveCapacity(rows * columns)
        for row in 0..<rows {
            for column in 0..<columns {
                let u = Float(row) / Float(uCount), v = Float(column) / Float(vCount)
                positions.append(point(u, v)); coordinates.append(CGPoint(x: CGFloat(u), y: CGFloat(v)))
            }
        }
        var indices = [UInt32](); indices.reserveCapacity(uCount * vCount * 6)
        var normals = Array(repeating: SIMD3<Float>(repeating: 0), count: positions.count)
        for row in 0..<uCount {
            guard visibleU(row) else { continue }
            for column in 0..<vCount {
                let a = row * columns + column
                let b = row * columns + (column + 1) % columns
                let c = ((row + 1) % rows) * columns + column
                let d = ((row + 1) % rows) * columns + (column + 1) % columns
                for (i, j, k) in [(a, c, b), (b, c, d)] {
                    indices += [UInt32(i), UInt32(j), UInt32(k)]
                    let n = simd_cross(positions[j] - positions[i], positions[k] - positions[i])
                    normals[i] += n; normals[j] += n; normals[k] += n
                }
            }
        }
        let normalSource = normals.map { value -> SCNVector3 in
            let length = simd_length(value)
            let n = length > 0.000001 ? value / length : SIMD3<Float>(1, 0, 0)
            return SCNVector3(n.x, n.y, n.z)
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: positions.map { SCNVector3($0.x, $0.y, $0.z) }),
                                     SCNGeometrySource(normals: normalSource), SCNGeometrySource(textureCoordinates: coordinates)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }
    private func soft(_ value: Float, power: Float) -> Float {
        (value < 0 ? -1 : 1) * pow(abs(value), power)
    }
    private func paddedArch(radius: Float, radial: Float, depth: Float, start: Float = 0,
                            end: Float = .pi, material: SCNMaterial) {
        let geometry = surface(uCount: 112, vCount: 32, wrapU: false) { u, v in
            let a = start + u * (end - start), b = v * 2 * .pi
            let r = radius + radial * self.soft(cos(b), power: 0.62)
            return SIMD3(r * cos(a), 0.36 + r * sin(a), depth * self.soft(sin(b), power: 0.62))
        }
        node(geometry, material: material)
        // End caps stay hidden inside the slider sleeves.
    }
    private func ovalRing(height: Float, width: Float, x: Float, radius: Float,
                          material: SCNMaterial, parent: SCNNode, plump: Bool = false) {
        let geometry = surface(uCount: plump ? 280 : 128, vCount: 32) { u, v in
            let a = u * 2 * .pi, b = v * 2 * .pi
            let y = height * self.soft(cos(a), power: 0.82)
            let z = width * self.soft(sin(a), power: 0.82)
            let outward = simd_normalize(SIMD2<Float>(y / (height * height), z / (width * width)))
            // Gathered leather creases deepen around the inner lip and taper across the pad.
            let phase = 23 * a + 1.3 * sin(3 * a) + 0.8 * sin(7 * a) + 1.6 * sin(b)
            let ridge = pow(max(0, cos(phase)), 5)
            let gathered = (0.6 - 0.4 * cos(b)) * (0.75 + 0.25 * sin(5 * a))
            let section = plump ? radius * (1.06 + 0.08 * cos(a) - 0.105 * ridge * gathered) : radius
            let cross = section * self.soft(cos(b), power: plump ? 0.81 : 1)
            let thickness = section * (plump ? 1.22 : 1) * self.soft(sin(b), power: plump ? 0.80 : 1)
            return SIMD3(x + thickness, y + outward.x * cross, z + outward.y * cross)
        }
        node(geometry, material: material, parent: parent)
    }
    private func curved(_ controls: [SIMD3<Float>], steps: Int = 48) -> [SIMD3<Float>] {
        (0...steps).map { index in
            let t = Float(index) / Float(steps) * Float(controls.count - 1)
            let i = min(Int(t), controls.count - 2), f = t - Float(i)
            let a = controls[max(0, i - 1)], b = controls[i]
            let c = controls[i + 1], d = controls[min(controls.count - 1, i + 2)]
            var quadratic = a * Float(2)
            quadratic -= b * Float(5); quadratic += c * Float(4); quadratic -= d
            var cubic = -a
            cubic += b * Float(3); cubic -= c * Float(3); cubic += d
            var result = b * Float(2)
            result += (c - a) * f
            result += quadratic * (f * f)
            result += cubic * (f * f * f)
            return result * Float(0.5)
        }
    }
    private func cable(_ points: [SIMD3<Float>], radius: Float, material: SCNMaterial,
                       parent: SCNNode? = nil, ribbon: Bool = false) {
        let geometry = surface(uCount: points.count - 1, vCount: ribbon ? 16 : 12, wrapU: false) { u, v in
            let index = min(Int((u * Float(points.count - 1)).rounded()), points.count - 1)
            let tangent = simd_normalize(points[min(index + 1, points.count - 1)] - points[max(0, index - 1)])
            let axis: SIMD3<Float> = abs(tangent.x) < 0.8 ? SIMD3(1, 0, 0) : SIMD3(0, 0, 1)
            let normal = simd_normalize(simd_cross(tangent, axis)), binormal = simd_cross(normal, tangent)
            let a = v * 2 * Float.pi
            let n = radius * self.soft(cos(a), power: ribbon ? 0.35 : 1)
            let b = radius * (ribbon ? 0.55 : 1) * self.soft(sin(a), power: ribbon ? 0.35 : 1)
            return points[index] + normal * n + binormal * b
        }
        node(geometry, material: material, parent: parent)
    }
    /// Broad studio softboxes provide reflections that reveal anodized metal.
    private static let studioEnvironment: NSImage = {
        let width = 512, height = 256
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32)!
        let pixels = bitmap.bitmapData!
        for y in 0..<height {
            for x in 0..<width {
                let u = Double(x) / Double(width), v = Double(y) / Double(height)
                let first = exp(-pow((u - 0.20) / 0.085, 6) - pow((v - 0.35) / 0.16, 6))
                let strip = exp(-pow((u - 0.80) / 0.09, 6) - pow((v - 0.45) / 0.25, 6))
                let ceiling = exp(-pow((v - 0.08) / 0.14, 2)) * 0.2
                let front = exp(-pow((u - 0.46) / 0.13, 6) - pow((v - 0.50) / 0.22, 6))
                let brightness = UInt8(min(255, 55 + 200 * first + 175 * strip + 155 * front + 90 * ceiling))
                let index = (y * width + x) * 4
                pixels[index] = brightness; pixels[index + 1] = brightness
                pixels[index + 2] = brightness; pixels[index + 3] = 255
            }
        }
        let image = NSImage(size: NSSize(width: width, height: height)); image.addRepresentation(bitmap)
        return image
    }()
    /// Tileable leather pores, derived from a fixed cellular height field.
    /// Built once; no texture generation occurs on animation or audio callbacks.
    private static let leatherMaps: (normal: NSImage, diffuse: NSImage, roughness: NSImage) = {
        let size = 256, cells = 32
        func noise(_ x: Int, _ y: Int) -> Float {
            var n = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263)
            n = (n ^ (n >> 13)) &* 1274126177
            return Float((n ^ (n >> 16)) & 65535) / 65535
        }
        var field = [Float](repeating: 0, count: size * size)
        for y in 0..<size {
            for x in 0..<size {
                let px = Float(x) / Float(size) * Float(cells), py = Float(y) / Float(size) * Float(cells)
                let gx = Int(px), gy = Int(py)
                var first: Float = 10, second: Float = 10
                for dy in -1...1 {
                    for dx in -1...1 {
                        let ix = gx + dx, iy = gy + dy
                        let wx = (ix + cells) % cells, wy = (iy + cells) % cells
                        let cx = Float(ix) + 0.18 + noise(wx, wy) * 0.64
                        let cy = Float(iy) + 0.18 + noise(wy + 73, wx + 29) * 0.64
                        let distance = (px - cx) * (px - cx) + (py - cy) * (py - cy)
                        if distance < first { second = first; first = distance }
                        else if distance < second { second = distance }
                    }
                }
                field[y * size + x] = 1 - exp(-max(0, second - first) * 3)
            }
        }
        func bitmap() -> NSBitmapImageRep {
            NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                             isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: size * 4, bitsPerPixel: 32)!
        }
        let normal = bitmap(), diffuse = bitmap(), roughness = bitmap()
        let np = normal.bitmapData!, dp = diffuse.bitmapData!, rp = roughness.bitmapData!
        for y in 0..<size {
            for x in 0..<size {
                let index = y * size + x, offset = index * 4
                let left = field[y * size + (x + size - 1) % size], right = field[y * size + (x + 1) % size]
                let down = field[((y + size - 1) % size) * size + x], up = field[((y + 1) % size) * size + x]
                let n = simd_normalize(SIMD3<Float>((left - right) * 0.85, (down - up) * 0.85, 1))
                np[offset] = UInt8((n.x * 0.5 + 0.5) * 255)
                np[offset + 1] = UInt8((n.y * 0.5 + 0.5) * 255)
                np[offset + 2] = UInt8((n.z * 0.5 + 0.5) * 255); np[offset + 3] = 255
                let tone = UInt8(8 + field[index] * 2 + noise(x, y))
                let rough = UInt8(218 + (1 - field[index]) * 12)
                for channel in 0..<3 { dp[offset + channel] = tone; rp[offset + channel] = rough }
                dp[offset + 3] = 255; rp[offset + 3] = 255
            }
        }
        func image(_ bitmap: NSBitmapImageRep) -> NSImage {
            let image = NSImage(size: NSSize(width: size, height: size)); image.addRepresentation(bitmap)
            return image
        }
        return (image(normal), image(diffuse), image(roughness))
    }()

    private static let leatherNormal: NSImage = {
        let size = 256
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: size * 4, bitsPerPixel: 32)!
        let pixels = bitmap.bitmapData!
        var seed: UInt32 = 0xC103
        for index in 0..<(size * size) {
            seed = seed &* 1664525 &+ 1013904223
            pixels[index * 4] = UInt8(116 + (seed >> 24) % 24)
            pixels[index * 4 + 1] = UInt8(116 + (seed >> 16) % 24)
            pixels[index * 4 + 2] = 253; pixels[index * 4 + 3] = 255
        }
        let image = NSImage(size: NSSize(width: size, height: size)); image.addRepresentation(bitmap)
        return image
    }()

    private func metalFork(side: Float, material: SCNMaterial) {
        let path = NSBezierPath()
        path.flatness = 0.002
        path.move(to: NSPoint(x: -0.17, y: 0.14))
        path.line(to: NSPoint(x: 0.17, y: 0.14))
        path.curve(to: NSPoint(x: 0.21, y: -0.08), controlPoint1: NSPoint(x: 0.17, y: 0.04), controlPoint2: NSPoint(x: 0.16, y: -0.02))
        path.curve(to: NSPoint(x: 0.49, y: -0.30), controlPoint1: NSPoint(x: 0.28, y: -0.16), controlPoint2: NSPoint(x: 0.43, y: -0.22))
        path.curve(to: NSPoint(x: 0.59, y: -0.65), controlPoint1: NSPoint(x: 0.55, y: -0.38), controlPoint2: NSPoint(x: 0.58, y: -0.53))
        path.line(to: NSPoint(x: 0.47, y: -0.68))
        path.curve(to: NSPoint(x: 0.37, y: -0.38), controlPoint1: NSPoint(x: 0.47, y: -0.53), controlPoint2: NSPoint(x: 0.43, y: -0.43))
        path.curve(to: NSPoint(x: 0, y: -0.19), controlPoint1: NSPoint(x: 0.30, y: -0.29), controlPoint2: NSPoint(x: 0.13, y: -0.18))
        path.curve(to: NSPoint(x: -0.37, y: -0.38), controlPoint1: NSPoint(x: -0.13, y: -0.18), controlPoint2: NSPoint(x: -0.30, y: -0.29))
        path.curve(to: NSPoint(x: -0.47, y: -0.68), controlPoint1: NSPoint(x: -0.43, y: -0.43), controlPoint2: NSPoint(x: -0.47, y: -0.53))
        path.line(to: NSPoint(x: -0.59, y: -0.65))
        path.curve(to: NSPoint(x: -0.49, y: -0.30), controlPoint1: NSPoint(x: -0.58, y: -0.53), controlPoint2: NSPoint(x: -0.55, y: -0.38))
        path.curve(to: NSPoint(x: -0.21, y: -0.08), controlPoint1: NSPoint(x: -0.43, y: -0.22), controlPoint2: NSPoint(x: -0.28, y: -0.16))
        path.curve(to: NSPoint(x: -0.17, y: 0.14), controlPoint1: NSPoint(x: -0.16, y: -0.02), controlPoint2: NSPoint(x: -0.17, y: 0.04))
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: 0.044)
        shape.chamferRadius = 0.009
        shape.shaderModifiers = [.geometry: """
        float t = clamp((0.14 - _geometry.position.y) / 0.82, 0.0, 1.0);
        _geometry.position.z += 0.12 * sin(3.14159265 * t) + 0.035 * (1.0 - _geometry.position.x * _geometry.position.x / 0.36);
        _geometry.normal.x += _geometry.normal.z * 0.07 * _geometry.position.x / 0.36;
        float slope = -0.12 * 3.14159265 / 0.82 * cos(3.14159265 * t);
        _geometry.normal.y -= _geometry.normal.z * slope;
        _geometry.normal = normalize(_geometry.normal);
        """]
        let fork = node(shape, material: material, at: SCNVector3(side * 1.35, 0, 0))
        fork.eulerAngles.y = CGFloat(side) * .pi / 2
    }
    private func buildHeadphones() {
        let shell = material(NSColor(white: 0.035, alpha: 1), roughness: 0.57, metal: 0.04)
        let leather = material(NSColor(white: 0.025, alpha: 1), roughness: 0.78)
        leather.diffuse.contents = Self.leatherMaps.diffuse
        leather.roughness.contents = Self.leatherMaps.roughness
        leather.normal.contents = Self.leatherMaps.normal
        leather.normal.intensity = 0.35
        leather.normal.wrapS = .repeat; leather.normal.wrapT = .repeat
        leather.normal.contentsTransform = SCNMatrix4MakeScale(4, 3, 1)
        for property in [leather.diffuse, leather.roughness] {
            property.wrapS = .repeat; property.wrapT = .repeat
            property.contentsTransform = SCNMatrix4MakeScale(4, 3, 1)
        }
        let trim = material(NSColor(white: 0.075, alpha: 1), roughness: 0.32, metal: 0.6)
        let thread = material(NSColor(white: 0.11, alpha: 1), roughness: 0.9)
        thread.isDoubleSided = true
        let red = material(NSColor(red: 0.64, green: 0.018, blue: 0.03, alpha: 1), roughness: 0.38, metal: 0.77)
        red.normal.contents = Self.leatherNormal
        red.normal.intensity = 0.12
        red.normal.wrapS = .repeat; red.normal.wrapT = .repeat
        red.normal.contentsTransform = SCNMatrix4MakeScale(2, 18, 1)
        let mesh = material(NSColor(white: 0.009, alpha: 1), roughness: 0.98)
        mesh.normal.contents = Self.leatherNormal; mesh.normal.intensity = 0.7
        mesh.normal.wrapS = .repeat; mesh.normal.wrapT = .repeat
        mesh.normal.contentsTransform = SCNMatrix4MakeScale(9, 9, 1)

        paddedArch(radius: 1.315, radial: 0.145, depth: 0.32, material: leather)
        paddedArch(radius: 1.205, radial: 0.085, depth: 0.29, start: 0.13, end: .pi - 0.13, material: leather)
        // Welt seams follow the padded band, with stitches combined into two meshes.
        for side: Float in [-1, 1] {
            let welt = (0...100).map { index -> SIMD3<Float> in
                let a = Float(index) / 100 * .pi
                return SIMD3(1.365 * cos(a), 0.36 + 1.365 * sin(a), side * 0.309)
            }
            cable(welt, radius: 0.008, material: trim)
            let stitchGeometry = surface(uCount: 256, vCount: 4, wrapU: false, wrapV: false, visibleU: { $0 % 4 < 2 }) { u, v in
                let a = 0.11 + u * (.pi - 0.22)
                let r: Float = 1.37 + (v - 0.5) * 0.012
                return SIMD3(r * cos(a), 0.36 + r * sin(a), side * 0.313)
            }
            // Restrained seam line; grain gives the rest of the padding its texture.
            node(stitchGeometry, material: thread)
        }
        for side: Float in [-1, 1] {
            let carrier = SCNNode()
            carrier.position = SCNVector3(side * 1.045, -0.61, 0)
            carrier.eulerAngles.z = -CGFloat(side) * 0.14
            product.addChildNode(carrier)
            let cup = SCNNode()
            if side < 0 { cup.eulerAngles.y = .pi }
            carrier.addChildNode(cup)
            // Layered, gently convex shell with a broad face and a rolled perimeter.
            let profile: [(Float, Float)] = [(-0.17, 0), (-0.17, 0.72), (-0.14, 0.94),
                                             (-0.07, 1), (0.10, 1), (0.20, 0.96),
                                             (0.255, 0.86), (0.28, 0.62), (0.29, 0)]
            let housing = surface(uCount: 128, vCount: profile.count - 1, wrapV: false) { u, v in
                let a = u * 2 * Float.pi
                let index = min(Int((v * Float(profile.count - 1)).rounded()), profile.count - 1)
                let (x, radius) = profile[index]
                return SIMD3(x, 0.80 * radius * self.soft(cos(a), power: 0.86),
                             0.565 * radius * self.soft(sin(a), power: 0.86))
            }
            node(housing, material: shell, parent: cup)
            ovalRing(height: 0.752, width: 0.53, x: 0.19, radius: 0.009, material: trim, parent: cup)
            let inner = node(SCNSphere(radius: 1), material: mesh, at: SCNVector3(-0.23, 0, 0), parent: cup)
            inner.scale = SCNVector3(0.022, 0.59, 0.39)
            ovalRing(height: 0.605, width: 0.405, x: -0.29, radius: 0.155, material: leather, parent: cup, plump: true)
            ovalRing(height: 0.69, width: 0.49, x: -0.375, radius: 0.006, material: thread, parent: cup)
            ovalRing(height: 0.74, width: 0.54, x: -0.18, radius: 0.011, material: trim, parent: cup)

            let sleeve = node(SCNBox(width: 0.22, height: 0.42, length: 0.55, chamferRadius: 0.065),
                              material: shell, at: SCNVector3(side * 1.335, 0.27, 0))
            sleeve.eulerAngles.z = CGFloat(side) * 0.10
            metalFork(side: side, material: red)
            for depth: Float in [-1, 1] {
                let pivot = node(SCNCylinder(radius: 0.077, height: 0.037), material: shell,
                                 at: SCNVector3(side * 1.36, -0.64, depth * 0.566))
                pivot.eulerAngles.x = .pi / 2
                let axle = node(SCNCylinder(radius: 0.024, height: 0.039), material: trim,
                                at: SCNVector3(side * 1.36, -0.64, depth * 0.570))
                axle.eulerAngles.x = .pi / 2
                let anchor = cup.convertPosition(SCNVector3(0.24, -0.03, depth * side * 0.43), to: product)
                let start = SIMD3<Float>(Float(anchor.x), Float(anchor.y), Float(anchor.z))
                let end = SIMD3<Float>(side * 1.36, -0.64, depth * 0.566)
                let delta = end - start
                let connector = node(SCNCapsule(capRadius: 0.032, height: CGFloat(simd_length(delta)) + 0.04), material: shell)
                connector.simdPosition = (start + end) / 2
                connector.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(delta))
            }
            for index in 0..<4 {
                let tick = node(SCNBox(width: 0.012, height: 0.008, length: 0.13, chamferRadius: 0.002), material: trim,
                                at: SCNVector3(side * 1.453, 0.34 - Float(index) * 0.065, 0))
                tick.eulerAngles.z = CGFloat(side) * 0.10
            }
            let logoMaterial = material(NSColor(red: 0.61, green: 0.016, blue: 0.03, alpha: 1), roughness: 0.55)
            let mark = SCNText(string: "HyperX", extrusionDepth: 0.0004)
            mark.font = NSFont(name: "HelveticaNeue-BoldItalic", size: 1); mark.flatness = 0.04
            let logo = node(mark, material: logoMaterial, at: SCNVector3(0.296, 0.01, 0), parent: cup)
            let bounds = mark.boundingBox
            logo.pivot = SCNMatrix4MakeTranslation((bounds.min.x + bounds.max.x) / 2,
                                                   (bounds.min.y + bounds.max.y) / 2, 0)
            logo.scale = SCNVector3(0.18, 0.18, 0.18); logo.eulerAngles.y = .pi / 2

            if side > 0 {
                let wheel = node(SCNCylinder(radius: 0.105, height: 0.10), material: trim,
                                 at: SCNVector3(0.03, -0.53, -0.49), parent: cup)
                wheel.eulerAngles.x = .pi / 2
                let button = node(SCNBox(width: 0.10, height: 0.14, length: 0.20, chamferRadius: 0.04), material: shell,
                                  at: SCNVector3(0.08, -0.68, -0.32), parent: cup)
                button.eulerAngles.x = -0.3
            }
        }
        let boom = curved([SIMD3(1.13, -1.04, 0.43), SIMD3(1.05, -1.17, 0.72),
                           SIMD3(0.75, -1.27, 1.02), SIMD3(0.36, -1.28, 1.18),
                           SIMD3(0.12, -1.25, 1.20)], steps: 64)
        cable(boom, radius: 0.027, material: shell)
        let socket = node(SCNCapsule(capRadius: 0.053, height: 0.16), material: trim,
                          at: SCNVector3(1.13, -1.04, 0.46))
        socket.eulerAngles.x = .pi / 2
        let microphone = node(SCNCapsule(capRadius: 0.075, height: 0.30), material: mesh,
                              at: SCNVector3(0.035, -1.245, 1.20))
        microphone.eulerAngles.z = .pi / 2
        // Recessed slots on the microphone grille, on both faces.
        for face: CGFloat in [-1, 1] {
            for row in -2...2 {
                for column in -3...3 where abs(row) + abs(column) < 5 {
                    let hole = node(SCNSphere(radius: 0.010), material: mesh, parent: microphone)
                    let across = CGFloat(row) * 0.021
                    hole.position = SCNVector3(across, CGFloat(column) * 0.029,
                                              face * sqrt(0.075 * 0.075 - across * across))
                    hole.scale = SCNVector3(0.62, 1.15, 0.18)
                }
            }
        }

        let collar = node(SCNCylinder(radius: 0.052, height: 0.045), material: trim,
                          at: SCNVector3(0.165, -1.25, 1.20))
        collar.eulerAngles.z = .pi / 2

    }
}
