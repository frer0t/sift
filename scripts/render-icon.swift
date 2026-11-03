// Renders Sift's app icon: a 3D steel strainer holding gold nuggets, on the Riverbed teal tile.
// Usage: swift scripts/render-icon.swift <output.png> [size]
import AppKit
import Metal
import SceneKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let iconSize = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) ?? 1024 : 1024
let renderSize = 2048

// MARK: - Materials

func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

func metal(_ color: NSColor, roughness: CGFloat) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = color
    m.metalness.contents = 1.0
    m.roughness.contents = roughness
    return m
}

/// Fine woven mesh: opaque wires with see-through gaps, so the inside of the bowl shows.
func meshMaterial() -> SCNMaterial {
    let w = 4096, h = 1024, wiresAround = 300, wiresDown = 76
    let image = NSImage(size: NSSize(width: w, height: h))
    image.lockFocus()
    NSColor(white: 0.16, alpha: 0.7).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    NSColor(white: 0.55, alpha: 1).setFill()
    for i in 0...wiresAround { NSRect(x: CGFloat(i) * CGFloat(w) / CGFloat(wiresAround) - 2.5, y: 0, width: 5.5, height: CGFloat(h)).fill() }
    for j in 0...wiresDown { NSRect(x: 0, y: CGFloat(j) * CGFloat(h) / CGFloat(wiresDown) - 2.5, width: CGFloat(w), height: 5.5).fill() }
    image.unlockFocus()

    let m = metal(.white, roughness: 0.45)
    m.diffuse.contents = image
    m.diffuse.mipFilter = .linear
    m.transparencyMode = .aOne
    m.blendMode = .alpha
    return m
}

// MARK: - Geometry

/// The lower half of a sphere with UVs. The bowl is built from two of these, an outer skin and an
/// inner skin, because SceneKit shades both sides of a double-sided surface with the same normals.
func hemisphere(radius: CGFloat, facingInward: Bool, rings: Int = 48, segments: Int = 128) -> SCNGeometry {
    var vertices: [SCNVector3] = [], normals: [SCNVector3] = [], uvs: [CGPoint] = [], indices: [Int32] = []
    for r in 0...rings {
        let phi = CGFloat.pi / 2 + CGFloat(r) / CGFloat(rings) * CGFloat.pi / 2
        for s in 0...segments {
            let theta = CGFloat(s) / CGFloat(segments) * 2 * CGFloat.pi
            let n = SCNVector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
            vertices.append(SCNVector3(n.x * radius, n.y * radius, n.z * radius))
            normals.append(facingInward ? SCNVector3(-n.x, -n.y, -n.z) : n)
            uvs.append(CGPoint(x: CGFloat(s) / CGFloat(segments), y: CGFloat(r) / CGFloat(rings)))
        }
    }
    for r in 0..<rings {
        for s in 0..<segments {
            let a = Int32(r * (segments + 1) + s), b = a + Int32(segments + 1)
            // Counter-clockwise as seen from the side the skin faces, so that side is the front.
            indices += facingInward ? [a, b, a + 1, a + 1, b, b + 1] : [a, a + 1, b, a + 1, b + 1, b]
        }
    }
    return SCNGeometry(
        sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals), SCNGeometrySource(textureCoordinates: uvs)],
        elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
    )
}

/// A lumpy nugget: a few overlapping, squashed spheres.
func nugget(scale: CGFloat, seed: Int) -> SCNNode {
    let gold = metal(srgb(1.0, 0.71, 0.24), roughness: 0.26)
    let node = SCNNode()
    let lumps: [(SCNVector3, CGFloat)] = [
        (SCNVector3(0, 0, 0), 0.50), (SCNVector3(0.32, 0.06, 0.1), 0.36),
        (SCNVector3(-0.28, -0.04, 0.16), 0.34), (SCNVector3(0.06, 0.12, -0.26), 0.30),
    ]
    for (i, (offset, r)) in lumps.enumerated() where i <= 1 + seed % 3 {
        let sphere = SCNSphere(radius: r)
        sphere.isGeodesic = true
        sphere.segmentCount = 3
        sphere.materials = [gold]
        let lump = SCNNode(geometry: sphere)
        lump.position = offset
        lump.scale = SCNVector3(1.15, 0.72, 1.0)
        lump.categoryBitMask = 3 // lit by the scene and by the light inside the bowl
        node.addChildNode(lump)
    }
    node.scale = SCNVector3(scale, scale, scale)
    node.eulerAngles = SCNVector3(0.2 * CGFloat(seed), CGFloat(seed) * 1.3, 0.1)
    return node
}

// MARK: - Scene

