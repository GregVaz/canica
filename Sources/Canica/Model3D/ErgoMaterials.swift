import AppKit
import CanicaCore
import RealityKit

enum ModelAppearance: Sendable, Equatable {
    case light, dark
}

/// The materials of the mouse. Only the lit controls change with the accent colour.
struct ErgoMaterials {
    let appearance: ModelAppearance
    let accent: CGColor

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

    func material(for part: ErgoPart, lit: Bool) -> any Material {
        switch part {
        case .body:
            return graphite(0.24, roughness: 0.62)
        case .leftPlate, .rightPlate:
            return graphite(0.30, roughness: 0.5)
        case .precisionKey, .easySwitchKey:
            return graphite(0.34, roughness: 0.42)
        case .forwardKey, .backKey, .tiltLeftMark, .tiltRightMark, .wheelLeft, .wheelRight, .rimLeft, .rimRight:
            return lit ? glowing(part) : resting(part)
        case .ball:
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: NSColor(white: 0.46, alpha: 1))
            material.metallic = .init(floatLiteral: 0.6)
            material.roughness = .init(floatLiteral: 0.22)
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
            return graphite(0.11, roughness: 0.75, specular: 0.3)
        case .rimLeft, .rimRight:
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: NSColor(white: 0.78, alpha: 1))
            material.metallic = .init(floatLiteral: 1)
            material.roughness = .init(floatLiteral: 0.28)
            return material
        case .tiltLeftMark, .tiltRightMark:
            return graphite(0.55, roughness: 0.5)
        default:
            return graphite(0.34, roughness: 0.4)
        }
    }

    private func glowing(_ part: ErgoPart) -> PhysicallyBasedMaterial {
        var material = resting(part)
        material.baseColor = .init(tint: NSColor(cgColor: accent) ?? .green)
        material.metallic = .init(floatLiteral: 0)
        material.emissiveColor = .init(color: NSColor(cgColor: accent) ?? .green)
        material.emissiveIntensity = 1.6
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
