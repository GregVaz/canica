import AppKit
import CanicaCore
import RealityKit

enum ModelAppearance: Sendable, Equatable {
    case light, dark
}

/// How a part of a control looks: at rest, picked in the window (its popover is open), or pressed on the mouse.
enum PartState: Hashable, Sendable {
    case rest, selected, lit
}

/// The materials of the mouse. Only the parts of controls change with the accent colour.
@MainActor struct ErgoMaterials {
    let appearance: ModelAppearance
    let accent: CGColor

    private static let speckles: TextureResource? = try? TextureResource(image: ModelLighting.speckleImage(), options: .init(semantic: .color))

    private func graphite(_ white: Double, roughness: Float, specular: Float = 0.5) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        // The dark window background needs a lighter body, or the buttons disappear.
        let lift = appearance == .dark ? 0.06 : 0
        material.baseColor = .init(tint: NSColor(white: white + lift, alpha: 1))
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: 0)
        material.specular = .init(floatLiteral: specular)
        return material
    }

    func material(for part: ErgoPart, state: PartState = .rest) -> any Material {
        switch part {
        case .body:
            return graphite(0.15, roughness: 0.6)
        case .leftPlate, .rightPlate:
            return graphite(0.25, roughness: 0.44)
        case .precisionKey, .easySwitchKey:
            return graphite(0.31, roughness: 0.38)
        case .forwardKey, .backKey, .tiltLeftMark, .tiltRightMark, .wheelLeft, .wheelRight, .rimLeft, .rimRight:
            return state == .rest ? resting(part) : glowing(part, intensity: state == .lit ? 1.0 : 0.35)
        case .ball:
            var material = PhysicallyBasedMaterial()
            if let texture = Self.speckles {
                material.baseColor = .init(tint: .white, texture: .init(texture))
            } else {
                material.baseColor = .init(tint: NSColor(white: 0.5, alpha: 1))
            }
            material.metallic = .init(floatLiteral: 0.35)
            material.roughness = .init(floatLiteral: 0.2)
            material.clearcoat = .init(floatLiteral: 1)
            material.clearcoatRoughness = .init(floatLiteral: 0.05)
            return material
        case .greenLight:
            return UnlitMaterial(color: NSColor(srgbRed: 0.2, green: 0.95, blue: 0.45, alpha: 1))
        case .whiteLight:
            return UnlitMaterial(color: NSColor(white: 0.96, alpha: 1))
        }
    }

    private func resting(_ part: ErgoPart) -> PhysicallyBasedMaterial {
        switch part {
        case .wheelLeft, .wheelRight:
            return graphite(0.07, roughness: 0.75, specular: 0.3)
        case .rimLeft, .rimRight:
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: NSColor(white: 0.78, alpha: 1))
            material.metallic = .init(floatLiteral: 1)
            material.roughness = .init(floatLiteral: 0.28)
            return material
        case .tiltLeftMark, .tiltRightMark:
            return graphite(0.55, roughness: 0.5)
        default:
            return graphite(0.31, roughness: 0.36)
        }
    }

    private func glowing(_ part: ErgoPart, intensity: Float) -> PhysicallyBasedMaterial {
        var material = resting(part)
        // A darker base, so that the light of the room does not wash the accent out.
        material.baseColor = .init(tint: (NSColor(cgColor: accent) ?? .green).blended(withFraction: 0.65, of: .black) ?? .green)
        material.metallic = .init(floatLiteral: 0)
        material.emissiveColor = .init(color: NSColor(cgColor: accent) ?? .green)
        material.emissiveIntensity = intensity
        return material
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