let scene = SCNScene()
scene.background.contents = NSColor.clear

/// A studio for the metal to reflect: dark floor, bright soft boxes overhead, a teal bounce from below.
func studio() -> NSImage {
    let w = 2048, h = 1024
    let image = NSImage(size: NSSize(width: w, height: h))
    image.lockFocus()
    // A dark ceiling like a photo studio, and a teal floor: the tile the strainer hangs over.
    NSGradient(colors: [srgb(0.12, 0.5, 0.54), srgb(0.07, 0.3, 0.33), srgb(0.06, 0.065, 0.07), srgb(0.05, 0.055, 0.06)], atLocations: [0, 0.3, 0.55, 1], colorSpace: .sRGB)!
        .draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 90)
    // A few long soft boxes near the horizon: the bright streaks you see on metal in product photos.
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: 180, y: 600, width: 700, height: 54), xRadius: 27, yRadius: 27).fill()
    NSColor(white: 1, alpha: 0.75).setFill()
    NSBezierPath(roundedRect: NSRect(x: 1220, y: 560, width: 460, height: 40), xRadius: 20, yRadius: 20).fill()
    image.unlockFocus()
    return image
}
scene.lightingEnvironment.contents = studio()
scene.lightingEnvironment.intensity = 1.6

let strainer = SCNNode()
scene.rootNode.addChildNode(strainer)

let mesh = meshMaterial()
for (radius, inward) in [(1.0, false), (0.992, true)] {
    let skin = SCNNode(geometry: hemisphere(radius: radius, facingInward: inward))
    skin.geometry?.materials = [mesh]
    strainer.addChildNode(skin)
}

let rim = SCNNode(geometry: SCNTorus(ringRadius: 1.0, pipeRadius: 0.055))
rim.geometry?.materials = [metal(srgb(0.86, 0.88, 0.9), roughness: 0.12)]
strainer.addChildNode(rim)

let handle = SCNNode(geometry: SCNBox(width: 1.05, height: 0.08, length: 0.22, chamferRadius: 0.04))
handle.geometry?.materials = [metal(srgb(0.84, 0.86, 0.88), roughness: 0.16)]
handle.position = SCNVector3(1.47, 0.14, 0)
handle.eulerAngles = SCNVector3(0, 0, 0.26)
strainer.addChildNode(handle)
let hook = SCNNode(geometry: SCNTorus(ringRadius: 0.09, pipeRadius: 0.028))
hook.geometry?.materials = [metal(srgb(0.84, 0.86, 0.88), roughness: 0.16)]
hook.position = SCNVector3(1.93, 0.27, 0)
hook.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0.26)
strainer.addChildNode(hook)

// Gold resting on the bottom of the bowl.
for (i, (x, z, s)) in [(0.0, 0.05, 0.42), (-0.38, -0.12, 0.3), (0.34, -0.2, 0.26), (-0.12, 0.34, 0.22)].enumerated() {
    let n = nugget(scale: s, seed: i)
    let y = -sqrt(max(0, 1 - x * x - z * z)) + 0.17 * s / 0.42
    n.position = SCNVector3(x, y, z)
    strainer.addChildNode(n)
}

// Sand falling through the mesh.
let sand = SCNMaterial()
sand.lightingModel = .physicallyBased
sand.diffuse.contents = srgb(0.86, 0.78, 0.62)
sand.roughness.contents = 0.9
for (i, (x, y, z, r)) in [(0.02, -1.14, 0.1, 0.055), (-0.12, -1.26, 0.02, 0.048), (0.14, -1.34, -0.04, 0.045),
                          (-0.04, -1.46, 0.14, 0.042), (0.08, -1.58, 0.06, 0.038), (-0.1, -1.7, -0.02, 0.034),
                          (0.03, -1.82, 0.1, 0.03), (-0.05, -1.95, 0.02, 0.026), (0.07, -2.06, -0.03, 0.022)].enumerated() {
    let grain = SCNNode(geometry: SCNSphere(radius: r))
    grain.geometry?.materials = [sand]
    grain.position = SCNVector3(x, y, z)
    grain.opacity = 1 - CGFloat(i) * 0.08
    strainer.addChildNode(grain)
}

strainer.eulerAngles = SCNVector3(0, 0.55, 0)

// Invisible floor that only receives the shadow.
let floor = SCNNode(geometry: SCNPlane(width: 12, height: 12))
floor.eulerAngles.x = -CGFloat.pi / 2
floor.position = SCNVector3(0, -2.25, 0)
let shadowOnly = SCNMaterial()
shadowOnly.lightingModel = .shadowOnly
floor.geometry?.materials = [shadowOnly]
scene.rootNode.addChildNode(floor)

