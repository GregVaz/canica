import AppKit
import CanicaCore
import simd

enum ModelAppearance: Sendable, Equatable {
    case light, dark
}

/// How a part of a control looks: at rest, picked in the window (its popover is open), or pressed on the mouse.
enum PartState: Hashable, Sendable {
    case rest, selected, lit
}

extension ErgoPart {
    /// The material number of the part in the mesh and in `ErgoMaterials.table`.
    var materialIndex: UInt8 { UInt8(ErgoPart.allCases.firstIndex(of: self)!) }
}

/// The materials of the mouse. Only the parts of controls change with the accent colour.
struct ErgoMaterials: Sendable {
    let appearance: ModelAppearance
    let accent: CGColor

    /// Material numbers after the parts: the shadow on the desk and the markers of the tests.
    static let desk = UInt8(ErgoPart.allCases.count)
    static let marker = UInt8(ErgoPart.allCases.count + 1)

    /// One material per number, given what is lit and what is picked.
    func table(lit: Set<Control>, selected: Control?) -> [SurfaceMaterial] {
        var states: [ErgoPart: PartState] = [:]
        if let selected { for part in selected.litParts { states[part] = .selected } }
        for control in lit { for part in control.litParts { states[part] = .lit } }
        var table = ErgoPart.allCases.map { material(for: $0, state: states[$0] ?? .rest) }
        table.append(SurfaceMaterial(kind: .deskShadow))
        table.append(SurfaceMaterial(kind: .unlit, emission: SIMD3(1, 0, 1)))
        return table
    }

    func material(for part: ErgoPart, state: PartState) -> SurfaceMaterial {
        switch part {
        case .body:
            var body = graphite(0.085, roughness: 0.5, specular: 0.8)
            body.seams = true
            return body
        case .leftPlate, .rightPlate:
            return graphite(0.14, roughness: 0.46, specular: 0.55)
        case .precisionKey, .easySwitchKey:
            return graphite(0.20, roughness: 0.4, specular: 0.6)
        case .forwardKey, .backKey, .tiltLeftMark, .tiltRightMark, .wheelLeft, .wheelRight, .rimLeft, .rimRight:
            return state == .rest ? resting(part) : glowing(part, intensity: state == .lit ? 1.0 : 0.35)
        case .ball:
            return SurfaceMaterial(kind: .speckled, albedo: Self.linear(white: 0.24), roughness: 0.1, specular: 1.1, reflection: 1.5,
                                   occlusion: 0.9)
        case .greenLight:
            return SurfaceMaterial(kind: .unlit, emission: Self.linear(red: 0.2, green: 0.95, blue: 0.45))
        case .whiteLight:
            return SurfaceMaterial(kind: .unlit, emission: Self.linear(white: 0.96))
        }
    }

    private func graphite(_ white: Double, roughness: Float, specular: Float) -> SurfaceMaterial {
        // The dark window background needs a lighter body, or the buttons disappear.
        // A little cool, like the graphite of the real mouse.
        let level = white + (appearance == .dark ? 0.04 : 0)
        return SurfaceMaterial(albedo: Self.linear(red: level * 0.95, green: level * 0.97, blue: level * 1.07), roughness: roughness, specular: specular)
    }

    private func resting(_ part: ErgoPart) -> SurfaceMaterial {
        switch part {
        case .wheelLeft, .wheelRight:
            return graphite(0.06, roughness: 0.75, specular: 0.35)
        case .rimLeft, .rimRight:
            return SurfaceMaterial(albedo: Self.linear(white: 0.80), roughness: 0.36, specular: 1, metallic: 1, reflection: 0.9)
        case .tiltLeftMark, .tiltRightMark:
            return graphite(0.30, roughness: 0.5, specular: 0.5)
        default:
            return graphite(0.20, roughness: 0.38, specular: 0.6)
        }
    }

    private func glowing(_ part: ErgoPart, intensity: Float) -> SurfaceMaterial {
        var material = resting(part)
        let colour = Self.linear(accent)
        // A darker base, so that the light of the room does not wash the accent out.
        material.albedo = colour * 0.3
        material.metallic = 0
        material.reflection = 0
        material.emission = colour * intensity
        return material
    }

    // MARK: Colour

    static func linear(white: Double) -> SIMD3<Float> { linear(red: white, green: white, blue: white) }

    static func linear(red: Double, green: Double, blue: Double) -> SIMD3<Float> {
        func decode(_ value: Double) -> Float { Float(value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)) }
        return SIMD3(decode(red), decode(green), decode(blue))
    }

    static func linear(_ colour: CGColor) -> SIMD3<Float> {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let converted = colour.converted(to: space, intent: .defaultIntent, options: nil) ?? colour
        let c = converted.components ?? [0.5, 0.5, 0.5, 1]
        return c.count >= 3 ? linear(red: Double(c[0]), green: Double(c[1]), blue: Double(c[2])) : linear(white: Double(c[0]))
    }
}

extension Control {
    /// The parts that light up with this control.
    var litParts: [ErgoPart] {
        switch self {
        case .forward: [.forwardKey]
        case .back: [.backKey]
        case .wheelClick: [.wheelLeft, .wheelRight, .rimLeft, .rimRight]
        case .tiltLeft: [.tiltLeftMark, .wheelLeft, .rimLeft]
        case .tiltRight: [.tiltRightMark, .wheelRight, .rimRight]
        }
    }
}