let key = SCNNode()
key.light = SCNLight()
key.light!.type = .directional
key.light!.intensity = 380
key.light!.castsShadow = true
key.light!.shadowMode = .deferred
key.light!.shadowSampleCount = 32
key.light!.shadowRadius = 18
key.light!.shadowColor = NSColor(white: 0, alpha: 0.45)
// Key light from above and behind, the way metal is lit in product photos; a soft fill from the front.
key.eulerAngles = SCNVector3(-0.5, 2.7, 0)
scene.rootNode.addChildNode(key)

let frontFill = SCNNode()
frontFill.light = SCNLight()
frontFill.light!.type = .directional
frontFill.light!.intensity = 40
frontFill.eulerAngles = SCNVector3(-0.5, -0.6, 0)
scene.rootNode.addChildNode(frontFill)

let inner = SCNNode()
inner.light = SCNLight()
inner.light!.type = .omni
inner.light!.intensity = 300
inner.light!.color = srgb(1.0, 0.96, 0.88)
inner.light!.attenuationEndDistance = 2.2
inner.light!.categoryBitMask = 2 // gold only, so the mesh keeps its steel look
inner.position = SCNVector3(-0.2, 0.6, 0.6)
scene.rootNode.addChildNode(inner)

let fill = SCNNode()
fill.light = SCNLight()
fill.light!.type = .ambient
fill.light!.intensity = 50
scene.rootNode.addChildNode(fill)

let camera = SCNNode()
camera.camera = SCNCamera()
camera.camera!.fieldOfView = 30
camera.camera!.wantsHDR = true
camera.camera!.wantsExposureAdaptation = false
camera.position = SCNVector3(0.1, 4.1, 4.7)
camera.look(at: SCNVector3(0.1, -0.62, 0))
scene.rootNode.addChildNode(camera)

// MARK: - Render

let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
renderer.scene = scene
renderer.pointOfView = camera
renderer.autoenablesDefaultLighting = false
let object = renderer.snapshot(atTime: 0, with: CGSize(width: renderSize, height: renderSize), antialiasingMode: .multisampling4X)

// MARK: - Compose onto the macOS icon tile

let S = CGFloat(iconSize), k = S / 1024
let icon = NSImage(size: NSSize(width: S, height: S))
icon.lockFocus()
let tileRect = NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185 * k, yRadius: 185 * k)

NSGraphicsContext.saveGraphicsState()
let tileShadow = NSShadow()
tileShadow.shadowColor = NSColor(white: 0, alpha: 0.3)
tileShadow.shadowOffset = NSSize(width: 0, height: -12 * k)
tileShadow.shadowBlurRadius = 24 * k
tileShadow.set()
srgb(0.07, 0.45, 0.5).setFill()
tile.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
tile.addClip()
NSGradient(colors: [srgb(0.15, 0.67, 0.71), srgb(0.07, 0.5, 0.55), srgb(0.04, 0.33, 0.37)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
    .draw(in: tileRect, angle: -90)
NSGradient(colors: [NSColor(white: 1, alpha: 0.22), NSColor(white: 1, alpha: 0)])!
    .draw(fromCenter: NSPoint(x: tileRect.minX + 230 * k, y: tileRect.maxY - 80 * k), radius: 0,
          toCenter: NSPoint(x: tileRect.minX + 230 * k, y: tileRect.maxY - 80 * k), radius: 620 * k, options: [])
NSGraphicsContext.restoreGraphicsState()

// The object may reach a little past the tile, as Apple's own object icons do.
// Soft contact shadow under the bowl, drawn in 2D so it sits on the tile.
NSGraphicsContext.saveGraphicsState()
tile.addClip()
let shadowCenter = NSPoint(x: 512 * k, y: 300 * k)
let shadowTransform = NSAffineTransform()
shadowTransform.translateX(by: shadowCenter.x, yBy: shadowCenter.y)
shadowTransform.scaleX(by: 1, yBy: 0.24)
shadowTransform.concat()
NSGradient(colors: [srgb(0.01, 0.13, 0.15).withAlphaComponent(0.6), srgb(0.01, 0.13, 0.15).withAlphaComponent(0)])!
    .draw(fromCenter: .zero, radius: 0, toCenter: .zero, radius: 250 * k, options: [])
NSGraphicsContext.restoreGraphicsState()

object.draw(in: NSRect(x: 64 * k, y: 64 * k, width: 896 * k, height: 896 * k))
icon.unlockFocus()

let rep = NSBitmapImageRep(data: icon.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
print("wrote \(output)")
